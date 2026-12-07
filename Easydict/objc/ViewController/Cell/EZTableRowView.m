//
//  EZResultRowView.m
//  Easydict
//
//  Created by tisfeng on 2022/12/29.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZTableRowView.h"
#import "EZSelectLanguageCell.h"

@implementation EZTableRowView

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        self.wantsLayer = YES;
        self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawDuringViewResize;
        [self executeOnAppearanceChange:^(EZTableRowView *rowView, BOOL isDarkMode) {
            [rowView setNeedsDisplay:YES];
        }];
    }
    return self;
}

- (void)layout {
    [super layout];
    if (AppThemeHelper.shared.isMangaInk) {
        [self setNeedsDisplay:YES];
    }
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];

    if (!AppThemeHelper.shared.isMangaInk) {
        return;
    }

    NSView *cellView = self.subviews.firstObject;
    if (!cellView || cellView.isHidden || NSIsEmptyRect(cellView.frame)) {
        return;
    }

    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameDarkAqua,
        NSAppearanceNameAqua,
    ]] == NSAppearanceNameDarkAqua;

    BOOL isLanguageBar = [cellView isKindOfClass:[EZSelectLanguageCell class]];
    CGFloat offset = isLanguageBar ? 2.5 : 3.0;
    CGFloat radius = isLanguageBar ? NSHeight(cellView.frame) / 2.0 : EZGlassCardCornerRadius;

    NSRect shadowRect = NSOffsetRect(cellView.frame, offset, offset);
    NSColor *shadowColor = [EZGlassStyle mangaHardShadowColorForDarkMode:isDark];
    [shadowColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:shadowRect xRadius:radius yRadius:radius] fill];
}

@end
