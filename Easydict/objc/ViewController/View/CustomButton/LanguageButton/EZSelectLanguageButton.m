//
//  EZSelectLanguageButton.m
//  Easydict
//
//  Created by tisfeng on 2022/12/2.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZSelectLanguageButton.h"


@interface EZSelectLanguageButton ()

@property (nonatomic, strong) NSTextField *textField;
@property (nonatomic, strong) NSImageView *imageView;
@property (nonatomic, strong) NSImageView *badgeView;

@end

@implementation EZSelectLanguageButton

DefineMethodMMMake_m(EZSelectLanguageButton);

- (instancetype)init {
    self = [super init];
    if (self) {
        [self setupUI];
        
        self.title = @"";
        self.autoSelectedLanguage = EZLanguageAuto;
        
        mm_weakify(self)
        [self setClickBlock:^(EZButton *_Nonnull button) {
            mm_strongify(self)
            [self showLanguageMenu];
        }];
    }
    return self;
}

- (void)setupUI {
    self.imageView = [NSImageView mm_make:^(NSImageView *_Nonnull imageView) {
        [self addSubview:imageView];
        imageView.image = [EZGlassStyle symbolImage:@"chevron.down" pointSize:8 weight:NSFontWeightBold];
        imageView.imageScaling = NSImageScaleProportionallyDown;
        [imageView executeOnAppearanceChange:^(NSImageView *view, BOOL isDarkMode) {
            view.contentTintColor = [EZGlassStyle iconTintColor:isDarkMode];
        }];
    }];
    
    self.textField = [NSTextField mm_make:^(NSTextField *_Nonnull textField) {
        [self addSubview:textField];
        textField.stringValue = @"";
        textField.editable = NO;
        textField.bordered = NO;
        textField.backgroundColor = NSColor.clearColor;
        textField.font = [NSFont systemFontOfSize:13];
        textField.maximumNumberOfLines = 1;
        textField.lineBreakMode = NSLineBreakByTruncatingTail;
        [textField executeLight:^(NSTextField *label) {
            label.textColor = [NSColor ez_resultTextLightColor];
        } dark:^(NSTextField *label) {
            label.textColor = [NSColor ez_resultTextDarkColor];
        }];
    }];

    // Language badge after the name, the same tile as in the settings language pickers.
    self.badgeView = [NSImageView mm_make:^(NSImageView *_Nonnull imageView) {
        [self addSubview:imageView];
        imageView.imageScaling = NSImageScaleProportionallyUpOrDown;
    }];
}

- (void)updateConstraints {
    __block CGFloat padding = 0;
    CGFloat imageViewWidth = 8;
    [self.imageView mas_remakeConstraints:^(MASConstraintMaker *make) {
        CGFloat leftOffset = 8;
        padding += leftOffset;
        make.left.equalTo(self).offset(leftOffset);
        make.centerY.equalTo(self).offset(1);
        make.width.height.mas_equalTo(imageViewWidth);
    }];
    
    [self.textField sizeToFit];
    CGFloat textFieldWidth = self.textField.width;
    
    [self.textField mas_updateConstraints:^(MASConstraintMaker *make) {
        CGFloat leftOffset = 3;
        padding += leftOffset;
        make.left.equalTo(self.imageView.mas_right).offset(leftOffset);
        make.centerY.equalTo(self);
        make.width.mas_equalTo(textFieldWidth);
    }];

    CGSize badgeSize = CGSizeMake(18, 16);
    [self.badgeView mas_remakeConstraints:^(MASConstraintMaker *make) {
        CGFloat leftOffset = 3;
        padding += leftOffset;
        make.left.equalTo(self.textField.mas_right).offset(leftOffset);

        CGFloat rightOffset = 6;
        padding += rightOffset;
        make.right.equalTo(self).offset(-rightOffset);
        make.centerY.equalTo(self);
        make.size.mas_equalTo(badgeSize);
    }];

    CGFloat width = padding + imageViewWidth + textFieldWidth + badgeSize.width;
    _buttonWidth = width;
    
    [self mas_updateConstraints:^(MASConstraintMaker *make) {
        make.width.mas_equalTo(width);
    }];
    
    [super updateConstraints];
}

#pragma mark -

/// Language list in the app's popup menu; the selected language is checked.
- (void)showLanguageMenu {
    EZLanguageManager *languageManager = EZLanguageManager.shared;
    NSArray<EZLanguage> *languages = languageManager.allLanguages;
    NSMutableArray<EZPopupMenuItem *> *items = [NSMutableArray arrayWithCapacity:languages.count];
    for (EZLanguage language in languages) {
        NSString *languageName = [languageManager showingLanguageName:language];

        if ([language isEqualToString:EZLanguageAuto]) {
            if (EZI18nHelper.shared.isSimplifiedChineseLocalize && self.autoChineseSelectedTitle.length) {
                languageName = self.autoChineseSelectedTitle;
            }
        }

        EZPopupMenuItem *item = [[EZPopupMenuItem alloc] initWithTitle:languageName
                                                               checked:[language isEqualToString:self.selectedLanguage]];
        item.image = [languageManager languageBadgeImage:language];
        [items addObject:item];
    }
    mm_weakify(self);
    [EZPopupMenu showItems:items fromView:self onSelect:^(NSInteger index) {
        mm_strongify(self);
        EZLanguage selectedLanguage = languages[index];
        self.selectedLanguage = selectedLanguage;
        if (self.selectedMenuItemBlock) {
            MMLogInfo(@"selecct: %@", selectedLanguage);
            self.selectedMenuItemBlock(selectedLanguage);
        }
    }];
}

#pragma mark - Setter

- (void)setSelectedLanguage:(EZLanguage)selectedLanguage {
    _selectedLanguage = selectedLanguage;

    EZLanguageManager *languageManager = EZLanguageManager.shared;
    if (selectedLanguage && [languageManager languageModelFromLanguage:selectedLanguage]) {
        NSString *languageName = [languageManager showingLanguageName:selectedLanguage];
        EZLanguage badgeLanguage = selectedLanguage;
        
        NSString *toolTip = nil;
        
        if ([selectedLanguage isEqualToString:EZLanguageAuto]) {
            if (EZI18nHelper.shared.isSimplifiedChineseLocalize && self.autoChineseSelectedTitle.length) {
                languageName = self.autoChineseSelectedTitle;
            }
            badgeLanguage = self.autoSelectedLanguage;
            
            if (![self.autoSelectedLanguage isEqualToString:EZLanguageAuto]) {
                toolTip = [languageManager showingLanguageName:self.autoSelectedLanguage];
            }
        }
        self.textField.stringValue = languageName;
        self.badgeView.image = [languageManager languageBadgeImage:badgeLanguage];
        self.toolTip = toolTip;

        [self setNeedsUpdateConstraints:YES];
    }
}

- (void)setAutoSelectedLanguage:(EZLanguage)selectedLanguage {
    _autoSelectedLanguage = selectedLanguage;
    
    self.selectedLanguage = EZLanguageAuto;
}

- (void)updateTextFieldLayout {
    [self.textField sizeToFit];
    CGRect frame = self.textField.frame;
    MMLogInfo(@"self.textField: %@, %@", @(self.textField.frame), self.textField.stringValue);
    
    [self.textField mas_updateConstraints:^(MASConstraintMaker *make) {
        make.width.mas_equalTo(ceil(frame.size.width));
    }];
    
    [self setNeedsUpdateConstraints:YES];
}

@end
