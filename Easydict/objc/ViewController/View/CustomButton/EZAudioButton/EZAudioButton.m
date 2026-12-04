//
//  EZAudioButton.m
//  Easydict
//
//  Created by tisfeng on 2023/4/23.
//  Copyright © 2023 izual. All rights reserved.
//

#import "EZAudioButton.h"
#import "NSImage+EZResize.h"
#import "NSImage+EZSymbolmage.h"
#import "NSObject+EZDarkMode.h"

@interface EZAudioButton ()

@property (nonatomic, assign) BOOL isPlaying;

@end

@implementation EZAudioButton

- (instancetype)initWithFrame:(NSRect)frameRect {
    if (self = [super initWithFrame:frameRect]) {
        [self setup];
    }
    return self;
}

- (void)setup {
    self.isPlaying = NO;

    mm_weakify(self);

    [self setClickBlock:^(EZButton *audioButton) {
        mm_strongify(self);
        BOOL isPlaying = self.audioPlayer.isPlaying;

        if (isPlaying) {
            [self.audioPlayer stop];
        } else {
            if (self.playAudioBlock) {
                self.playAudioBlock();
            }
        }
    }];
    
    [self executeOnAppearanceChange:^(EZAudioButton *audioButton, BOOL isDarkMode) {
        [audioButton updateAudioImageAppearance];
    }];
}

- (void)setAudioPlayer:(EZAudioPlayer *)audioPlayer {
    _audioPlayer = audioPlayer;
    
    mm_weakify(self);
    [audioPlayer setPlayingBlock:^(BOOL isPlaying) {
        mm_strongify(self);

        dispatch_async(dispatch_get_main_queue(), ^{
            self.isPlaying = isPlaying;
        });
    }];
}

- (void)setIsPlaying:(BOOL)isPlaying {
    _isPlaying = isPlaying;
        
    NSString *action = isPlaying ? @"Stop" : @"Play";
    self.toolTip = [NSString stringWithFormat:@"%@ Audio", action];

    [self updateAudioImageAppearance];
    
    if (self.playStatus) {
        self.playStatus(isPlaying, self);
    }
}

- (void)setPlayStatus:(void (^)(BOOL, EZAudioButton * _Nonnull))playStatus {
    _playStatus = playStatus;
    
    if (playStatus) {
        // init play status
        playStatus(self.isPlaying, self);
    }
}


- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    
    // Drawing code here.
}

- (NSImage *)baseAudioImage {
    NSString *symbolName = self.isPlaying ? @"pause.fill" : @"speaker.wave.2";
    return [EZGlassStyle symbolImage:symbolName pointSize:13 weight:NSFontWeightMedium];
}

/// Template symbol; tinted with the accent while playing.
- (void)updateAudioImageAppearance {
    self.image = [self baseAudioImage];
    self.imagePosition = NSImageOnly;
    self.imageScaling = NSImageScaleNone;
    self.contentTintColor = self.isPlaying ? [EZGlassStyle accentColor] : [EZGlassStyle iconTintColor:self.isDarkMode];
}

@end
