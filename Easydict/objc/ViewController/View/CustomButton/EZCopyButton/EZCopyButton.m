//
//  EZCopyButton.m
//  Easydict
//
//  Created by tisfeng on 2023/4/24.
//  Copyright © 2023 izual. All rights reserved.
//

#import "EZCopyButton.h"
#import "NSImage+EZResize.h"
#import "NSObject+EZDarkMode.h"

static CFTimeInterval const EZCopyFeedbackHoldDuration = 1.15;

// MARK: - EZCopyFeedbackPanel

@interface EZCopyFeedbackPanel : NSPanel
@end

@implementation EZCopyFeedbackPanel

- (BOOL)canBecomeKeyWindow {
    return NO;
}

- (BOOL)canBecomeMainWindow {
    return NO;
}

@end

// MARK: - EZCopyBadgeBorderView

@interface EZCopyBadgeBorderView : NSView
@end

@implementation EZCopyBadgeBorderView

- (NSView *)hitTest:(NSPoint)point {
    return nil;
}

- (void)drawRect:(NSRect)dirtyRect {
    CGFloat scale = self.window.backingScaleFactor ?: NSScreen.mainScreen.backingScaleFactor ?: 2.0;
    CGFloat lineWidth = 1.0 / MAX(scale, 1.0);
    NSRect insetRect = NSInsetRect(self.bounds, lineWidth / 2.0, lineWidth / 2.0);
    CGFloat radius = NSHeight(insetRect) / 2.0;
    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:insetRect xRadius:radius yRadius:radius];
    path.lineWidth = lineWidth;

    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameAqua,
        NSAppearanceNameDarkAqua,
    ]] == NSAppearanceNameDarkAqua;
    NSColor *borderColor = isDark
        ? [NSColor colorWithWhite:1 alpha:0.16]
        : [NSColor colorWithWhite:0 alpha:0.10];
    [borderColor setStroke];
    [path stroke];
}

@end

// MARK: - EZCopyButton

@interface EZCopyButton ()

@property (nonatomic, assign) NSUInteger feedbackToken;
@property (nonatomic, assign) BOOL isShowingCopiedState;
@property (nonatomic, strong, nullable) NSPanel *feedbackPanel;

@end

@implementation EZCopyButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        [self setup];
    }
    return self;
}

- (void)dealloc {
    [self dismissFeedbackPanelAnimated:NO];
}

- (void)setup {
    [EZGlassStyle styleIconButton:self symbolName:@"doc.on.doc"];
    self.image = [EZGlassStyle symbolImage:@"doc.on.doc" pointSize:12 weight:NSFontWeightMedium];

    NSString *action = NSLocalizedString(@"copy_text", nil);
    self.toolTip = [NSString stringWithFormat:@"%@", action];
}

- (void)showCopiedFeedback {
    self.feedbackToken += 1;
    NSUInteger token = self.feedbackToken;
    self.isShowingCopiedState = YES;

    BOOL isDark = [self isDarkAppearance];
    NSColor *greenText = isDark
        ? NSColor.systemGreenColor
        : [NSColor colorWithSRGBRed:0.10 green:0.56 blue:0.24 alpha:1.0];

    if (self.layer) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = 0.14;
        [self.layer addAnimation:fade forKey:@"ez_copy_icon_fade"];
    }

    self.image = [EZGlassStyle symbolImage:@"checkmark" pointSize:12 weight:NSFontWeightSemibold];
    self.contentTintColor = greenText;
    self.backgroundColor = [NSColor.systemGreenColor colorWithAlphaComponent:isDark ? 0.22 : 0.13];
    self.backgroundHoverColor = [NSColor.systemGreenColor colorWithAlphaComponent:isDark ? 0.28 : 0.18];
    self.backgroundHighlightColor = [NSColor.systemGreenColor colorWithAlphaComponent:isDark ? 0.34 : 0.24];

    [self animateIconPop];
    [self presentCopiedBadgeWithGreenColor:greenText token:token];

    mm_weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((EZCopyFeedbackHoldDuration + 0.20) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mm_strongify(self);
        if (!self || self.feedbackToken != token) {
            return;
        }
        [self resetCopiedState];
    });
}

