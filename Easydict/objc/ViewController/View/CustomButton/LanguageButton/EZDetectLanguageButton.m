//
//  EZDetectLanguageButton.m
//  Easydict
//
//  Created by tisfeng on 2022/12/1.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZDetectLanguageButton.h"
#import "EZLanguageManager.h"
#import "NSView+EZAnimatedHidden.h"


@interface EZDetectLanguageButton ()

- (void)updateAttributedTitleForDarkMode:(BOOL)isDarkMode;

@end

@implementation EZDetectLanguageButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        [self setup];
    }
    return self;
}

- (void)setup {
    self.alphaValue = 0;
    self.title = @"";
    
    [EZGlassStyle styleChipButton:self];
    
    mm_weakify(self);
    [self executeOnAppearanceChange:^(EZDetectLanguageButton *button, BOOL isDarkMode) {
        if (button.detectedLanguage.length > 0) {
            [button updateAttributedTitleForDarkMode:isDarkMode];
        }
    }];
    [self setClickBlock:^(EZButton *_Nonnull button) {
        mm_strongify(self);
        
        [self showLanguageMenu];
    }];
}

- (void)setDetectedLanguage:(EZLanguage)detectedLanguage {
    _detectedLanguage = detectedLanguage;
    
    if (!self.showAutoLanguage && [detectedLanguage isEqualToString:EZLanguageAuto]) {
        [self setAnimatedHidden:YES];
        return;
    }
    
    [self setAnimatedHidden:NO];
    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameDarkAqua,
        NSAppearanceNameAqua,
    ]] == NSAppearanceNameDarkAqua;
    [self updateAttributedTitleForDarkMode:isDark];
}

- (void)updateAttributedTitleForDarkMode:(BOOL)isDarkMode {
    NSString *detectLanguageTitle = [EZLanguageManager.shared showingLanguageName:self.detectedLanguage];

    // Button title format: Detected English
    NSFont *titleFont = [NSFont systemFontOfSize:11];
    NSString *detectedTitle = NSLocalizedString(@"detected", nil);
    // Ends with ▾ like the OCR mode button: both open a menu.
    NSString *fullTitle = [NSString stringWithFormat:@"%@ %@ ▾", detectedTitle, detectLanguageTitle];
    NSMutableAttributedString *attrTitle = [[NSMutableAttributedString alloc] initWithString:fullTitle
                                                                                   attributes:@{
        NSFontAttributeName : titleFont,
        NSForegroundColorAttributeName : [EZGlassStyle iconTintColor:isDarkMode],
    }];
    
    NSRange languageRange = NSMakeRange(detectedTitle.length + 1, detectLanguageTitle.length);
    [attrTitle addAttributes:@{
        NSForegroundColorAttributeName : [EZGlassStyle primaryTextColor],
    } range:languageRange];
    self.attributedTitle = attrTitle;
    
    CGFloat width = [attrTitle mm_getTextWidth];
    
    [self mas_updateConstraints:^(MASConstraintMaker *make) {
        make.width.mas_equalTo(width + 16);
    }];
}


#pragma mark -

/// Language list in the app's popup menu; the detected language is checked.
- (void)showLanguageMenu {
    EZLanguageManager *languageManager = EZLanguageManager.shared;
    NSMutableArray<EZLanguage> *languages = [languageManager.allLanguages mutableCopy];
    [languages removeObject:EZLanguageAuto];
    NSMutableArray<EZPopupMenuItem *> *items = [NSMutableArray arrayWithCapacity:languages.count];
    for (EZLanguage language in languages) {
        EZPopupMenuItem *item = [[EZPopupMenuItem alloc] initWithTitle:[languageManager showingLanguageName:language]
                                                               checked:[language isEqualToString:self.detectedLanguage]];
        item.image = [languageManager languageBadgeImage:language];
        [items addObject:item];
    }
    mm_weakify(self);
    [EZPopupMenu showItems:items fromView:self onSelect:^(NSInteger index) {
        mm_strongify(self);
        self.detectedLanguage = languages[index];
        if (self.menuItemSeletedBlock) {
            self.menuItemSeletedBlock(self.detectedLanguage);
        }
    }];
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    
    // Drawing code here.
}

@end
