//
//  EZGlassStyle.m
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

#import "EZGlassStyle.h"
#import "EZButton.h"
#import <objc/runtime.h>

/// Corner radius of the hover fill of icon buttons, like macOS toolbar buttons.
static CGFloat const EZIconButtonHoverRadius = 6;
static void *const EZChipToneKey = (void *)&EZChipToneKey;
static void *const EZChipToneObservedKey = (void *)&EZChipToneObservedKey;

static NSColor *EZMangaColor(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [NSColor colorWithSRGBRed:r / 255.0 green:g / 255.0 blue:b / 255.0 alpha:a];
}

static BOOL EZCurrentAppearanceIsDark(void) {
    return [NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameDarkAqua,
        NSAppearanceNameAqua,
    ]] == NSAppearanceNameDarkAqua;
}

@interface EZGlassStyle ()

+ (NSColor *)mangaCardPaperColorForDarkMode:(BOOL)isDarkMode;
+ (NSColor *)mangaToneColorForDarkMode:(BOOL)isDarkMode;
+ (NSColor *)mangaBorderColorForDarkMode:(BOOL)isDarkMode;

@end

@implementation EZGlassStyle

+ (NSColor *)mangaHardShadowColorForDarkMode:(BOOL)isDarkMode {
    return isDarkMode
        ? EZMangaColor(6, 6, 6, 1.0)
        : EZMangaColor(18, 18, 18, 1.0);
}

+ (NSColor *)mangaCardPaperColorForDarkMode:(BOOL)isDarkMode {
    return isDarkMode
        ? EZMangaColor(32, 31, 28, 1.0)     // #201F1C
        : EZMangaColor(255, 253, 246, 1.0); // #FFFDF6
}

+ (NSColor *)mangaToneColorForDarkMode:(BOOL)isDarkMode {
    return isDarkMode
        ? EZMangaColor(42, 40, 36, 1.0)     // #2A2824
        : EZMangaColor(239, 233, 217, 1.0); // #EFE9D9
}

+ (NSColor *)mangaBorderColorForDarkMode:(BOOL)isDarkMode {
    return isDarkMode
        ? EZMangaColor(229, 222, 201, 0.78)
        : EZMangaColor(18, 18, 18, 1.0);
}

+ (NSColor *)windowPaperColorForDarkMode:(BOOL)isDarkMode {
    return isDarkMode
        ? EZMangaColor(21, 20, 18, 1.0)
        : EZMangaColor(244, 239, 226, 1.0);
}

+ (NSColor *)accentColor {
    if (AppThemeHelper.shared.isMangaInk) {
        return EZCurrentAppearanceIsDark()
            ? EZMangaColor(255, 90, 54, 1.0)  // #FF5A36
            : EZMangaColor(255, 74, 36, 1.0); // #FF4A24
    }
    return NSColor.controlAccentColor;
}

+ (NSColor *)iconTintColor:(BOOL)isDarkMode {
    if (AppThemeHelper.shared.isMangaInk) {
        return isDarkMode
            ? EZMangaColor(184, 176, 162, 1.0)
            : EZMangaColor(74, 69, 60, 1.0);
    }
    return NSColor.secondaryLabelColor;
}

+ (NSColor *)primaryTextColor {
    if (AppThemeHelper.shared.isMangaInk) {
        return [NSColor colorWithName:nil dynamicProvider:^NSColor * _Nonnull(NSAppearance * _Nonnull appearance) {
            BOOL isDark = [appearance bestMatchFromAppearancesWithNames:@[
                NSAppearanceNameDarkAqua,
                NSAppearanceNameAqua,
            ]] == NSAppearanceNameDarkAqua;
            return isDark
                ? EZMangaColor(240, 234, 224, 1.0) // #F0EAE0
                : EZMangaColor(18, 18, 18, 1.0);   // #121212
        }];
    }
    return NSColor.labelColor;
}

+ (nullable NSImage *)symbolImage:(NSString *)name pointSize:(CGFloat)pointSize weight:(NSFontWeight)weight {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    image = [image imageWithSymbolConfiguration:configuration];
    image.template = YES;
    return image;
}

