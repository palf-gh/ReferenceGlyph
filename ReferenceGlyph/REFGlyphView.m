//
//  REFGlyphView.m
//  ReferenceGlyph
//
//  Created by tfuji on 02/12/2017.
//  Copyright © 2017 Morisawa Inc. All rights reserved.
//

#import "REFGlyphView.h"
#import "REFGlyphNameResolver.h"

// Only use glyph IDs shaped by the selected face. Core Text can silently
// substitute another font for missing characters.
static CGGlyph REFShape(NSString *text, NSFont *font, NSString *tag, NSNumber *value) {
    NSDictionary *setting = @{(__bridge NSString *)kCTFontOpenTypeFeatureTag: tag,
                              (__bridge NSString *)kCTFontOpenTypeFeatureValue: value};
    NSFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorByAddingAttributes:
        @{NSFontFeatureSettingsAttribute: @[setting]}];
    NSFont *face = [NSFont fontWithDescriptor:descriptor size:font.pointSize];
    if (!face) return 0;
    NSAttributedString *string = [[NSAttributedString alloc] initWithString:text attributes:
        @{NSFontAttributeName:face, (__bridge NSString *)kCTLanguageAttributeName:@"ja"}];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)string);
    CGGlyph result = 0;
    if (CTLineGetGlyphCount(line) == 1) {
        CTRunRef run = CFArrayGetValueAtIndex(CTLineGetGlyphRuns(line), 0);
        NSDictionary *attributes = (__bridge NSDictionary *)CTRunGetAttributes(run);
        NSFont *actual = attributes[NSFontAttributeName];
        if ([actual.fontName isEqualToString:font.fontName])
            CTRunGetGlyphs(run, CFRangeMake(0, 1), &result);
    }
    CFRelease(line);
    return result;
}

// Core Text may skip a lookup in horizontal text (notably vert/vrt2).
// Read single and alternate substitutions directly for isolated glyphs.
typedef struct {
    const uint8_t *bytes;
    NSUInteger size;
} REFTable;

static unsigned REFWord(REFTable t, NSUInteger p) {
    if (p >= t.size || t.size - p < 2) return 0;
    return (t.bytes[p] << 8) | t.bytes[p + 1];
}

static NSInteger REFCoverage(REFTable t, NSUInteger p, CGGlyph glyph) {
    unsigned format = REFWord(t, p);
    if (format != 1 && format != 2) return -1;
    NSInteger low = 0, high = REFWord(t, p + 2);
    while (low < high) {
        NSInteger mid = (low + high) / 2;
        NSUInteger entry = p + 4 + mid * (format == 1 ? 2 : 6);
        unsigned first = REFWord(t, entry);
        unsigned last = format == 1 ? first : REFWord(t, entry + 2);
        if (glyph < first) high = mid;
        else if (glyph > last) low = mid + 1;
        else return format == 1 ? mid : REFWord(t, entry + 4) + glyph - first;
    }
    return -1;
}

static CGGlyph REFSubstitute(REFTable t, NSUInteger p, unsigned type, CGGlyph glyph) {
    if (type == 7 && REFWord(t, p) == 1) {
        type = REFWord(t, p + 2);
        p += ((NSUInteger)REFWord(t, p + 4) << 16) | REFWord(t, p + 6);
    }
    if (type != 1 && type != 3) return 0;
    NSInteger index = REFCoverage(t, p + REFWord(t, p + 2), glyph);
    if (index < 0) return 0;
    unsigned format = REFWord(t, p);
    if (type == 1 && format == 1) return (CGGlyph)(glyph + REFWord(t, p + 4));
    if (index >= REFWord(t, p + 4)) return 0;
    unsigned value = REFWord(t, p + 6 + index * 2);
    if (type == 1 && format == 2) return value;
    // A bare feature tag requests the first alternate.
    if (type == 3 && format == 1 && value && REFWord(t, p + value))
        return REFWord(t, p + value + 2);
    return 0;
}

