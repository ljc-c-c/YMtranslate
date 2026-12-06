//
//  EZBaseQueryWindow.m
//  Easydict
//
//  Created by tisfeng on 2022/11/19.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZBaseQueryWindow.h"
#import "EZTitlebar.h"
#import "EZWindowManager.h"
#import "NSImage+EZResize.h"


@interface EZBaseQueryWindow () <NSWindowDelegate, NSToolbarDelegate>

/// Whether the mouse is currently over the window (titlebar included).
@property (nonatomic, assign) BOOL isMouseInside;

@end

/// Opacity of a pinned window while the mouse hovers it from another app.
static CGFloat const EZPinnedWindowHoverAlpha = 0.3;

@implementation EZBaseQueryWindow

- (instancetype)initWithWindowType:(EZWindowType)type {
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskClosable;
    BOOL usesNonactivatingPanel = type != EZWindowTypeMain;
    if (usesNonactivatingPanel) {
        style |= NSWindowStyleMaskNonactivatingPanel;
    }

    CGRect frame = [EZLayoutManager.shared windowFrameWithType:type];

    if (self = [super initWithContentRect:frame styleMask:style backing:NSBackingStoreBuffered defer:YES]) {
        self.windowType = type;

        self.floatingPanel = usesNonactivatingPanel;
        self.hidesOnDeactivate = NO;
        if (usesNonactivatingPanel) {
            self.collectionBehavior |= NSWindowCollectionBehaviorTransient | NSWindowCollectionBehaviorIgnoresCycle;
        }
        self.movableByWindowBackground = YES;
        self.level = NSNormalWindowLevel;
        self.titlebarAppearsTransparent = YES;
        // No hairline between the titlebar and the content, so both read as one glass surface.
        self.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
        self.titleVisibility = NSWindowTitleHidden;
        self.delegate = self;
        
        self.opaque = NO;
        [self executeOnAppearanceChange:^(EZBaseQueryWindow *window, BOOL isDarkMode) {
            // Paint paper on the window itself, behind AppKit's content and titlebar layers.
            window.backgroundColor = AppThemeHelper.shared.isMangaInk
                ? [EZGlassStyle windowPaperColorForDarkMode:isDarkMode]
                : NSColor.clearColor;
        }];
        
        [self setupUI];
    }
    return self;
}

- (void)setupUI {
    // On Xcode 16 and before, the titleView is the subviews[1] object
    // On Xcode 26, the titleView is the subviews[2] object
    // But they are all the lastObject of the subviews array.
    // So we use lastObject to get the titleView.
    NSView *themeView = self.contentView.superview;
    NSView *titleView = themeView.subviews.lastObject;

    // Frosted-glass background for the titlebar area, below the titlebar buttons.
    // In Manga Ink mode the window background supplies the paper.
    NSVisualEffectView *titlebarGlassView = [EZBaseQueryWindow glassBackgroundView];
    [titleView addSubview:titlebarGlassView positioned:NSWindowBelow relativeTo:nil];
    [titlebarGlassView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(titleView);
    }];
    [titlebarGlassView executeOnAppearanceChange:^(NSVisualEffectView *view, BOOL isDarkMode) {
        view.hidden = AppThemeHelper.shared.isMangaInk;
    }];

    // Track the mouse over the whole window, for the pinned-window hover fade.
    NSTrackingAreaOptions options = NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect;
    NSTrackingArea *trackingArea = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:options owner:self userInfo:nil];
    [themeView addTrackingArea:trackingArea];

    self.titleBar = [[EZTitlebar alloc] initWithFrame:CGRectMake(0, 0, self.width, 30)];
    [titleView addSubview:self.titleBar];
    [self.titleBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(titleView);
    }];
    
    mm_weakify(self);
    self.titleBar.menuActionBlock = ^(EZTitlebarQuickAction action) {
        mm_strongify(self);
        [self.queryViewController receiveTitlebarAction:action];
    };
}


#pragma mark - Glass background

+ (NSVisualEffectView *)glassBackgroundView {
    NSVisualEffectView *view = [[NSVisualEffectView alloc] init];
    view.material = NSVisualEffectMaterialSidebar;
    view.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    // Always active, because most query windows are non-activating panels.
    view.state = NSVisualEffectStateActive;
    return view;
}

#pragma mark - Setter