+ (void)styleIconButton:(EZButton *)button symbolName:(nullable NSString *)symbolName {
    if (symbolName.length) {
        button.image = [self symbolImage:symbolName pointSize:13 weight:NSFontWeightRegular];
        button.imagePosition = NSImageOnly;
        button.imageScaling = NSImageScaleNone;
    }
    button.cornerHoverRadius = EZIconButtonHoverRadius;
    button.cornerHighlightRadius = EZIconButtonHoverRadius;
    button.cornerRadius = EZIconButtonHoverRadius;
    [button executeOnAppearanceChange:^(EZButton *button, BOOL isDarkMode) {
        if (AppThemeHelper.shared.isMangaInk) {
            button.contentTintColor = [self iconTintColor:isDarkMode];
            button.backgroundHoverColor = isDarkMode
                ? EZMangaColor(49, 47, 42, 1.0)
                : EZMangaColor(239, 233, 217, 1.0);
            button.backgroundHighlightColor = isDarkMode
                ? EZMangaColor(64, 60, 53, 1.0)
                : EZMangaColor(227, 218, 198, 1.0);
            NSColor *inkBorder = [self mangaBorderColorForDarkMode:isDarkMode];
            button.borderWidth = 0;
            button.borderColor = NSColor.clearColor;
            button.borderHoverWidth = 1.25;
            button.borderHoverColor = inkBorder;
            button.borderHighlightWidth = 1.25;
            button.borderHighlightColor = inkBorder;
        } else {
            button.contentTintColor = NSColor.secondaryLabelColor;
            button.backgroundHoverColor = [NSColor colorWithWhite:isDarkMode ? 1 : 0 alpha:isDarkMode ? 0.1 : 0.06];
            button.backgroundHighlightColor = [NSColor colorWithWhite:isDarkMode ? 1 : 0 alpha:isDarkMode ? 0.16 : 0.1];
            button.borderWidth = 0;
            button.borderColor = NSColor.clearColor;
            button.borderHoverWidth = 0;
            button.borderHoverColor = NSColor.clearColor;
            button.borderHighlightWidth = 0;
            button.borderHighlightColor = NSColor.clearColor;
            button.borderSelectedWidth = 0;
            button.borderSelectedColor = NSColor.clearColor;
        }
    }];
}

+ (void)styleChipButton:(EZButton *)button {
    [self styleChipButton:button tone:EZGlassChipToneNeutral];
}

+ (NSColor *)chipTextColorForTone:(EZGlassChipTone)tone isDarkMode:(BOOL)isDarkMode {
    if (AppThemeHelper.shared.isMangaInk) {
        switch (tone) {
            case EZGlassChipToneBlue:
                return isDarkMode
                    ? EZMangaColor(110, 168, 255, 1.0)
                    : EZMangaColor(28, 76, 204, 1.0);
            case EZGlassChipToneTeal:
                return isDarkMode
                    ? EZMangaColor(82, 214, 186, 1.0)
                    : EZMangaColor(14, 118, 96, 1.0);
            case EZGlassChipToneOrange:
                return isDarkMode
                    ? EZMangaColor(255, 122, 86, 1.0)
                    : EZMangaColor(214, 54, 22, 1.0);
            case EZGlassChipToneIndigo:
                return isDarkMode
                    ? EZMangaColor(156, 152, 255, 1.0)
                    : EZMangaColor(72, 62, 198, 1.0);
            case EZGlassChipToneNeutral:
                return [self iconTintColor:isDarkMode];
        }
    }
    switch (tone) {
        case EZGlassChipToneBlue:
            return isDarkMode
                ? NSColor.systemBlueColor
                : [NSColor colorWithSRGBRed:0.0 green:0.40 blue:0.80 alpha:1.0];
        case EZGlassChipToneTeal:
            return isDarkMode
                ? NSColor.systemTealColor
                : [NSColor colorWithSRGBRed:0.0 green:0.46 blue:0.52 alpha:1.0];
        case EZGlassChipToneOrange:
            return isDarkMode
                ? NSColor.systemOrangeColor
                : [NSColor colorWithSRGBRed:0.76 green:0.34 blue:0.0 alpha:1.0];
        case EZGlassChipToneIndigo:
            return isDarkMode
                ? NSColor.systemIndigoColor
                : [NSColor colorWithSRGBRed:0.30 green:0.28 blue:0.76 alpha:1.0];
        case EZGlassChipToneNeutral:
            return NSColor.secondaryLabelColor;
    }
}

