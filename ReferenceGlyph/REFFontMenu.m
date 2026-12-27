//
//  REFFontMenu.m
//  ReferenceGlyph
//
//  Created by tfuji on 03/12/2017.
//  Copyright © 2017 Morisawa Inc. All rights reserved.
//

#import "REFFontMenu.h"

#import "REFFontPopUpButton.h"

static NSString *const RecentKey = @"ReferenceGlyph.recentFonts";

@interface REFFontMenu ()
@property (copy) NSString *family;
@end

@implementation REFFontMenu

- (instancetype)init {
    if ((self = [super initWithTitle:@""])) self.delegate = self;
    return self;
}

- (void)choose:(NSMenuItem *)item {
    NSFont *font = [NSFont fontWithName:item.representedObject size:12];
    if (!font) return;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSMutableArray *names = [NSMutableArray arrayWithArray:[prefs stringArrayForKey:RecentKey]];
    [names removeObject:font.fontName];
    [names insertObject:font.fontName atIndex:0];
    if (names.count > 10) [names removeObjectsInRange:NSMakeRange(10, names.count - 10)];
    [prefs setObject:names forKey:RecentKey];
    [(REFFontPopUpButton *)self.popUpButton setSelection:font];
}

- (void)addFace:(NSString *)name title:(NSString *)title {
    NSMenuItem *item = [self addItemWithTitle:title action:@selector(choose:) keyEquivalent:@""];
    item.target = self;
    item.representedObject = name;
    item.state = [name isEqualToString:((REFFontPopUpButton *)self.popUpButton).selection.fontName];
}

- (void)menuNeedsUpdate:(NSMenu *)menu {
    REFFontPopUpButton *button = (id)self.popUpButton;
    NSFontManager *manager = NSFontManager.sharedFontManager;
    if (_family) {
        [self removeAllItems];
        for (REFFontInstance *face in [REFFontInstance availableInstancesOfFontFamily:_family]) {
            [self addFace:face.postscriptName title:face.styleName];
        }
        return;
    }
    while (self.numberOfItems > 1) [self removeItemAtIndex:self.numberOfItems - 1];
    for (NSString *name in [NSUserDefaults.standardUserDefaults stringArrayForKey:RecentKey]) {
        NSFont *font = [NSFont fontWithName:name size:12];
        if (!font) continue;
        if (self.numberOfItems == 1)
            [self addItemWithTitle:@"最近使用したフォント" action:nil keyEquivalent:@""].enabled = NO;
        [self addFace:name title:font.displayName ?: name];
    }
    if (self.numberOfItems > 1) [self addItem:NSMenuItem.separatorItem];
    for (NSString *family in manager.availableFontFamilies) {
        NSString *label = [manager localizedNameForFamily:family face:nil] ?: family;
        NSMenuItem *item = [self addItemWithTitle:label action:nil keyEquivalent:@""];
        REFFontMenu *styles = [REFFontMenu new];
        styles.family = family;
        styles.popUpButton = button;
        item.submenu = styles;
        item.state = [family isEqualToString:button.selection.familyName];
    }
}
@end
