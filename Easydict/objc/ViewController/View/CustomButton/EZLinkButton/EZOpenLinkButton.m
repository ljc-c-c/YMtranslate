//
//  EZLinkButton.m
//  Easydict
//
//  Created by tisfeng on 2022/12/6.
//  Copyright © 2022 izual. All rights reserved.
//

#import "EZOpenLinkButton.h"
#import "EZWindowManager.h"

static NSString *const EZQueryKey = @"{Query}";

@interface EZOpenLinkButton ()

@end

@implementation EZOpenLinkButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        [self link_setup];
    }
    return self;
}

- (void)link_setup {
    mm_weakify(self);
    [self setClickBlock:^(EZButton *_Nonnull button) {
        mm_strongify(self);
        [self openLink];
    }];

    // Translucent hover, so it reads on both the titlebar and the cards.
    [EZGlassStyle styleIconButton:self symbolName:nil];
}

- (void)setLink:(NSString *)link {
    _link = link;
    
    self.enabled = link.length > 0;
}

- (void)openLink {
    EZBaseQueryViewController *viewController = (EZBaseQueryViewController *)self.window.contentViewController;
    NSString *queryText = viewController.inputText;
    [self openURLWithQueryText:queryText];
}

- (void)openURLWithQueryText:(NSString *)text {
    if (self.link.length == 0) {
        MMLogWarn(@"open link is empty");
        return;
    }

    NSString *queryText = text.ns_trim ?: @"";
    NSString *encodedText = [queryText stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];

    NSString *urlString = [self.link stringByReplacingOccurrencesOfString:EZQueryKey withString:@"%@"];

    if ([urlString containsString:@"%@"]) {
        // https://www.google.com/search?q=hello
        urlString = [NSString stringWithFormat:urlString, encodedText];
    }
    
    /**
     google.com
     dict://when the cat is away, the mice will play
     */
    NSURL *URL = [urlString ns_detectLink] ?: [NSURL URLWithString:urlString];
    
    // If link is EZGoogleWebSearchURL and queryText is a URL, we should open URL directly.
    if ([self.link isEqualToString:EZGoogleWebSearchURL]) {
        NSURL *detectURL = [queryText ns_detectLink];
        if (detectURL) {
            URL = detectURL;
        }
    }
    
    MMLogInfo(@"open url: %@", URL);

    // !!!: when using openURL, URL must has scheme, like https://
    BOOL success = [[NSWorkspace sharedWorkspace] openURL:URL];
    if (success) {
        // When opening a link, do not automatically close main window, or a pinned window.
        [EZWindowManager.shared closeFloatingWindowIfNotPinnedOrMain];
    }
}

@end
