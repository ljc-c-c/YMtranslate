//
//  NSColor+MyColors.m
//  Easydict
//
//  Created by tisfeng on 2022/11/3.
//  Copyright © 2022 izual. All rights reserved.
//

#import "NSColor+MyColors.h"


@implementation NSColor (MyColors)

// Main background color
+ (NSColor *)ez_mainViewBgLightColor {
    return [NSColor mm_colorWithHexString:@"#FFFFFF"];
}
+ (NSColor *)ez_mainViewBgDarkColor {
    return [NSColor mm_colorWithHexString:@"#232325"];
}

// Main border color
+ (NSColor *)ez_mainBorderLightColor {
    return [NSColor mm_colorWithHexString:@"#FFFFFF"];
}
+ (NSColor *)ez_mainBorderDarkColor {
    return [NSColor mm_colorWithHexString:@"#515253"];
}

// Query view background color
+ (NSColor *)ez_queryViewBgLightColor {
    return [NSColor ez_cardBgLightColor];
}
+ (NSColor *)ez_queryViewBgDarkColor {
    return [NSColor ez_cardBgDarkColor];
}

// Query text color
+ (NSColor *)ez_queryTextLightColor {
    if (AppThemeHelper.shared.isMangaInk) {
        return [NSColor mm_colorWithHexString:@"#121212"];
    }
    return [NSColor mm_colorWithHexString:@"#262626"];
}
+ (NSColor *)ez_queryTextDarkColor {
    if (AppThemeHelper.shared.isMangaInk) {
        return [NSColor mm_colorWithHexString:@"#F0EAE0"];
    }
    return [NSColor mm_colorWithHexString:@"#E0E0E0"];
}

// Result text color
+ (NSColor *)ez_resultTextLightColor {
    return [NSColor ez_queryTextLightColor];
}
+ (NSColor *)ez_resultTextDarkColor {
    return [NSColor ez_queryTextDarkColor];
}

// Result view title bar color
+ (NSColor *)ez_titleBarBgLightColor {
    return [NSColor ez_cardBgLightColor];
}
+ (NSColor *)ez_titleBarBgDarkColor {
    return [NSColor ez_cardBgDarkColor];
}

// Result view background color
+ (NSColor *)ez_resultViewBgLightColor {
    return [NSColor ez_cardBgLightColor];
}
+ (NSColor *)ez_resultViewBgDarkColor {
    return [NSColor ez_queryViewBgDarkColor];
}

// Button hover color
+ (NSColor *)ez_buttonHoverLightColor {
    return [NSColor mm_colorWithHexString:@"#EDEDEF"];
}
+ (NSColor *)ez_buttonHoverDarkColor {
    return [NSColor ez_mainBorderDarkColor];
}

// Image tint color
+ (NSColor *)ez_imageTintLightColor {
    return [EZGlassStyle iconTintColor:NO];
}
+ (NSColor *)ez_imageTintDarkColor {
    return [EZGlassStyle iconTintColor:YES];
}

+ (NSColor *)ez_imageTintBlueColor {
    return [NSColor mm_colorWithHexString:@"#1296DB"];
}

+ (NSColor *)ez_blueTitleColor {
    return [NSColor mm_colorWithHexString:@"#007AFF"];
}

// Card (query, language bar, result) background, drawn on top of the translucent window
+ (NSColor *)ez_cardBgLightColor {
    return [NSColor mm_colorWithHexString:@"#FFFFFF"];
}
+ (NSColor *)ez_cardBgDarkColor {
    return [NSColor mm_colorWithHexString:@"#2C2C2E"];
}

// Hairline card border
+ (NSColor *)ez_cardBorderLightColor {
    return [NSColor colorWithWhite:0 alpha:0.06];
}
+ (NSColor *)ez_cardBorderDarkColor {
    return [NSColor colorWithWhite:1 alpha:0.08];
}

+ (NSColor *)ez_tableRowViewBgLightColor {
    return [NSColor mm_colorWithHexString:@"#FFFFFF"];
}
+ (NSColor *)ez_tableRowViewBgDarkColor {
    return [NSColor mm_colorWithHexString:@"#28292A"];
}

@end
