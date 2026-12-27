//
//  ReferenceGlyphPalettePlugin.m
//  ReferenceGlyph
//
//  Created by tfuji on 26/01/2016.
//  Copyright © 2016 Morisawa Inc. All rights reserved.
//

#import "ReferenceGlyphPalettePlugin.h"
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnullability-completeness"
#import <GlyphsCore/GlyphsCore.h>
#import <GlyphsCore/GSGlyph.h>
#import <GlyphsCore/GSFont.h>
#import <GlyphsCore/GSGlyphsInfo.h>
#import <GlyphsCore/GSGlyphInfo.h>
#import "REFGlyphNameResolver.h"
#import <GlyphsCore/GSPaletteView.h>
#import <GlyphsCore/GSLayer.h>
#import <GlyphsCore/GSWindowControllerProtocol.h>
#pragma clang diagnostic pop
#import "REFGlyphView.h"
#import "REFFontPopUpButton.h"

static inline NSString * REFLocalizedString(NSString *key, NSString *comment) {
    NSBundle *bundle = [NSBundle bundleWithPath:[[NSBundle bundleForClass:[ReferenceGlyphPalettePlugin class]] pathForResource:@"Localizable" ofType:@"strings"]];
    return bundle ? NSLocalizedStringFromTableInBundle(key, nil, bundle, comment) : NSLocalizedString(key, comment);
}

@interface NSApplication (GSDocument)
- (NSDocument *)currentFontDocument;
@end

@interface REFComparisonRow : NSObject
@property (strong) IBOutlet NSBox *box;
@property (strong) IBOutlet NSView *theView;
@property (strong) IBOutlet REFGlyphView *glyphView;
@property (strong) IBOutlet REFFontPopUpButton *popupButton;
@end
@implementation REFComparisonRow
@end

@interface REFRowList : NSView
@end
@implementation REFRowList
- (BOOL)isFlipped { return YES; }
@end

@interface ReferenceGlyphPalettePlugin () <REFGlyphViewDataSource, REFFontPopUpButtonDelegate>
@property NSMutableArray<REFComparisonRow *> *rows;
@property NSScrollView *scroll;
@property NSButton *minus;
@property NSSlider *sizeSlider;
@end

@implementation ReferenceGlyphPalettePlugin
@synthesize windowController;

- (id)init {
    if ((self = [super init])) {
        _rows = [NSMutableArray array];
        _theView = [[GSPaletteView alloc] initWithFrame:NSMakeRect(0, 0, 164, self.currentHeight)];
        _theView.translatesAutoresizingMaskIntoConstraints = NO;
        ((GSPaletteView *)_theView).controller = self;
        _sizeSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(74, 11, 82, 20)];
        _sizeSlider.minValue = 40;
        _sizeSlider.maxValue = 148;
        _sizeSlider.doubleValue = [NSUserDefaults.standardUserDefaults doubleForKey:@"ReferenceGlyph.previewSize"] ?: 148;
        _sizeSlider.controlSize = NSControlSizeSmall;
        _sizeSlider.continuous = YES;
        _sizeSlider.autoresizingMask = NSViewWidthSizable;
        _sizeSlider.target = self;
        _sizeSlider.action = @selector(changeSize:);
        _sizeSlider.toolTip = @"プレビューサイズ";
        [_theView addSubview:_sizeSlider];
        _scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 36, 164, self.currentHeight - 36)];
        _scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        _scroll.hasVerticalScroller = YES;
        _scroll.autohidesScrollers = YES;
        _scroll.drawsBackground = NO;
        _scroll.documentView = [[REFRowList alloc] initWithFrame:NSZeroRect];
        [_theView addSubview:_scroll];
        _minus = [self button:@"−" x:8 action:@selector(removeLast:)];
        _minus.toolTip = @"最後のフォントを削除";
        [self button:@"＋" x:40 action:@selector(addFont:)].toolTip = @"比較するフォントを追加";
        for (NSString *name in [NSUserDefaults.standardUserDefaults stringArrayForKey:@"ReferenceGlyph.rows"]) {
            [self appendFont:[NSFont fontWithName:name size:12] ?: self.defaultFont];
        }
        if (!_rows.count) [self appendFont:self.defaultFont];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(applicationDidUpdateInterface:) name:@"GSUpdateInterface" object:nil];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(layoutRows:) name:NSViewFrameDidChangeNotification object:_scroll.contentView];
        _scroll.contentView.postsFrameChangedNotifications = YES;
        [self layoutRows:nil];
    }
    return self;
}

- (NSButton *)button:(NSString *)title x:(CGFloat)x action:(SEL)action {
    NSButton *button = [[NSButton alloc] initWithFrame:NSMakeRect(x, 11, 30, 20)];
    button.title = title;
    button.bezelStyle = NSBezelStyleRounded;
    button.controlSize = NSControlSizeSmall;
    button.target = self;
    button.action = action;
    [_theView addSubview:button];
    return button;
}

- (void)appendFont:(NSFont *)font {
    REFComparisonRow *row = [REFComparisonRow new];
    [[NSBundle bundleForClass:self.class] loadNibNamed:@"REFPaletteView" owner:row topLevelObjects:nil];
    row.glyphView.dataSource = self;
    row.glyphView.font = font;
    row.popupButton.selection = font;
    row.popupButton.delegate = self;
    [_rows addObject:row];
    [_scroll.documentView addSubview:row.theView];
    _minus.enabled = _rows.count > 1;
}

- (void)changeSize:(NSSlider *)slider {
    [NSUserDefaults.standardUserDefaults setDouble:slider.doubleValue forKey:@"ReferenceGlyph.previewSize"];
    [self layoutRows:nil];
}

