//
//  EZResultView.m
//  Easydict
//
//  Created by tisfeng on 2022/11/9.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZResultView.h"
#import "EZHoverButton.h"
#import "EZLoadingAnimationView.h"
#import "NSImage+EZSymbolmage.h"
#import "NSObject+EZDarkMode.h"
#import "NSObject+EZWindowType.h"


@interface EZResultView ()

@property (nonatomic, strong) NSView *topBarView;
/// The result whose content last faded in, so streaming updates do not replay the animation.
@property (nonatomic, weak, nullable) EZQueryResult *contentAppearedResult;
@property (nonatomic, copy, nullable) NSString *arrowSymbolName;
@property (nonatomic, strong) NSImageView *serviceIcon;
@property (nonatomic, strong) NSTextField *serviceNameLabel;
@property (nonatomic, strong) EZButton *serviceModelButton;
@property (nonatomic, strong) EZButton *promptModeButton;
@property (nonatomic, strong) NSImageView *errorImageView;
@property (nonatomic, strong) EZLoadingAnimationView *loadingView;
@property (nonatomic, strong) EZHoverButton *arrowButton;
@property (nonatomic, strong) EZHoverButton *stopButton;
@property (nonatomic, strong) EZHoverButton *retryButton;

@end

@implementation EZResultView

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [self setup];
    }
    return self;
}

