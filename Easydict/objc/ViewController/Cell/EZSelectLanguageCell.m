//
//  EZSelectLanguageCell.m
//  Easydict
//
//  Created by tisfeng on 2022/11/22.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZSelectLanguageCell.h"
#import "EZSelectLanguageButton.h"
#import "NSColor+MyColors.h"
#import "EZHoverButton.h"

/// Swap icon button that animates only its centered symbol layer while keeping its hover fill stationary.
@interface EZSwapLanguageButton : EZHoverButton

@property (nonatomic, strong) CALayer *iconLayer;

- (void)animateSwap;

@end

@implementation EZSwapLanguageButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        self.title = @"";
        self.iconLayer = [CALayer layer];
        self.iconLayer.anchorPoint = CGPointMake(0.5, 0.5);
        self.iconLayer.contentsGravity = kCAGravityCenter;
        [self.layer addSublayer:self.iconLayer];
        [self executeOnAppearanceChange:^(EZSwapLanguageButton *button, BOOL isDarkMode) {
            [button updateIconImage];
        }];
    }
    return self;
}

- (void)layout {
    [super layout];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.iconLayer.bounds = self.bounds;
    self.iconLayer.position = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    [CATransaction commit];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    if (self.window) {
        [self updateIconImage];
    }
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateIconImage];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self updateIconImage];
}

- (void)updateIconImage {
    NSImage *symbol = [EZGlassStyle symbolImage:@"arrow.left.arrow.right"
                                      pointSize:13
                                         weight:NSFontWeightRegular];
    if (!symbol) {
        return;
    }

    NSSize size = symbol.size;
    if (size.width <= 0 || size.height <= 0) {
        return;
    }

    CGFloat scale = self.window.backingScaleFactor ?: NSScreen.mainScreen.backingScaleFactor ?: 2.0;
    __block CGImageRef cgImage = NULL;
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[
            NSAppearanceNameDarkAqua,
            NSAppearanceNameAqua,
        ]] == NSAppearanceNameDarkAqua;
        NSColor *tintColor = [EZGlassStyle iconTintColor:isDark];
        NSImage *tinted = [NSImage imageWithSize:size flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
            [symbol drawInRect:dstRect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1.0];
            [tintColor set];
            NSRectFillUsingOperation(dstRect, NSCompositingOperationSourceIn);
            return YES;
        }];
        NSRect proposedRect = NSMakeRect(0, 0, size.width, size.height);
        NSAffineTransform *scaleTransform = [NSAffineTransform transform];
        [scaleTransform scaleBy:scale];
        cgImage = [tinted CGImageForProposedRect:&proposedRect
                                         context:nil
                                           hints:@{ NSImageHintCTM: scaleTransform }];
    }];

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.iconLayer.contentsScale = scale;
    self.iconLayer.contents = (__bridge id)cgImage;
    [CATransaction commit];
}

- (void)animateSwap {
    [EZGlassStyle animateSpinLayer:self.iconLayer flipped:self.isFlipped];
}

@end


@interface EZSelectLanguageCell ()

@property (nonatomic, strong) NSView *languageBarView;

@property (nonatomic, strong) EZSelectLanguageButton *fromLanguageButton;
@property (nonatomic, copy) EZLanguage fromLanguage;

@property (nonatomic, strong) EZSwapLanguageButton *transformButton;

@property (nonatomic, strong) EZSelectLanguageButton *toLanguageButton;
@property (nonatomic, copy) EZLanguage toLanguage;

@property (nonatomic, assign) BOOL isTranslating;

@end

@implementation EZSelectLanguageCell


- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        [self setup];
    }
    return  self;
}

