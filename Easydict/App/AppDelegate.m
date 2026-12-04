//
//  AppDelegate.m
//  Easydict
//
//  Created by tisfeng on 2022/10/30.
//  Copyright © 2023 izual. All rights reserved.
//

#import "AppDelegate.h"
#import "AppDelegate+EZURLScheme.h"


@interface AppDelegate ()

@end

@implementation AppDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    MMLogInfo(@"程序启动");

    [ShortcutManager.shared setupShortcut];

    [EZWindowManager.shared showMainWindowIfNeeded];
    
    [self registerRouters];
    
    [DarkModeManager.shared updateDarkMode:MyConfiguration.shared.appearance];

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(vocabularyNotebookWriteFailed:)
                                                 name:NSNotification.vocabularyNotebookWriteFailed
                                               object:nil];

    if ([self wasLaunchedByUser]) {
        [self openSettingsWindow];
    }
}

/// YES when the user opened the app (launcher, Finder, Dock), not at login, from a URL scheme or a service.
/// Must be called from applicationDidFinishLaunching, while the launch Apple event is current.
- (BOOL)wasLaunchedByUser {
    NSAppleEventDescriptor *event = NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    if (event.eventID != kAEOpenApplication) {
        return NO;
    }
    BOOL launchedAtLogin = [event paramDescriptorForKeyword:keyAEPropData].enumCodeValue == keyAELaunchedAsLogInItem;
    return !launchedAtLogin;
}

/// Open the settings window, e.g. when the user opens the menu bar app from a launcher.
- (void)openSettingsWindow {
    // Give the SwiftUI menu bar scene that handles this notification a moment to be ready.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [NSApp activateIgnoringOtherApps:YES];
        [[NSNotificationCenter defaultCenter] postNotificationName:EZOpenSettingsNotification object:nil];
    });
}

- (void)vocabularyNotebookWriteFailed:(NSNotification *)notification {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSAlert *alert = [[NSAlert alloc] init];
        alert.alertStyle = NSAlertStyleWarning;
        alert.messageText = NSLocalizedString(@"vocabulary_notebook.write_failed_message", nil);
        alert.informativeText = notification.userInfo[UserInfoKey.vocabularyNotebookDirectory];
        [alert addButtonWithTitle:NSLocalizedString(@"ok", nil)];
        [alert runModal];
    });
}

#pragma mark - NSApplicationDelegate

- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)application {
    return NO;
}

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    // Fix https://github.com/tisfeng/Easydict/issues/447
    [EZWindowManager.shared showMainWindowIfNeeded];

    // Opening the already running menu bar app again (launcher, Finder, Dock) shows settings.
    [self openSettingsWindow];

    return YES;
}

@end