- (void)setup {
    [NSNotificationCenter.defaultCenter addObserver:self
                                          selector:@selector(copilotModelsDidChange:)
                                              name:NSNotification.githubCopilotModelsDidChange
                                            object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self
                                          selector:@selector(promptModeDidChange:)
                                              name:EZTranslationPromptModeStore.didChangeNotificationName
                                            object:nil];
    [self ez_applyGlassRole:EZGlassRoleCard cornerRadius:EZGlassCardCornerRadius];
    
    mm_weakify(self);
    
    self.topBarView = [NSView mm_make:^(NSView *_Nonnull view) {
        mm_strongify(self);
        [self addSubview:view];
        // Transparent: the header sits on the card's glass.
    }];
    self.topBarView.mas_key = @"topBarView";
    
    // Add tap gesture recognizer to topBarView
    NSClickGestureRecognizer *topBarTapRecognizer = [[NSClickGestureRecognizer alloc] initWithTarget:self action:@selector(handleTopBarTap:)];
    [self.topBarView addGestureRecognizer:topBarTapRecognizer];

    self.serviceIcon = [NSImageView mm_make:^(NSImageView *imageView) {
        mm_strongify(self);
        [self addSubview:imageView];
        [imageView setImage:[NSImage imageNamed:@"Apple Translate"]];
    }];
    self.serviceIcon.mas_key = @"typeImageView";
    
    self.serviceNameLabel = [NSTextField mm_make:^(NSTextField *label) {
        mm_strongify(self);
        [self addSubview:label];
        label.editable = NO;
        label.bordered = NO;
        label.backgroundColor = NSColor.clearColor;
        label.alignment = NSTextAlignmentCenter;
        label.maximumNumberOfLines = 1;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.cell.truncatesLastVisibleLine = YES;
        
        [label executeLight:^(NSTextField *label) {
            label.textColor = [NSColor ez_resultTextLightColor];
        } dark:^(NSTextField *label) {
            label.textColor = [NSColor ez_resultTextDarkColor];
        }];
    }];
    self.serviceNameLabel.mas_key = @"typeLabel";
    
    self.serviceModelButton = [[EZButton alloc] init];
    [self addSubview:self.serviceModelButton];
    self.serviceModelButton.bordered = NO;
    self.serviceModelButton.titleFont = [NSFont systemFontOfSize:10.5 weight:NSFontWeightMedium];
    self.serviceModelButton.lineBreakMode = NSLineBreakByTruncatingTail;
    [EZGlassStyle styleChipButton:self.serviceModelButton];
    [self.serviceModelButton executeOnAppearanceChange:^(EZButton *button, BOOL isDarkMode) {
        button.titleColor = [EZGlassStyle iconTintColor:isDarkMode];
    }];
    self.serviceModelButton.mas_key = @"modelButton";

    self.promptModeButton = [[EZButton alloc] init];
    [self addSubview:self.promptModeButton];
    self.promptModeButton.bordered = NO;
    self.promptModeButton.titleFont = [NSFont systemFontOfSize:10.5 weight:NSFontWeightMedium];
    self.promptModeButton.lineBreakMode = NSLineBreakByTruncatingTail;
    [EZGlassStyle styleChipButton:self.promptModeButton tone:EZGlassChipToneBlue];
    [self.promptModeButton executeOnAppearanceChange:^(EZButton *button, BOOL isDarkMode) {
        mm_strongify(self);
        [self applyPromptModeButtonColorsForDarkMode:isDarkMode];
    }];
    self.promptModeButton.mas_key = @"promptModeButton";
    self.promptModeButton.hidden = YES;
    
    self.errorImageView = [NSImageView mm_make:^(NSImageView *imageView) {
        mm_strongify(self);
        [self addSubview:imageView];
        imageView.hidden = YES;
        NSImage *image = [NSImage imageNamed:@"disabled"];
        [imageView setImage:image];
    }];
    self.errorImageView.mas_key = @"errorImageView";
    
    EZLoadingAnimationView *loadingView = [[EZLoadingAnimationView alloc] init];
    [self addSubview:loadingView];
    self.loadingView = loadingView;
    
    EZWordResultView *wordResultView = [[EZWordResultView alloc] initWithFrame:self.bounds];
    [self addSubview:wordResultView];
    self.wordResultView = wordResultView;
    
    [wordResultView setDidFinishLoadingHTMLBlock:^{
        mm_strongify(self);
        [self.loadingView startLoading:NO];
    }];
    
    EZHoverButton *arrowButton = [[EZHoverButton alloc] init];
    self.arrowButton = arrowButton;
    [self addSubview:arrowButton];
    self.arrowButton.mas_key = @"arrowButton";

    [self executeOnAppearanceChange:^(EZResultView *view, BOOL isDarkMode) {
        [view updateArrowButtonImage];
    }];

    // Add `handleTopBarTap:` action to arrowButton
    arrowButton.target = self;
    arrowButton.action = @selector(handleTopBarTap:);
    
    EZHoverButton *stopButton = [[EZHoverButton alloc] init];
    self.stopButton = stopButton;
    [self addSubview:stopButton];
    [EZGlassStyle styleIconButton:stopButton symbolName:@"stop.circle"];
    stopButton.mas_key = @"stopButton";
    stopButton.hidden = YES;
    
    [stopButton setClickBlock:^(EZButton *_Nonnull button) {
        mm_strongify(self);
        [self.result.queryModel stopServiceRequest:self.result.serviceTypeWithUniqueIdentifier];
        self.result.isStreamFinished = YES;
        [self updateLoadingAnimation];
        button.hidden = YES;
    }];
    
    EZHoverButton *retryButton = [[EZHoverButton alloc] init];
    self.retryButton = retryButton;
    [self addSubview:retryButton];
    retryButton.mas_key = @"retryButton";
    retryButton.hidden = YES;

    [self executeOnAppearanceChange:^(EZResultView *view, BOOL isDarkMode) {
        [view updateRetryButtonImage];
    }];
    
    [retryButton setClickBlock:^(EZButton *button) {
        mm_strongify(self);
        if (self.retryBlock) {
            self.retryBlock(self.result);
        }
    }];
    
    
    CGSize iconSize = CGSizeMake(18, 18);
    
    [self updateArrowButton];
    
    [self.topBarView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self);
        make.height.mas_equalTo(EZResultViewMiniHeight);
    }];
    
    [self.serviceIcon mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.topBarView).offset(12);
        make.centerY.equalTo(self.topBarView);
        make.size.mas_equalTo(iconSize);
    }];
    
    [self.serviceNameLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.serviceIcon.mas_right).offset(7);
        make.centerY.equalTo(self.topBarView).offset(0);
    }];
    
    [self.serviceModelButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.serviceNameLabel.mas_right).offset(8);
        make.centerY.equalTo(self.topBarView);
        make.height.mas_equalTo(18);
    }];

    [self.promptModeButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.serviceModelButton.mas_right).offset(5);
        make.centerY.equalTo(self.topBarView);
        make.height.mas_equalTo(18);
    }];
    
    [self.errorImageView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.promptModeButton.mas_right).offset(5);
        make.centerY.equalTo(self.topBarView);
        make.size.mas_equalTo(iconSize);
    }];
    
    [self.loadingView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.promptModeButton.mas_right).offset(3);
        make.centerY.equalTo(self.topBarView);
        make.height.equalTo(self.topBarView);
    }];
    
    [self.arrowButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.topBarView.mas_right).offset(-8);
        make.centerY.equalTo(self.topBarView);
        make.size.mas_equalTo(CGSizeMake(24, 24));
    }];
    
    [self.stopButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.arrowButton.mas_left).offset(-2);
        make.centerY.equalTo(self.topBarView);
        make.size.mas_equalTo(CGSizeMake(24, 24));
    }];
    
    [self.retryButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.arrowButton.mas_left).offset(-2);
        make.centerY.equalTo(self.topBarView);
        make.size.mas_equalTo(CGSizeMake(24, 24));
    }];
}