+ (NSColor *)chipBaseColorForTone:(EZGlassChipTone)tone isDarkMode:(BOOL)isDarkMode {
    switch (tone) {
        case EZGlassChipToneBlue:
            return NSColor.systemBlueColor;
        case EZGlassChipToneTeal:
            return NSColor.systemTealColor;
        case EZGlassChipToneOrange:
            return NSColor.systemOrangeColor;
        case EZGlassChipToneIndigo:
            return NSColor.systemIndigoColor;
        case EZGlassChipToneNeutral:
            return [NSColor colorWithWhite:isDarkMode ? 1 : 0 alpha:1.0];
    }
}

+ (void)applyStoredChipToneToButton:(EZButton *)button isDarkMode:(BOOL)isDarkMode {
    NSNumber *stored = objc_getAssociatedObject(button, EZChipToneKey);
    EZGlassChipTone tone = stored ? (EZGlassChipTone)stored.integerValue : EZGlassChipToneNeutral;

    if (AppThemeHelper.shared.isMangaInk) {
        NSColor *inkBorder = [self mangaBorderColorForDarkMode:isDarkMode];
        if (tone == EZGlassChipToneNeutral) {
            button.backgroundColor = [self mangaToneColorForDarkMode:isDarkMode];
            button.backgroundHoverColor = isDarkMode
                ? EZMangaColor(56, 53, 47, 1.0)
                : EZMangaColor(230, 221, 200, 1.0);
            button.backgroundHighlightColor = isDarkMode
                ? EZMangaColor(68, 64, 57, 1.0)
                : EZMangaColor(220, 210, 186, 1.0);
            NSColor *mutedBorder = [inkBorder colorWithAlphaComponent:isDarkMode ? 0.58 : 0.78];
            button.borderWidth = 1.2;
            button.borderColor = mutedBorder;
            button.borderHoverWidth = 1.25;
            button.borderHoverColor = inkBorder;
            button.borderHighlightWidth = 1.25;
            button.borderHighlightColor = inkBorder;
        } else {
            NSColor *toneColor = [self chipTextColorForTone:tone isDarkMode:isDarkMode];
            button.backgroundColor = [toneColor colorWithAlphaComponent:isDarkMode ? 0.16 : 0.10];
            button.backgroundHoverColor = [toneColor colorWithAlphaComponent:isDarkMode ? 0.24 : 0.17];
            button.backgroundHighlightColor = [toneColor colorWithAlphaComponent:isDarkMode ? 0.32 : 0.24];
            button.borderWidth = 1.2;
            button.borderColor = [toneColor colorWithAlphaComponent:isDarkMode ? 0.65 : 0.72];
            button.borderHoverWidth = 1.25;
            button.borderHoverColor = toneColor;
            button.borderHighlightWidth = 1.25;
            button.borderHighlightColor = toneColor;
        }
        return;
    }

    NSColor *base = [self chipBaseColorForTone:tone isDarkMode:isDarkMode];
    button.borderWidth = 0;
    button.borderColor = NSColor.clearColor;
    button.borderHoverWidth = 0;
    button.borderHoverColor = NSColor.clearColor;
    button.borderHighlightWidth = 0;
    button.borderHighlightColor = NSColor.clearColor;
    button.borderSelectedWidth = 0;
    button.borderSelectedColor = NSColor.clearColor;
    if (tone == EZGlassChipToneNeutral) {
        button.backgroundColor = [base colorWithAlphaComponent:isDarkMode ? 0.08 : 0.05];
        button.backgroundHoverColor = [base colorWithAlphaComponent:isDarkMode ? 0.13 : 0.09];
        button.backgroundHighlightColor = [base colorWithAlphaComponent:isDarkMode ? 0.18 : 0.13];
    } else {
        button.backgroundColor = [base colorWithAlphaComponent:isDarkMode ? 0.18 : 0.10];
        button.backgroundHoverColor = [base colorWithAlphaComponent:isDarkMode ? 0.26 : 0.16];
        button.backgroundHighlightColor = [base colorWithAlphaComponent:isDarkMode ? 0.34 : 0.22];
    }
}