- (void)layoutRows:(NSNotification *)note {
    NSSize size = _scroll.contentSize;
    CGFloat side = MIN(MAX(1, size.width - 16), round(_sizeSlider.doubleValue));
    CGFloat height = side + 26;
    [_scroll.documentView setFrameSize:NSMakeSize(size.width, height * _rows.count)];
    CGFloat y = 0;
    for (REFComparisonRow *row in _rows) {
        row.theView.frame = NSMakeRect(0, y, size.width, height);
        row.popupButton.frame = NSMakeRect(8, 3, MAX(1, size.width - 16), 17);
        row.box.frame = NSMakeRect(floor((size.width - side) / 2), 22, side, side);
        y += height;
    }
}

- (void)saveRows {
    [NSUserDefaults.standardUserDefaults setObject:[_rows valueForKeyPath:@"popupButton.selection.fontName"] forKey:@"ReferenceGlyph.rows"];
}

- (void)addFont:(id)sender {
    [self appendFont:_rows.lastObject.popupButton.selection];
    [self layoutRows:nil];
    [self applicationDidUpdateInterface:nil];
    [self saveRows];
    [_rows.lastObject.theView scrollRectToVisible:_rows.lastObject.theView.bounds];
}

- (void)removeLast:(id)sender {
    if (_rows.count <= 1) return;
    [_rows.lastObject.theView removeFromSuperview];
    [_rows removeLastObject];
    _minus.enabled = _rows.count > 1;
    [self layoutRows:nil];
    [self saveRows];
}

- (NSFont *)defaultFont {
    for (NSString *fontName in @[@"RyuminPr6N-Reg", @"KozMinPr6N-Regular", @"KozGoPr6N-Regular", @"Helvetica"]) {
        NSFont *font = [NSFont fontWithName:fontName size:0.0];
        if (font) return font;
    }
    return [NSFont systemFontOfSize:0.0];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSUInteger)interfaceVersion {
	return 1;
}

- (GSLayer *)layer {
    return [[self windowController] activeLayer];
}

- (NSString *)title {
    return REFLocalizedString(@"Reference Glyph", nil);
}

- (NSInteger)maxHeight { return 1600; }
- (NSInteger)minHeight { return 136; }
- (NSUInteger)currentHeight {
    NSInteger height = [NSUserDefaults.standardUserDefaults integerForKey:@"ReferenceGlyph.height"];
    return height ? MAX(self.minHeight, MIN(height, self.maxHeight)) : 210;
}
- (void)setCurrentHeight:(NSUInteger)height {
    [NSUserDefaults.standardUserDefaults setInteger:height forKey:@"ReferenceGlyph.height"];
    [_theView setFrameSize:NSMakeSize(_theView.frame.size.width, self.currentHeight)];
}

- (void)applicationDidUpdateInterface:(NSNotification *)notification {
    GSGlyph *glyph = self.layer.parent;
    NSString *name = glyph.name;
    NSArray<NSString *> *parts = [name componentsSeparatedByString:@"."];
    NSString *base = parts.firstObject;
    NSString *production = glyph.production;
    UTF32Char unicode = glyph.unicodeChar;
    NSString *feature = nil;
    BOOL isCID = base.length == 8 && [base rangeOfString:@"^cid[0-9]{5}$" options:NSRegularExpressionSearch].location != NSNotFound;
    if (base.length && parts.count > 1) {
        NSDictionary *aliases = @{@"sc": @"smcp", @"small": @"smcp", @"alt": @"salt",
                                  @"superior": @"sups", @"inferior": @"subs"};
        NSMutableArray *tags = [NSMutableArray array];
        for (NSUInteger i = 1; i < parts.count; i++) {
            NSString *suffix = parts[i].lowercaseString;
            NSString *tag = aliases[suffix] ?: suffix;
            if (tag.length == 4 && [tag rangeOfString:@"^[a-z0-9]{4}$" options:NSRegularExpressionSearch].location != NSNotFound)
                [tags addObject:tag];
        }
        if (tags.count) feature = [tags componentsJoinedByString:@"."];
        name = base;
        GSFont *source = glyph.parent;
        GSGlyph *original = [source glyphForName:base];
        NSString *lookup = base;
        if (isCID && !original.unicodeChar && source)
            lookup = [[REFGlyphNameResolver sharedResolver] niceGlyphNameByConvertingFromCIDGlyphName:base forFont:source] ?: base;
        unicode = original.unicodeChar ?: [source glyphForName:lookup].unicodeChar;
        if (!unicode) {
            GSGlyphsInfo *info = source.glyphsInfo ?: GSGlyphsInfo.sharedManager;
            unicode = [info glyphInfoForName:lookup].unicodeChar;
        }
        if (!unicode && lookup.length && NSMaxRange([lookup rangeOfComposedCharacterSequenceAtIndex:0]) == lookup.length) {
            NSData *data = [lookup dataUsingEncoding:NSUTF32LittleEndianStringEncoding];
            if (data.length == sizeof(unicode)) [data getBytes:&unicode length:sizeof(unicode)];
        }
        unicode = unicode ?: glyph.unicodeChar;
        production = original.production ?: [production componentsSeparatedByString:@"."].firstObject;
    }

    for (REFComparisonRow *row in _rows) {
        row.glyphView.feature = feature;
        row.glyphView.unicode = unicode;
        row.glyphView.glyphName = name;
        row.glyphView.productionGlyphName = production;
    }
}

- (void)fontPopUpButton:(REFFontPopUpButton *)button didChangeSelection:(NSFont *)font {
    for (REFComparisonRow *row in _rows)
        if (row.popupButton == button) row.glyphView.font = font;
    [self saveRows];
}

- (GSFont *)currentGlyphsFontObjectForGlyphView:(REFGlyphView *)glyphView {
    return [[[self layer] parent] parent];
}

@end