#pragma mark - Gesture Recognizer Action

- (void)handleTopBarTap:(NSClickGestureRecognizer *)gestureRecognizer {

    if (!self.result.isCombinedOCRInProgress && !self.result.hasShowingResult && self.result.queryModel.queryText.length == 0) {
        MMLogWarn(@"query text is empty");
        return;
    }

    BOOL oldIsShowing = self.result.isShowing;
    BOOL newIsShowing = !oldIsShowing;
    self.result.isShowing = newIsShowing;
    MMLogInfo(@"点击 topBarView, show: %@", @(newIsShowing));

    if (newIsShowing) {
        self.result.manualShow = YES;
    }

    [self updateArrowButton];

    if (self.clickArrowBlock) {
        self.clickArrowBlock(self.result);
    }

    // TODO: add arrow rotate animation.
    // [self rotateArrowButton];
}

#pragma mark - Setter

- (void)setResult:(EZQueryResult *)result {
    _result = result;
    
    EZQueryService *service = self.service;
    NSString *iconName = service.iconName ?: result.serviceTypeWithUniqueIdentifier;
    self.serviceIcon.image = [NSImage imageNamed:iconName];
    
    NSString *serviceName = [service displayName] ?: result.serviceTypeWithUniqueIdentifier;
    self.serviceNameLabel.attributedStringValue = [NSAttributedString mm_attributedStringWithString:serviceName font:[NSFont systemFontOfSize:13 weight:NSFontWeightSemibold]];
    self.serviceNameLabel.toolTip = serviceName;
    
    mm_weakify(self);
    
    if ([self isLLLStreamService:service]) {
        [self updateServiceModelButton];
        [self updatePromptModeButton];

        [self.serviceModelButton setClickBlock:^(EZButton *_Nonnull button) {
            mm_strongify(self);
            [self showModelSelectionMenu:button];
        }];
        [self.promptModeButton setClickBlock:^(EZButton *_Nonnull button) {
            mm_strongify(self);
            [self showPromptModeSelectionMenu:button];
        }];
    } else {
        self.serviceModelButton.title = @"";
        self.serviceModelButton.hoverTitle = @"";
        self.serviceModelButton.highlightTitle = @"";
        self.serviceModelButton.toolTip = nil;
        self.serviceModelButton.clickBlock = nil;

        self.promptModeButton.hidden = YES;
        self.promptModeButton.title = @"";
        self.promptModeButton.hoverTitle = @"";
        self.promptModeButton.highlightTitle = @"";
        self.promptModeButton.toolTip = nil;
        self.promptModeButton.clickBlock = nil;
    }
    
    self.wordResultView.service = service;
    [self.wordResultView refreshWithResult:result];
    
    [self.wordResultView setUpdateViewHeightBlock:^(CGFloat wordResultViewHeight) {
        mm_strongify(self);
        [self updateWordResultViewHeight:wordResultViewHeight];
    }];
    
    [self updateExpandedState];

    // Fade the content in the first time it shows for this result (and again after collapsing).
    BOOL showsContent = result.hasShowingResult && result.isShowing;
    if (showsContent && self.contentAppearedResult != result) {
        self.contentAppearedResult = result;
        [EZGlassStyle animateAppear:self.wordResultView];
    } else if (!showsContent) {
        self.contentAppearedResult = nil;
    }
    
    // animation need right frame, but result may change, so have to layout frame.
    [self updateLoadingAnimation];
    
    // Maybe model changed, call updateConstraints to update button size.
    [self setNeedsUpdateConstraints:YES];
}