- (void)setup {
    self.wantsLayer = YES;

    // Plain row on the window, like the language popups of Apple's Translate app.
    NSView *languageBarView = [[NSView alloc] initWithFrame:self.bounds];
    [self addSubview:languageBarView];
    self.languageBarView = languageBarView;
    [languageBarView ez_applyGlassRole:EZGlassRoleControl cornerRadius:NSHeight(self.bounds) / 2];
    languageBarView.mas_key = @"languageBarView";
    
    
    EZSwapLanguageButton *transformButton = [[EZSwapLanguageButton alloc] init];
    self.transformButton = transformButton;
    [languageBarView addSubview:transformButton];
    NSString *shortcut = @"⌘+T";
    NSString *toolTip = [NSString stringWithFormat:@"%@, %@", NSLocalizedString(@"toggle_languages", nil), shortcut];
    transformButton.toolTip = toolTip;
    
    mm_weakify(self);
    [self.transformButton setClickBlock:^(EZButton *button) {
        mm_strongify(self);
        [self.transformButton animateSwap];
        if (self.toggleTranslationLanguagesBlock) {
            self.toggleTranslationLanguagesBlock();
        } else {
            [self toggleTranslationLanguages];
        }
    }];
    transformButton.mas_key = @"transformButton";
    
    self.fromLanguageButton = [EZSelectLanguageButton mm_make:^(EZSelectLanguageButton *_Nonnull button) {
        [languageBarView addSubview:button];
        
        mm_weakify(self);
        [button setSelectedMenuItemBlock:^(EZLanguage selectedLanguage) {
            mm_strongify(self);
            self.queryModel.userSourceLanguage = selectedLanguage;
            
            if (![selectedLanguage isEqualToString:MyConfiguration.shared.fromLanguage]) {
                MyConfiguration.shared.fromLanguage = selectedLanguage;
                [self enterAction];
            }
        }];
    }];
    self.fromLanguageButton.mas_key = @"fromLanguageButton";
    
    self.toLanguageButton = [EZSelectLanguageButton mm_make:^(EZSelectLanguageButton *_Nonnull button) {
        [languageBarView addSubview:button];
        button.autoChineseSelectedTitle = @"自动选择";

        mm_weakify(self);
        [button setSelectedMenuItemBlock:^(EZLanguage selectedLanguage) {
            mm_strongify(self);
            self.queryModel.userTargetLanguage = selectedLanguage;
            
            if (![selectedLanguage isEqualToString:MyConfiguration.shared.toLanguage]) {
                MyConfiguration.shared.toLanguage = selectedLanguage;
                [self enterAction];
            }
        }];
    }];
    self.toLanguageButton.mas_key = @"toLanguageButton";
}

- (void)updateConstraints {
    [self.languageBarView mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self);
    }];
    [self.languageBarView ez_setGlassCornerRadius:NSHeight(self.bounds) / 2];
    
    CGFloat transformButtonWidth = 24;
    [self.transformButton mas_remakeConstraints:^(MASConstraintMaker *make) {
        make.center.equalTo(self.languageBarView);
        make.width.height.mas_equalTo(transformButtonWidth);
    }];
    
    
    CGFloat halfWidth = (self.width - transformButtonWidth) / 2;
    CGFloat fromButtonMargin = (halfWidth - self.fromLanguageButton.buttonWidth) / 2;
    fromButtonMargin = MAX(fromButtonMargin, 0);
    CGFloat toButtonMargin = (halfWidth - self.toLanguageButton.buttonWidth) / 2;
    toButtonMargin = MAX(toButtonMargin, 0);

    [self.fromLanguageButton mas_updateConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.languageBarView);
        make.height.mas_equalTo(transformButtonWidth);
        make.right.lessThanOrEqualTo(self.transformButton.mas_left).offset(-fromButtonMargin);
    }];
    
    [self.toLanguageButton mas_updateConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.languageBarView);
        make.height.mas_equalTo(transformButtonWidth);
        make.left.greaterThanOrEqualTo(self.transformButton.mas_right).offset(toButtonMargin);
    }];
    
    [super updateConstraints];
}

- (void)layout {
    [super layout];
    [self.languageBarView ez_setGlassCornerRadius:NSHeight(self.languageBarView.bounds) / 2];
}

- (void)setQueryModel:(EZQueryModel *)queryModel {
    _queryModel = queryModel;
    
    self.fromLanguageButton.selectedLanguage = queryModel.userSourceLanguage;
    if (!queryModel.hasUserSourceLanguage) {
        self.fromLanguageButton.autoSelectedLanguage = queryModel.queryFromLanguage;
    }
    
    self.toLanguageButton.selectedLanguage = queryModel.userTargetLanguage;
    if (!queryModel.hasUserTargetLanguage) {
        self.toLanguageButton.autoSelectedLanguage = queryModel.queryTargetLanguage;
    }
}

- (BOOL)canToggleTranslationLanguages {
    EZLanguage fromLang = self.queryModel.userSourceLanguage;
    EZLanguage toLang = self.queryModel.userTargetLanguage;
    if (fromLang.length == 0 || toLang.length == 0) {
        return NO;
    }
    return ![fromLang isEqualToString:toLang];
}

- (void)toggleTranslationLanguages {
    if (![self canToggleTranslationLanguages]) {
        return;
    }

    EZLanguage fromLang = self.queryModel.userSourceLanguage;
    EZLanguage toLang = self.queryModel.userTargetLanguage;

    MyConfiguration.shared.fromLanguage = toLang;
    MyConfiguration.shared.toLanguage = fromLang;

    [self.fromLanguageButton setSelectedLanguage:toLang];
    [self.toLanguageButton setSelectedLanguage:fromLang];

    [self enterAction];
}

// TODO: need to optimize. This should not use EZConfiguration directly.
- (void)enterAction {
    MMLogInfo(@"enterAction");
    
    [self setNeedsUpdateConstraints:YES];
    
    if (self.enterActionBlock) {
        self.enterActionBlock(MyConfiguration.shared.fromLanguage, MyConfiguration.shared.toLanguage);
    }
}

- (void)dealloc {
//    MMLogInfo(@"dealloc: %@", self);
}

@end