static CGGlyph REFApplyTag(NSData *data, NSString *tag, CGGlyph base, CFIndex count) {
    REFTable t = {data.bytes, data.length};
    NSUInteger features = REFWord(t, 6), lookups = REFWord(t, 8);
    if (!features || !lookups || tag.length != 4) return base;
    const char *key = tag.UTF8String;
    for (unsigned i = 0; i < REFWord(t, features); i++) {
        NSUInteger record = features + 2 + i * 6;
        if (record + 6 > t.size) break;
        if (memcmp(t.bytes + record, key, 4)) continue;
        NSUInteger feature = features + REFWord(t, record + 4);
        CGGlyph glyph = base;
        unsigned n = REFWord(t, feature + 2);
        if (feature + 4 + 2 * n > t.size) continue;
        for (unsigned j = 0; j < n; j++) {
            unsigned index = REFWord(t, feature + 4 + 2 * j);
            if (index >= REFWord(t, lookups)) continue;
            NSUInteger lookup = lookups + REFWord(t, lookups + 2 + 2 * index);
            unsigned type = REFWord(t, lookup);
            unsigned subtables = REFWord(t, lookup + 4);
            if (lookup + 6 + 2 * subtables > t.size) continue;
            for (unsigned k = 0; k < subtables; k++) {
                NSUInteger sub = lookup + REFWord(t, lookup + 6 + 2 * k);
                CGGlyph result = REFSubstitute(t, sub, type, glyph);
                if (result && result < count) {
                    glyph = result;
                    break;
                }
            }
        }
        if (glyph != base) return glyph;
    }
    return base;
}

@implementation REFGlyphView

- (void)setFeature:(NSString *)feature {
    if (_feature == feature || [_feature isEqualToString:feature]) return;
    _feature = [feature copy];
    self.needsDisplay = YES;
}

- (CGGlyph)unicodeGlyph {
    NSString *text = [[NSString alloc] initWithBytes:&_unicode length:sizeof(_unicode) encoding:NSUTF32LittleEndianStringEncoding];
    if (!text.length) return 0;
    UniChar chars[2];
    CGGlyph glyphs[2] = {0};
    [text getCharacters:chars range:NSMakeRange(0, text.length)];
    if (!CTFontGetGlyphsForCharacters((__bridge CTFontRef)_font, chars, glyphs, text.length)) return 0;
    return [self applyFeatures:glyphs[0] text:text];
}

- (CGGlyph)applyFeatures:(CGGlyph)base text:(NSString *)text {
    if (!_feature.length || !base) return base;
    CTFontRef font = (__bridge CTFontRef)_font;
    NSData *table = CFBridgingRelease(CTFontCopyTable(font, kCTFontTableGSUB, kCTFontTableOptionNoOptions));
    CGGlyph glyph = base;
    for (NSString *tag in [_feature componentsSeparatedByString:@"."]) {
        if (glyph == base && text) {
            CGGlyph variant = REFShape(text, _font, tag, @1);
            if (variant && variant != base && variant != REFShape(text, _font, tag, @0)) {
                glyph = variant;
                continue;
            }
        }
        glyph = REFApplyTag(table, tag, glyph, CTFontGetGlyphCount(font));
    }
    return glyph;
}

- (void)setGlyphName:(NSString *)aGlyphName {
    if (_glyphName != aGlyphName) {
        _glyphName = aGlyphName;
        [self setNeedsDisplayInRect:[self bounds]];
    }
}

- (void)setProductionGlyphName:(NSString *)aProductionGlyphName {
    if (_productionGlyphName != aProductionGlyphName) {
        _productionGlyphName = aProductionGlyphName;
        [self setNeedsDisplayInRect:[self bounds]];
    }
}

- (void)setUnicode:(UTF32Char)anUnicode {
    if (_unicode != anUnicode) {
        _unicode = anUnicode;
        [self setNeedsDisplayInRect:[self bounds]];
    }
}

- (void)setFont:(NSFont *)aFont {
    if (_font != aFont) {
        _font = aFont;
        [self setNeedsDisplayInRect:[self bounds]];
    }
}