- (void)setQueryTextBlock:(void (^)(NSString *_Nonnull))clickTextBlock {
    _queryTextBlock = clickTextBlock;
    self.wordResultView.queryTextBlock = clickTextBlock;
}

#pragma mark -

- (void)updateConstraints {
    [self.serviceNameLabel mas_updateConstraints:^(MASConstraintMaker *make) {
        // 127 is the lenght of "自定义 OpenAI 翻译" / "Built-In AI Translate"
        make.width.mas_lessThanOrEqualTo(127 * [self windowWidthRatio]);
    }];
    
    CGFloat modelButtonWidth = 0;
    CGFloat promptModeButtonWidth = 0;
    if ([self isLLLStreamService:self.service]) {
        [self.serviceModelButton sizeToFit];
        modelButtonWidth = MIN(self.serviceModelButton.width + 12, 124 * [self windowWidthRatio]);

        [self.promptModeButton sizeToFit];
        promptModeButtonWidth = MIN(self.promptModeButton.width + 12, 76 * [self windowWidthRatio]);

        // Longer names (such as English service names) must not push the chips under the trailing
        // buttons: shrink the model chip, which truncates its title, so the row fits.
        CGFloat nameWidth = MIN(self.serviceNameLabel.intrinsicContentSize.width, 127 * [self windowWidthRatio]);
        CGFloat leadingWidth = 12 + 18 + 7 + nameWidth + 8;
        // Arrow button (8 + 24) and stop/retry button (2 + 24), plus a small gap.
        CGFloat trailingWidth = 8 + 24 + 2 + 24 + 4;
        CGFloat availableWidth = self.width - leadingWidth - 5 - promptModeButtonWidth - trailingWidth;
        if (self.width > 0) {
            modelButtonWidth = MAX(MIN(modelButtonWidth, availableWidth), 36);
        }
    }

    [self.serviceModelButton mas_updateConstraints:^(MASConstraintMaker *make) {
        make.width.mas_equalTo(modelButtonWidth);
    }];
    [self.promptModeButton mas_updateConstraints:^(MASConstraintMaker *make) {
        make.width.mas_equalTo(promptModeButtonWidth);
    }];
    
    [super updateConstraints];
}

- (CGFloat)windowWidthRatio {
    // if minimumWindowWidth = 360, self.width = 340
    CGFloat minimumWindowWidth = [EZLayoutManager.shared minimumWindowSize:self.associatedWindowType].width;
    CGFloat miniSelfWidth = minimumWindowWidth - EZHorizontalCellSpacing_10 * 2;
    CGFloat ratio = self.width / miniSelfWidth;
    return ratio;
}

#pragma mark - Public Methods

- (void)updateLoadingAnimation {
    [self startOrStopLoadingAnimation:self.result.isLoading];
}

- (void)startOrStopLoadingAnimation:(BOOL)isLoading {
    if (isLoading) {
        self.errorImageView.hidden = YES;
    }
    [self.loadingView startLoading:isLoading];
}

#pragma mark - Update UI

- (void)updateExpandedState {
    [self updateAllButtonStatus];
    CGFloat contentHeight = self.wordResultView.viewHeight ?: self.result.webViewManager.wordResultViewHeight;
    [self updateWordResultViewHeight:contentHeight];
}

- (void)updateWordResultViewHeight:(CGFloat)wordResultViewHeight {
    if (self.result.htmlString.length) {
        self.result.webViewManager.wordResultViewHeight = wordResultViewHeight;
        
        if (wordResultViewHeight) {
            self.result.isLoading = NO;
        }
    }
    
    [self.wordResultView mas_updateConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.topBarView.mas_bottom);
        make.left.right.equalTo(self);
        
        make.height.mas_equalTo(wordResultViewHeight);
    }];
    
    CGFloat viewHeight = EZResultViewMiniHeight;
    if (self.result.hasShowingResult && self.result.isShowing) {
        viewHeight = EZResultViewMiniHeight + wordResultViewHeight;
//        MMLogInfo(@"show result view height: %@", @(self.height));
    }
    self.result.viewHeight = viewHeight;