// MARK: - Private

- (BOOL)isDarkAppearance {
    return [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameAqua,
        NSAppearanceNameDarkAqua,
    ]] == NSAppearanceNameDarkAqua;
}

- (void)animateIconPop {
    CALayer *layer = self.layer;
    if (!layer || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        return;
    }

    CGSize size = layer.bounds.size;
    CGFloat dx = size.width * (0.5 - layer.anchorPoint.x);
    CGFloat dy = size.height * (0.5 - layer.anchorPoint.y);

    NSArray<NSNumber *> *scales = @[ @1.0, @0.80, @1.10, @0.97, @1.0 ];
    NSMutableArray<NSValue *> *transforms = [NSMutableArray arrayWithCapacity:scales.count];
    for (NSNumber *scaleNum in scales) {
        CGFloat s = scaleNum.doubleValue;
        CATransform3D t = CATransform3DMakeTranslation(dx, dy, 0);
        t = CATransform3DConcat(CATransform3DMakeScale(s, s, 1.0), t);
        t = CATransform3DConcat(CATransform3DMakeTranslation(-dx, -dy, 0), t);
        [transforms addObject:[NSValue valueWithCATransform3D:t]];
    }

    CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform"];
    pop.values = transforms;
    pop.keyTimes = @[ @0.0, @0.22, @0.58, @0.82, @1.0 ];
    pop.duration = 0.28;
    pop.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [layer addAnimation:pop forKey:@"ez_copy_pop"];
}

- (void)resetCopiedState {
    self.isShowingCopiedState = NO;
    BOOL isDark = [self isDarkAppearance];

    if (self.layer) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = 0.16;
        [self.layer addAnimation:fade forKey:@"ez_copy_icon_fade"];
    }

    self.image = [EZGlassStyle symbolImage:@"doc.on.doc" pointSize:12 weight:NSFontWeightMedium];
    self.contentTintColor = NSColor.secondaryLabelColor;
    self.backgroundHoverColor = [NSColor colorWithWhite:isDark ? 1 : 0 alpha:isDark ? 0.1 : 0.06];
    self.backgroundHighlightColor = [NSColor colorWithWhite:isDark ? 1 : 0 alpha:isDark ? 0.16 : 0.1];
    self.backgroundColor = NSColor.clearColor;
}

- (NSImage *)capsuleMaskImageWithRadius:(CGFloat)radius {
    CGFloat edge = radius * 2.0 + 1.0;
    NSImage *image = [NSImage imageWithSize:NSMakeSize(edge, edge) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:dstRect xRadius:radius yRadius:radius] fill];
        return YES;
    }];
    image.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    image.resizingMode = NSImageResizingModeStretch;
    return image;
}

