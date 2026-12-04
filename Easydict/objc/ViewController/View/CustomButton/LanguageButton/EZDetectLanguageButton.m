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

@property (nonatomic, strong, nullable) NSMenu *customMenu;

@property (nonatomic, strong) MMOrderedDictionary*languageDict;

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
    
    [EZGlassStyle styleChipButton:self tone:EZGlassChipToneBlue];
    
    mm_weakify(self);
    [self executeOnAppearanceChange:^(EZDetectLanguageButton *button, BOOL isDarkMode) {
        if (button.detectedLanguage.length) {
            [button updateDetectedTitleForDarkMode:isDarkMode];
        }
    }];
    [self setClickBlock:^(EZButton *_Nonnull button) {
        mm_strongify(self);
        
        [self showLanguageMenu];
    }];
}

- (void)updateDetectedTitleForDarkMode:(BOOL)isDarkMode {
    NSString *detectLanguageTitle = [EZLanguageManager.shared showingLanguageName:self.detectedLanguage];
    NSFont *labelFont = [NSFont systemFontOfSize:11];
    NSFont *valueFont = [NSFont systemFontOfSize:11 weight:NSFontWeightMedium];
    NSString *detectedTitle = NSLocalizedString(@"detected", nil);
    NSString *fullTitle = [NSString stringWithFormat:@"%@ %@ ▾", detectedTitle, detectLanguageTitle];
    NSColor *accentText = [EZGlassStyle chipTextColorForTone:EZGlassChipToneBlue isDarkMode:isDarkMode];
    NSMutableAttributedString *attrTitle = [[NSMutableAttributedString alloc] initWithString:fullTitle
                                                                                   attributes:@{
        NSFontAttributeName : labelFont,
        NSForegroundColorAttributeName : NSColor.secondaryLabelColor,
    }];
    
    NSRange valueRange = NSMakeRange(detectedTitle.length + 1, fullTitle.length - detectedTitle.length - 1);
    [attrTitle addAttributes:@{
        NSFontAttributeName : valueFont,
        NSForegroundColorAttributeName : accentText,
    } range:valueRange];
    self.attributedTitle = attrTitle;
    
    CGFloat width = [attrTitle mm_getTextWidth];
    [self mas_updateConstraints:^(MASConstraintMaker *make) {
        make.width.mas_equalTo(width + 16);
    }];
}

- (void)setDetectedLanguage:(EZLanguage)detectedLanguage {
    EZLanguage oldDetectedLanguage = self.detectedLanguage;
    _detectedLanguage = detectedLanguage;

    if (!self.showAutoLanguage && [detectedLanguage isEqualToString:EZLanguageAuto]) {
        [self setAnimatedHidden:YES];
        return;
    }
    
    [self setAnimatedHidden:NO];

    BOOL isDark = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[
        NSAppearanceNameAqua,
        NSAppearanceNameDarkAqua,
    ]] == NSAppearanceNameDarkAqua;
    [self updateDetectedTitleForDarkMode:isDark];

    if ([self.languageDict.allKeys containsObject:detectedLanguage]) {
        [self updateLanguageMenuItem:oldDetectedLanguage state:NSControlStateValueOff];
        [self updateLanguageMenuItem:detectedLanguage state:NSControlStateValueOn];
    }
}


#pragma mark -

- (void)setupMenu {
    if (!self.customMenu) {
        self.customMenu = [NSMenu new];
    }
    [self.customMenu removeAllItems];
    
    NSArray *showingLanguages = [EZLanguageManager.shared allLanguages];
    self.languageDict = [[MMOrderedDictionary alloc] init];
    for (EZLanguage language in showingLanguages) {
        if (![language isEqualToString:EZLanguageAuto]) {
            NSString *languageNameWithFlag = [EZLanguageManager.shared showingLanguageNameWithFlag:language];
            [self.languageDict setObject:languageNameWithFlag forKey:language];
        }
    }
    
    [self.languageDict enumerateKeysAndObjectsUsingBlock:^(EZLanguage _Nonnull key, NSString *_Nonnull obj, NSUInteger idx, BOOL *_Nonnull stop) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:obj action:@selector(clickItem:) keyEquivalent:@""];
        item.tag = idx;
        item.target = self;
        [self.customMenu addItem:item];
    }];
    
    [self updateLanguageMenuItem:self.detectedLanguage state:NSControlStateValueOn];
}

/// Language list in the app's popup menu; the detected language is checked.
- (void)showLanguageMenu {
    [self setupMenu];
    NSArray<EZLanguage> *languages = self.languageDict.sortedKeys;
    NSMutableArray<EZPopupMenuItem *> *items = [NSMutableArray array];
    for (EZLanguage language in languages) {
        [items addObject:[[EZPopupMenuItem alloc] initWithTitle:[self.languageDict objectForKey:language]
                                                         checked:[language isEqualToString:self.detectedLanguage]]];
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

- (void)clickItem:(NSMenuItem *)item {
    EZLanguage selectedLanguage = self.languageDict.sortedKeys[item.tag];
    self.detectedLanguage = selectedLanguage;
    
    if (self.menuItemSeletedBlock) {
        self.menuItemSeletedBlock(self.detectedLanguage);
    }
    self.customMenu = nil;
}

- (void)updateLanguageMenuItem:(EZLanguage)language state:(BOOL)state {
    NSInteger index = [self.languageDict.sortedKeys indexOfObject:language];
    NSMenuItem *selectedItem = [self.customMenu itemWithTag:index];
    selectedItem.state = state;
}


- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    
    // Drawing code here.
}

@end