//    MMLogInfo(@"%@, result view height: %@", result.serviceType, @(viewHeight));
}


- (void)updateAllButtonStatus {
    [self updateErrorImage];
    
    [self updateRetryButton];
    [self updateStopButton];
    [self updateArrowButton];
}

- (void)updateErrorImage {
    EZQueryErrorType type = self.result.error.type;
    BOOL warningType = (
        type == EZQueryErrorTypeUnsupportedLanguage ||
        type == EZQueryErrorTypeUnsupportedQueryType ||
        (type == EZQueryErrorTypeNoResult && !self.service.isStream)
    );

    BOOL showWarningImage = !self.result.isCombinedOCRFailure && !self.result.hasTranslatedResult && warningType;
    self.errorImageView.hidden = !showWarningImage;
    
    NSString *errorImageName = @"disabled";
    if (!self.result.isWarningErrorType) {
        errorImageName = @"error";
    }
    NSImage *errorImage = [NSImage imageNamed:errorImageName];
    self.errorImageView.image = errorImage;
}

- (void)updateRetryButton {
    // Do not show retry button for warning error type.
    BOOL showRetryButton = self.result.error && (!self.result.isWarningErrorType);
    self.retryButton.hidden = !showRetryButton;
    self.retryButton.toolTip = NSLocalizedString(@"retry", nil);
}

- (void)updateStopButton {
    BOOL showStopButton = NO;
    
    if (self.service.isStream) {
        showStopButton = self.result.isCombinedOCRInProgress || (self.result.hasTranslatedResult && !self.result.isStreamFinished);
    }
    
    self.stopButton.hidden = !showStopButton;
    self.stopButton.toolTip = NSLocalizedString(@"stop", nil);
}

- (void)updateArrowButton {
    self.arrowButton.toolTip = self.result.isShowing ? NSLocalizedString(@"hide", nil) : NSLocalizedString(@"show", nil);
    [self updateArrowButtonImage];
}

- (BOOL)isLLLStreamService:(EZQueryService *)service {
    return [service isKindOfClass:[EZStreamService class]];
}

- (void)showModelSelectionMenu:(EZButton *)sender {
    EZStreamService *service = (EZStreamService *)self.service;
    if (![self isLLLStreamService:service]) {
        return;
    }

    NSArray<NSString *> *models = service.selectableModels;
    NSMutableArray<EZPopupMenuItem *> *items = [NSMutableArray array];
    for (NSString *model in models) {
        EZPopupMenuItem *item = [[EZPopupMenuItem alloc] initWithTitle:[service modelSelectionTitleFor:model]
                                                               checked:[model isEqualToString:service.model]];
        item.toolTip = model.length ? model : item.title;
        [items addObject:item];
    }
    NSString *hint = service.modelSelectionHint;
    if (hint.length) {
        EZPopupMenuItem *hintItem = [[EZPopupMenuItem alloc] initWithTitle:hint checked:NO];
        hintItem.isEnabled = NO;
        hintItem.hasSeparatorBefore = YES;
        [items addObject:hintItem];
    }
    mm_weakify(self);
    [EZPopupMenu showItems:items fromView:sender onSelect:^(NSInteger index) {
        mm_strongify(self);
        if (index >= (NSInteger)models.count || self.service != service) {
            return;
        }
        [service selectModel:models[index]];
        [self updateServiceModelButton];
    }];
}

- (void)updateServiceModelButton {
    if (![self isLLLStreamService:self.service]) {
        return;
    }
    EZStreamService *service = (EZStreamService *)self.service;
    // Relay providers prefix models with a route, e.g. `auto/deepseek-v4.1-flash`: show the model
    // only, the full name stays in the tooltip.
    NSString *shortName = [service.modelDisplayName componentsSeparatedByString:@"/"].lastObject ?: @"";
    NSString *title = (service.selectableModels.count > 1 && shortName.length > 0)
        ? [NSString stringWithFormat:@"%@ ▾", shortName]
        : shortName;
    self.serviceModelButton.title = title;
    self.serviceModelButton.hoverTitle = title;
    self.serviceModelButton.highlightTitle = title;
    self.serviceModelButton.toolTip = [service modelSelectionTitleFor:service.model];
    [self setNeedsUpdateConstraints:YES];
}