- (void)presentCopiedBadgeWithGreenColor:(NSColor *)greenColor token:(NSUInteger)token {
    [self dismissFeedbackPanelAnimated:NO];

    NSWindow *parentWindow = self.window;
    if (!parentWindow || !parentWindow.isVisible) {
        return;
    }

    NSString *copiedTitle = NSLocalizedString(@"ocr_history.copied", nil);
    NSFont *font = [NSFont systemFontOfSize:11.5 weight:NSFontWeightMedium];
    NSTextField *label = [NSTextField labelWithString:copiedTitle];
    label.font = font;
    label.textColor = NSColor.labelColor;
    [label sizeToFit];

    CGFloat iconSize = 11.0;
    CGFloat spacing = 4.0;
    CGFloat horizontalPadding = 9.0;
    CGFloat badgeHeight = 24.0;
    CGFloat badgeWidth = ceil(horizontalPadding * 2.0 + iconSize + spacing + NSWidth(label.frame));

    NSRect buttonInWindow = [self convertRect:self.bounds toView:nil];
    NSRect buttonOnScreen = [parentWindow convertRectToScreen:buttonInWindow];
    NSRect visibleFrame = (parentWindow.screen ?: NSScreen.mainScreen).visibleFrame;

    CGFloat targetX = NSMidX(buttonOnScreen) - badgeWidth / 2.0;
    targetX = MIN(MAX(targetX, NSMinX(visibleFrame) + 6.0), NSMaxX(visibleFrame) - badgeWidth - 6.0);
    CGFloat targetY = NSMaxY(buttonOnScreen) + 6.0;
    if (targetY + badgeHeight > NSMaxY(visibleFrame) - 4.0) {
        targetY = NSMinY(buttonOnScreen) - badgeHeight - 6.0;
    }

    NSRect targetFrame = NSMakeRect(round(targetX), round(targetY), badgeWidth, badgeHeight);
    BOOL reduceMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    NSRect startFrame = targetFrame;
    if (!reduceMotion) {
        startFrame.origin.y -= 5.0;
    }

    EZCopyFeedbackPanel *panel = [[EZCopyFeedbackPanel alloc] initWithContentRect:startFrame
                                                                        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                                                                          backing:NSBackingStoreBuffered
                                                                            defer:NO];
    panel.appearance = parentWindow.effectiveAppearance;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = YES;
    panel.ignoresMouseEvents = YES;
    panel.releasedWhenClosed = NO;
    panel.animationBehavior = NSWindowAnimationBehaviorNone;

    NSVisualEffectView *glass = [[NSVisualEffectView alloc] initWithFrame:NSMakeRect(0, 0, badgeWidth, badgeHeight)];
    glass.material = NSVisualEffectMaterialPopover;
    glass.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    glass.state = NSVisualEffectStateActive;
    glass.maskImage = [self capsuleMaskImageWithRadius:badgeHeight / 2.0];
    panel.contentView = glass;

    NSImageView *checkView = [[NSImageView alloc] initWithFrame:NSMakeRect(horizontalPadding, floor((badgeHeight - iconSize) / 2.0), iconSize, iconSize)];
    checkView.image = [EZGlassStyle symbolImage:@"checkmark" pointSize:10 weight:NSFontWeightBold];
    checkView.imageScaling = NSImageScaleNone;
    checkView.contentTintColor = greenColor;
    [glass addSubview:checkView];

    label.frame = NSMakeRect(horizontalPadding + iconSize + spacing, floor((badgeHeight - NSHeight(label.frame)) / 2.0), NSWidth(label.frame), NSHeight(label.frame));
    [glass addSubview:label];

    EZCopyBadgeBorderView *borderView = [[EZCopyBadgeBorderView alloc] initWithFrame:glass.bounds];
    borderView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [glass addSubview:borderView];

    self.feedbackPanel = panel;
    [parentWindow addChildWindow:panel ordered:NSWindowAbove];
    panel.alphaValue = 0;
    [panel orderFront:nil];
    [panel invalidateShadow];

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = reduceMotion ? 0.12 : 0.16;
        context.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.16f :1.0f :0.3f :1.0f];
        panel.animator.alphaValue = 1.0;
        if (!reduceMotion) {
            [panel.animator setFrame:targetFrame display:YES];
        }
    } completionHandler:^{
        [panel invalidateShadow];
    }];

    mm_weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(EZCopyFeedbackHoldDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        mm_strongify(self);
        if (!self || self.feedbackToken != token) {
            return;
        }
        [self dismissFeedbackPanelAnimated:YES];
    });
}

- (void)dismissFeedbackPanelAnimated:(BOOL)animated {
    NSPanel *panel = self.feedbackPanel;
    if (!panel) {
        return;
    }
    self.feedbackPanel = nil;

    void (^closeBlock)(void) = ^{
        [panel.parentWindow removeChildWindow:panel];
        [panel orderOut:nil];
    };

    if (!animated) {
        closeBlock();
        return;
    }

    BOOL reduceMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    NSRect endFrame = panel.frame;
    if (!reduceMotion) {
        endFrame.origin.y += 3.0;
    }

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.18;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
        panel.animator.alphaValue = 0.0;
        if (!reduceMotion) {
            [panel.animator setFrame:endFrame display:YES];
        }
    } completionHandler:closeBlock];
}

@end
