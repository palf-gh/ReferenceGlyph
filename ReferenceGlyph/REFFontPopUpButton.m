//
//  REFFontPopUpButton.m
//  ReferenceGlyph
//
//  Created by tfuji on 03/12/2017.
//  Copyright © 2017 Morisawa Inc. All rights reserved.
//

#import "REFFontPopUpButton.h"
#import "REFFontMenu.h"

@implementation REFFontPopUpButton
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) {
        self.pullsDown = YES;
        REFFontMenu *menu = [REFFontMenu new];
        [menu addItemWithTitle:@"" action:nil keyEquivalent:@""];
        menu.popUpButton = self;
        self.menu = menu;
    }
    return self;
}

- (void)setSelection:(NSFont *)font {
    _selection = font;
    self.displayName = font.displayName ?: font.fontName;
    [self.menu itemAtIndex:0].title = self.displayName;
    self.toolTip = self.displayName;
    [self synchronizeTitleAndSelectedItem];
    [self.delegate fontPopUpButton:self didChangeSelection:font];
}
@end