- (CGFloat)scale {
    return 0.75;
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    if ((_glyphName || _unicode > 0) && _font) {
        NSRect bounds = [self bounds];
        CGFloat scale = [self scale];
        CGFloat fontSize = bounds.size.height * scale;
        CGContextRef context = [[NSGraphicsContext currentContext] CGContext];
        CGContextSaveGState(context);
        
        CGFontRef font = CGFontCreateWithFontName((CFStringRef)[_font fontName]);
        CGContextSetFont(context, font);
        CGContextSetFontSize(context, fontSize);
        
        CGGlyph glyph = 0;
        if (glyph == 0 && _unicode > 0) glyph = [self unicodeGlyph];
        BOOL resolvedUnicode = glyph != 0;
        if (glyph == 0 && _productionGlyphName) glyph = CGFontGetGlyphWithGlyphName(font, (CFStringRef)_productionGlyphName);
        if (glyph == 0 && _glyphName) {
            if ([_dataSource respondsToSelector:@selector(currentGlyphsFontObjectForGlyphView:)]) {
                GSFont *glyphsFont = [_dataSource currentGlyphsFontObjectForGlyphView:self];
                NSString *alternativeGlyphName = ([_glyphName hasPrefix:@"cid"]) ? [[REFGlyphNameResolver sharedResolver] niceGlyphNameByConvertingFromCIDGlyphName:_glyphName forFont:glyphsFont] : [[REFGlyphNameResolver sharedResolver] CIDGlyphNameByConvertingFromNiceGlyphName:_glyphName forFont:glyphsFont];
                if (alternativeGlyphName) glyph = CGFontGetGlyphWithGlyphName(font, (CFStringRef)alternativeGlyphName);
            }
            if (glyph == 0) glyph = CGFontGetGlyphWithGlyphName(font, (CFStringRef)_glyphName);
        }
        
        if (!resolvedUnicode) glyph = [self applyFeatures:glyph text:nil];
        int advance = 0;
        CGFontGetGlyphAdvances(font, &glyph, 1, &advance);
        
        CGRect frame = CGRectMake(0.0, 0.0, (CGFloat)advance * (fontSize / CGFontGetUnitsPerEm(font)), bounds.size.height * scale);
        frame.origin = NSMakePoint((bounds.size.width - frame.size.width) / 2.0, (bounds.size.height- frame.size.height) / 2.0);
        CGPoint baselines[2] = {
            CGPointMake(frame.origin.x, frame.origin.y + frame.size.height * -CGFontGetDescent(font) / CGFontGetUnitsPerEm(font)),
            CGPointMake(frame.origin.x + frame.size.width, frame.origin.y + frame.size.height * -CGFontGetDescent(font) / CGFontGetUnitsPerEm(font))
        };
        CGContextStrokeLineSegments(context, baselines, 2);
        CGContextSetRGBStrokeColor(context, 0.0, 0.68, 0.937, 1.0);
        CGContextStrokeRect(context, frame);
        
        CGPoint position = CGPointMake(0.0, -CGFontGetDescent(font) * (fontSize / CGFontGetUnitsPerEm(font)));
        position.x += (bounds.size.width - ((CGFloat)advance * (fontSize / CGFontGetUnitsPerEm(font)))) / 2.0;
        position.y += (bounds.size.height - ((CGFloat)CGFontGetUnitsPerEm(font) * (fontSize / CGFontGetUnitsPerEm(font)))) / 2.0;
        CGContextSetTextDrawingMode(context, kCGTextFill);
        CGContextSetTextMatrix(context, CGAffineTransformIdentity);
        CGContextSetTextPosition(context, 0, 0);
        CGContextSetFillColorWithColor(context, [[NSColor textColor] CGColor]);
        CGContextShowGlyphsAtPositions(context, &glyph, &position, 1);
        CGFontRelease(font);
        CGContextRestoreGState(context);
    }
}

@end