- (void)setWindowType:(EZWindowType)windowType {
    _windowType = windowType;
    
    EZBaseQueryViewController *viewController = [[EZBaseQueryViewController alloc] initWithWindowType:windowType];
    self.queryViewController = viewController;
}

- (void)setQueryViewController:(EZBaseQueryViewController *)viewController {
    _queryViewController = viewController;
    
    viewController.baseQueryWindow = self;
    self.contentViewController = viewController;
}

- (void)setPin:(BOOL)pin {
    [self updateWindowLevel:pin];
    self.titleBar.pin = pin;
}

- (void)updateWindowLevel:(BOOL)pin {
    _pin = pin;

    // !!!: Do not use kCGMaximumWindowLevel, otherwise it will obscure the tooltip.
    NSWindowLevel level = pin ? kCGUtilityWindowLevel : kCGNormalWindowLevel;
    self.level = level;

    [self updateHoverTransparency];
}

#pragma mark - Pinned window hover fade

- (void)mouseEntered:(NSEvent *)event {
    self.isMouseInside = YES;
    [self updateHoverTransparency];
}

- (void)mouseExited:(NSEvent *)event {
    self.isMouseInside = NO;
    [self updateHoverTransparency];
}

/// Like a pinned screenshot in CleanShot X: while pinned and you work in another app, hovering
/// the window makes it see-through. Clicking into it (key window) makes it opaque again.
- (void)updateHoverTransparency {
    BOOL shouldFade = self.pin && self.isMouseInside && !self.isKeyWindow
        && MyConfiguration.shared.pinnedWindowFadesOnHover;
    CGFloat targetAlpha = shouldFade ? EZPinnedWindowHoverAlpha : 1.0;
    if (fabs(self.alphaValue - targetAlpha) < 0.01) {
        return;
    }
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.15;
        self.animator.alphaValue = targetAlpha;
    }];
}

#pragma mark - Rewrite

- (BOOL)canBecomeKeyWindow {
    return YES;
}

- (BOOL)canBecomeMainWindow {
    return YES;
}

- (void)orderOut:(id)sender {
    // A hidden window gets no mouseExited:, so reset the hover fade here.
    self.isMouseInside = NO;
    self.alphaValue = 1.0;
    [super orderOut:sender];
}

- (NSTimeInterval)animationResizeTime:(NSRect)newFrame {
    return EZUpdateTableViewRowHeightAnimationDuration;
}


- (void)dealloc {
    MMLogInfo(@"dealloc query window: %@", self);
}

#pragma mark - NSWindowDelegate, NSNotification

- (void)windowDidBecomeKey:(NSNotification *)notification {
    //    MMLogInfo(@"windowDidBecomeKey: %@", self);
    
    // We need to update the window type when the window becomes the key window.
    [EZWindowManager.shared updateFloatingWindowType:self.windowType isShowing:YES];
    
    if (self.didBecomeKeyWindowBlock) {
        self.didBecomeKeyWindowBlock();
    }

    [self updateHoverTransparency];
}

- (void)windowWillClose:(NSNotification *)notification {
    [self.queryViewController cancelAutoQuery];
}

- (void)windowDidResignKey:(NSNotification *)notification {
    //    MMLogInfo(@"windowDidResignKey: %@", self);
    
    // Close floating window when losing focus if it's not pinned or main window.
    [EZWindowManager.shared closeFloatingWindowIfNotPinned:self.windowType exceptWindowType:EZWindowTypeMain];

    [self updateHoverTransparency];
}

- (void)windowDidResize:(NSNotification *)aNotification {
        MMLog(@"windowDidResize: %@, windowType: %ld", @(self.frame), self.windowType);
    
    [[EZLayoutManager shared] updateWindowFrame:self];
    
    if (self.resizeWindowBlock) {
        self.resizeWindowBlock();
    }
    
    if (self.queryViewController.resizeWindowBlock) {
        self.queryViewController.resizeWindowBlock();
    }
}

- (void)windowDidMove:(NSNotification *)notification {
    [[EZLayoutManager shared] updateWindowFrame:self];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    return YES;
}

// Window is hidden or showing.
- (void)windowDidChangeOcclusionState:(NSNotification *)notification {
    //    MMLogInfo(@"window Did Change Occlusion State");
    
    // Window is obscured
    if (self.occlusionState != NSWindowOcclusionStateVisible) {
        
    }
}

@end
