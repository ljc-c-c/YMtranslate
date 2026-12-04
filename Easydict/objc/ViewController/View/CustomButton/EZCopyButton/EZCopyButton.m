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

@implementation EZCopyButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        [self setup];
    }
    return self;
}

- (void)setup {
    [EZGlassStyle styleIconButton:self symbolName:@"doc.on.doc"];
    self.image = [EZGlassStyle symbolImage:@"doc.on.doc" pointSize:12 weight:NSFontWeightMedium];
    
    NSString *action = NSLocalizedString(@"copy_text", nil);
    self.toolTip = [NSString stringWithFormat:@"%@", action];
}

@end
