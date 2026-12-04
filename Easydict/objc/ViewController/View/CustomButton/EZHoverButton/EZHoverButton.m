//
//  HoverButton.m
//  Easydict
//
//  Created by tisfeng on 2022/11/5.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZHoverButton.h"
#import "NSObject+EZDarkMode.h"

@implementation EZHoverButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        [self ez_setup];
    }
    return self;
}

- (void)ez_setup {
    // Small rounded hover fill and secondary tint, like macOS toolbar buttons.
    [EZGlassStyle styleIconButton:self symbolName:nil];
}

@end