- (void)showPromptModeSelectionMenu:(EZButton *)sender {
    EZStreamService *service = (EZStreamService *)self.service;
    if (![self isLLLStreamService:service]) {
        return;
    }

    NSString *serviceType = service.serviceType ?: @"";
    NSArray<NSString *> *titles = [EZTranslationPromptModeStore optionTitlesForServiceType:serviceType];
    NSArray<NSString *> *modeIDs = [EZTranslationPromptModeStore optionIDsForServiceType:serviceType];
    NSString *currentID = [EZTranslationPromptModeStore activeModeIDForServiceType:serviceType];
    NSMutableArray<EZPopupMenuItem *> *items = [NSMutableArray arrayWithCapacity:titles.count];
    for (NSUInteger i = 0; i < titles.count; i++) {
        [items addObject:[[EZPopupMenuItem alloc] initWithTitle:titles[i]
                                                        checked:[modeIDs[i] isEqualToString:currentID]]];
    }

    mm_weakify(self);
    [EZPopupMenu showItems:items fromView:sender onSelect:^(NSInteger index) {
        mm_strongify(self);
        if (index < 0 || index >= (NSInteger)modeIDs.count || self.service != service) {
            return;
        }
        NSString *selectedID = modeIDs[index];
        BOOL changed = ![selectedID isEqualToString:[EZTranslationPromptModeStore activeModeIDForServiceType:serviceType]];
        [EZTranslationPromptModeStore selectModeWithID:selectedID forServiceType:serviceType];
        [self updatePromptModeButton];
        if (changed && self.retryBlock && self.result && self.result.queryModel.queryText.length > 0) {
            self.retryBlock(self.result);
        }
    }];
}

- (EZGlassChipTone)currentPromptModeTone {
    NSString *serviceType = self.service.serviceType ?: @"";
    NSString *modeID = [EZTranslationPromptModeStore activeModeIDForServiceType:serviceType];
    if ([modeID isEqualToString:@"default"]
        || [modeID isEqualToString:@"daily"]
        || [modeID isEqualToString:@"concise"]) {
        return EZGlassChipToneBlue;
    }
    if ([modeID isEqualToString:@"manga"] || [modeID isEqualToString:@"detailed"]) {
        return EZGlassChipToneOrange;
    }
    if ([modeID isEqualToString:@"academic"]) {
        return EZGlassChipToneIndigo;
    }
    return EZGlassChipToneTeal;
}

- (void)applyPromptModeButtonColorsForDarkMode:(BOOL)isDarkMode {
    EZGlassChipTone tone = [self currentPromptModeTone];
    [EZGlassStyle styleChipButton:self.promptModeButton tone:tone];
    NSColor *textColor = [EZGlassStyle chipTextColorForTone:tone isDarkMode:isDarkMode];
    self.promptModeButton.titleHoverColor = textColor;
    self.promptModeButton.titleHighlightColor = textColor;
    self.promptModeButton.titleColor = textColor;
}

- (void)updatePromptModeButton {
    if (![self isLLLStreamService:self.service]) {
        self.promptModeButton.hidden = YES;
        return;
    }
    self.promptModeButton.hidden = NO;
    NSString *serviceType = self.service.serviceType ?: @"";
    NSString *modeName = [EZTranslationPromptModeStore currentTitleForServiceType:serviceType];
    NSString *title = [NSString stringWithFormat:@"%@ ▾", modeName];
    self.promptModeButton.title = title;
    self.promptModeButton.hoverTitle = title;
    self.promptModeButton.highlightTitle = title;
    self.promptModeButton.toolTip = [NSString stringWithFormat:@"%@: %@",
                                     NSLocalizedString(@"prompt_mode.switcher.tooltip", nil),
                                     modeName];
    BOOL isDark = [self.promptModeButton.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameAqua,
        NSAppearanceNameDarkAqua,
    ]] == NSAppearanceNameDarkAqua;
    [self applyPromptModeButtonColorsForDarkMode:isDark];
    [self setNeedsUpdateConstraints:YES];
}

- (void)promptModeDidChange:(NSNotification *)notification {
    if ([self isLLLStreamService:self.service]) {
        [self updatePromptModeButton];
    }
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)copilotModelsDidChange:(NSNotification *)notification {
    if ([self.service isKindOfClass:EZGitHubCopilotService.class]) {
        [self updateServiceModelButton];
    }
}