+ (void)styleChipButton:(EZButton *)button tone:(EZGlassChipTone)tone {
    button.cornerHoverRadius = EZIconButtonHoverRadius - 1;
    button.cornerHighlightRadius = EZIconButtonHoverRadius - 1;
    button.cornerRadius = EZIconButtonHoverRadius - 1;

    objc_setAssociatedObject(button, EZChipToneKey, @(tone), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    BOOL alreadyObserved = [objc_getAssociatedObject(button, EZChipToneObservedKey) boolValue];
    if (!alreadyObserved) {
        objc_setAssociatedObject(button, EZChipToneObservedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [button executeOnAppearanceChange:^(EZButton *target, BOOL isDarkMode) {
            [self applyStoredChipToneToButton:target isDarkMode:isDarkMode];
        }];
    } else {
        BOOL isDark = [button.effectiveAppearance bestMatchFromAppearancesWithNames:@[
            NSAppearanceNameAqua,
            NSAppearanceNameDarkAqua,
        ]] == NSAppearanceNameDarkAqua;
        [self applyStoredChipToneToButton:button isDarkMode:isDark];
    }
}

+ (CATransform3D)transform:(CATransform3D)transform aroundCenterOf:(CALayer *)layer {
    CGSize size = layer.bounds.size;
    CGFloat dx = size.width * (0.5 - layer.anchorPoint.x);
    CGFloat dy = size.height * (0.5 - layer.anchorPoint.y);
    CATransform3D result = CATransform3DMakeTranslation(dx, dy, 0);
    result = CATransform3DConcat(CATransform3DMakeTranslation(-dx, -dy, 0), CATransform3DConcat(transform, result));
    return result;
}

+ (BOOL)reducesMotion {
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

/// Spring parameters tuned for a crisp, quiet macOS swap turn (~2 deg settle, ~0.38s total).
static CGFloat const EZSpinSpringMass = 1.0;
static CGFloat const EZSpinSpringStiffness = 340.0;
static CGFloat const EZSpinSpringDamping = 30.0;
static CFTimeInterval const EZSpinScaleDuration = 0.30;

+ (void)animateSpinLayer:(CALayer *)layer flipped:(BOOL)isFlipped {
    if (!layer || [self reducesMotion]) {
        return;
    }

    // Rotate counter-clockwise by 180 deg so the top-left and bottom-right arrows travel head-first.
    // Additive rotation with a nil key lets rapid consecutive clicks chain smoothly without snapping.
    CGFloat startAngle = isFlipped ? M_PI : -M_PI;
    CASpringAnimation *rotation = [CASpringAnimation animationWithKeyPath:@"transform.rotation.z"];
    rotation.mass = EZSpinSpringMass;
    rotation.stiffness = EZSpinSpringStiffness;
    rotation.damping = EZSpinSpringDamping;
    rotation.initialVelocity = 0;
    rotation.additive = YES;
    rotation.fromValue = @(startAngle);
    rotation.toValue = @0;
    rotation.duration = rotation.settlingDuration;
    [layer addAnimation:rotation forKey:nil];

    // Gentle mid-turn scale tuck keeps the rotating diagonal comfortably inside the stationary hover box.
    CAKeyframeAnimation *scale = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    scale.values = @[ @1.0, @0.84, @1.0 ];
    scale.keyTimes = @[ @0.0, @0.38, @1.0 ];
    scale.timingFunctions = @[
        [CAMediaTimingFunction functionWithControlPoints:0.2f :0.0f :0.4f :1.0f],
        [CAMediaTimingFunction functionWithControlPoints:0.2f :0.8f :0.2f :1.0f],
    ];
    scale.duration = EZSpinScaleDuration;
    [layer addAnimation:scale forKey:@"ez_spin_scale"];
}

+ (void)animateSpin:(NSView *)view {
    CALayer *layer = view.layer;
    if (!layer || [self reducesMotion]) {
        return;
    }

    if (CGPointEqualToPoint(layer.anchorPoint, CGPointMake(0.5, 0.5))) {
        [self animateSpinLayer:layer flipped:view.isFlipped];
        return;
    }

    // Sample the spring transform around the layer's center across keyframes so an AppKit view
    // with anchorPoint (0, 0) never drifts off-center from CATransform3D matrix decomposition.
    NSInteger const frameCount = 36;
    CFTimeInterval const duration = 0.40;
    CGFloat const startAngle = view.isFlipped ? M_PI : -M_PI;
    CGFloat const omegaN = sqrt(EZSpinSpringStiffness / EZSpinSpringMass);
    CGFloat const zeta = EZSpinSpringDamping / (2.0 * sqrt(EZSpinSpringStiffness * EZSpinSpringMass));
    CGFloat const sqrtOneMinusZetaSq = sqrt(MAX(1.0 - zeta * zeta, 1e-6));
    CGFloat const omegaD = omegaN * sqrtOneMinusZetaSq;

    NSMutableArray<NSValue *> *values = [NSMutableArray arrayWithCapacity:frameCount + 1];
    for (NSInteger i = 0; i <= frameCount; i++) {
        CGFloat progress = (CGFloat)i / (CGFloat)frameCount;
        CGFloat t = progress * duration;
        CGFloat decay = (i == frameCount) ? 0.0 : exp(-zeta * omegaN * t) * (cos(omegaD * t) + (zeta / sqrtOneMinusZetaSq) * sin(omegaD * t));
        CGFloat angle = startAngle * decay;
        CGFloat scale = 1.0 - 0.16 * sin(M_PI * MIN(progress / 0.75, 1.0));
        CATransform3D local = CATransform3DConcat(
            CATransform3DMakeScale(scale, scale, 1.0),
            CATransform3DMakeRotation(angle, 0, 0, 1)
        );
        [values addObject:[NSValue valueWithCATransform3D:[self transform:local aroundCenterOf:layer]]];
    }

    CAKeyframeAnimation *spin = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    spin.values = values;
    spin.duration = duration;
    spin.calculationMode = kCAAnimationLinear;
    [layer addAnimation:spin forKey:@"ez_spin"];
}

+ (void)animateAppear:(NSView *)view {
    CALayer *layer = view.layer;
    if (!layer) {
        return;
    }
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @0;
    fade.toValue = @1;
    fade.duration = 0.2;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [layer addAnimation:fade forKey:@"ez_appear"];
}

@end

// MARK: - NSView (EZGlass)

@implementation NSView (EZGlass)

- (void)ez_applyGlassRole:(EZGlassRole)role cornerRadius:(CGFloat)cornerRadius {
    self.wantsLayer = YES;
    self.layer.cornerRadius = cornerRadius;

    if (role == EZGlassRoleControl) {
        // Classic: transparent row sitting on the window. Manga Ink: inked paper capsule pill.
        [self executeOnAppearanceChange:^(NSView *view, BOOL isDarkMode) {
            if (AppThemeHelper.shared.isMangaInk) {
                view.layer.backgroundColor = [EZGlassStyle mangaCardPaperColorForDarkMode:isDarkMode].CGColor;
                view.layer.borderColor = [EZGlassStyle mangaBorderColorForDarkMode:isDarkMode].CGColor;
                view.layer.borderWidth = 1.6;
            } else {
                view.layer.backgroundColor = NSColor.clearColor.CGColor;
                view.layer.borderWidth = 0;
            }
        }];
        return;
    }

    // Classic: grouped box with a quiet fill and a hairline border.
    // Manga Ink: warm manga paper frame with a bold ink outline (hard offset shadow drawn by EZTableRowView).
    [self executeOnAppearanceChange:^(NSView *view, BOOL isDarkMode) {
        if (AppThemeHelper.shared.isMangaInk) {
            view.layer.backgroundColor = [EZGlassStyle mangaCardPaperColorForDarkMode:isDarkMode].CGColor;
            view.layer.borderColor = [EZGlassStyle mangaBorderColorForDarkMode:isDarkMode].CGColor;
            view.layer.borderWidth = 1.75;
        } else {
            view.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:isDarkMode ? 0.05 : 0.7].CGColor;
            view.layer.borderColor = [NSColor colorWithWhite:isDarkMode ? 1 : 0 alpha:isDarkMode ? 0.08 : 0.07].CGColor;
            CGFloat scale = view.window.backingScaleFactor ?: NSScreen.mainScreen.backingScaleFactor ?: 2;
            view.layer.borderWidth = 1 / scale;
        }
    }];
}

- (void)ez_setGlassCornerRadius:(CGFloat)cornerRadius {
    self.wantsLayer = YES;
    self.layer.cornerRadius = cornerRadius;
}

@end
