//
//  EZGlassStyle.h
//  Easydict
//
//  Copyright © 2026 izual. All rights reserved.
//

#import <Cocoa/Cocoa.h>

@class EZButton;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, EZGlassRole) {
    /// Content surface, e.g. the input card and the result cards.
    EZGlassRoleCard,
    /// Control floating over content, e.g. the language bar; a little more opaque than a card.
    EZGlassRoleControl,
};

typedef NS_ENUM(NSInteger, EZGlassChipTone) {
    EZGlassChipToneNeutral,
    EZGlassChipToneBlue,
    EZGlassChipToneTeal,
    EZGlassChipToneOrange,
    EZGlassChipToneIndigo,
};

/// Quiet surfaces in the style of Apple's own Mac apps: grouped boxes with a hairline border,
/// plain controls and SF Symbol icons. Static layers only; nothing animates while idle.
@interface EZGlassStyle : NSObject

/// The user's system accent color.
+ (NSColor *)accentColor;

/// Secondary icon tint; a dynamic color, so the argument is only kept for call-site clarity.
+ (NSColor *)iconTintColor:(BOOL)isDarkMode;

/// Primary text on glass; dynamic, so it follows appearance changes when drawn.
+ (NSColor *)primaryTextColor;

/// SF Symbol at a point size, as a template image.
+ (nullable NSImage *)symbolImage:(NSString *)name pointSize:(CGFloat)pointSize weight:(NSFontWeight)weight;

/// Icon button with a small rounded hover fill, like macOS toolbar buttons; sets the symbol when given.
+ (void)styleIconButton:(EZButton *)button symbolName:(nullable NSString *)symbolName;

/// Small menu button with a light rounded fill, e.g. the detected-language and OCR mode buttons.
+ (void)styleChipButton:(EZButton *)button;

/// Applies a soft Apple-semantic tinted pill style to a chip button (safe to call repeatedly when state changes).
+ (void)styleChipButton:(EZButton *)button tone:(EZGlassChipTone)tone;

/// Readable foreground color matching the given chip tone for the current appearance.
+ (NSColor *)chipTextColorForTone:(EZGlassChipTone)tone isDarkMode:(BOOL)isDarkMode;

/// Base paper color for a Manga Ink window.
+ (NSColor *)windowPaperColorForDarkMode:(BOOL)isDarkMode;

/// Crisp hard offset shadow color for Manga Ink comic cards and pills.
+ (NSColor *)mangaHardShadowColorForDarkMode:(BOOL)isDarkMode;

/// One spring spin of the view around its center, for a symmetric icon such as the swap arrows.
+ (void)animateSpin:(NSView *)view;

/// One spring spin of a centered icon layer (`anchorPoint` at `(0.5, 0.5)`) without moving its button background.
+ (void)animateSpinLayer:(CALayer *)layer flipped:(BOOL)isFlipped;

/// Fades a view in.
+ (void)animateAppear:(NSView *)view;

@end

@interface NSView (EZGlass)

/// Card: a grouped box with a hairline border. Control: transparent. Call once.
- (void)ez_applyGlassRole:(EZGlassRole)role cornerRadius:(CGFloat)cornerRadius;

/// Updates the corner radius of a glass surface, e.g. to keep a capsule while resizing.
- (void)ez_setGlassCornerRadius:(CGFloat)cornerRadius;

@end

NS_ASSUME_NONNULL_END