#pragma mark - Animation

- (void)rotateArrowButton {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    animation.fromValue = @(0);
    animation.toValue = [NSNumber numberWithFloat:-90 * (M_PI / 180.0f)];
    animation.cumulative = YES;
    animation.repeatCount = 1;
    animation.duration = 1;
    
    CGRect oldRect = self.arrowButton.layer.frame;
    self.arrowButton.layer.anchorPoint = CGPointMake(0.5f, 0.5f);
    self.arrowButton.layer.frame = oldRect;
    
    [self.arrowButton.layer addAnimation:animation forKey:@"animation"];
}

// add color animation for view. color from white to gray
- (void)addColorAnimationForView:(NSView *)view {
    CABasicAnimation *colorAnimation = [CABasicAnimation animationWithKeyPath:@"backgroundColor"];
    colorAnimation.fromValue = (id)[NSColor whiteColor].CGColor;
    colorAnimation.toValue = (id)[NSColor grayColor].CGColor;
    colorAnimation.duration = 0.5;
    colorAnimation.repeatCount = MAXFLOAT;
    colorAnimation.autoreverses = YES;
    [view.layer addAnimation:colorAnimation forKey:@"colorAnimation"];
}

// add scale animation for view. scale from 1.0 to 1.8
- (void)addScaleAnimationForView:(NSView *)view {
    CAKeyframeAnimation *animation = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    animation.values = @[ @1.0, @1.8, @1.0 ];
    animation.repeatCount = MAXFLOAT;
    animation.duration = 0.6;
    [view.layer addAnimation:animation forKey:@"animation"];
}

// add rotation animation for view. rotation from 0 to 90
- (void)addRotationAnimationForView:(NSView *)view {
    CABasicAnimation *animation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    animation.fromValue = @(0);
    animation.toValue = [NSNumber numberWithFloat:90 * (M_PI / 180.0f)];
    animation.cumulative = YES;
    animation.repeatCount = MAXFLOAT;
    animation.duration = 1;
    [view.layer addAnimation:animation forKey:@"animation"];
}

// add animation group for view. group include scale and rotation animation
- (void)addAnimationGroupForView:(NSView *)view {
    CAKeyframeAnimation *scaleAnimation = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    scaleAnimation.values = @[ @1.0, @1.8, @1.0 ];
    scaleAnimation.repeatCount = MAXFLOAT;
    scaleAnimation.duration = 0.6;
    
    CABasicAnimation *rotationAnimation = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    rotationAnimation.fromValue = @(0);
    rotationAnimation.toValue = [NSNumber numberWithFloat:90 * (M_PI / 180.0f)];
    rotationAnimation.cumulative = YES;
    rotationAnimation.repeatCount = MAXFLOAT;
    rotationAnimation.duration = 1;
    
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[ scaleAnimation, rotationAnimation ];
    group.duration = 1;
    group.repeatCount = MAXFLOAT;
    [view.layer addAnimation:group forKey:@"group"];
}

- (void)updateArrowButtonImage {
    NSString *symbolName = self.result.isShowing ? @"chevron.down" : @"chevron.right";
    if ([self.arrowSymbolName isEqualToString:symbolName]) {
        return;
    }
    BOOL animated = self.arrowSymbolName != nil;
    self.arrowSymbolName = symbolName;
    if (animated && self.arrowButton.layer) {
        CATransition *fade = [CATransition animation];
        fade.type = kCATransitionFade;
        fade.duration = 0.18;
        [self.arrowButton.layer addAnimation:fade forKey:@"ez_chevron"];
    }
    [self setSymbol:symbolName onButton:self.arrowButton];
}

/// Sets a template symbol; the button's glass style (set once at creation) tints it.
- (void)setSymbol:(NSString *)symbolName onButton:(NSButton *)button {
    button.image = [EZGlassStyle symbolImage:symbolName pointSize:12 weight:NSFontWeightSemibold];
    button.imagePosition = NSImageOnly;
    button.imageScaling = NSImageScaleNone;
}

- (void)updateRetryButtonImage {
    [self setSymbol:@"arrow.clockwise" onButton:self.retryButton];
}

@end
