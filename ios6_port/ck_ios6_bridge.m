//
//  ck_ios6_bridge.m
//  Omnispeak iOS 6 Entry, Episode Launcher & Virtual Gamepad Bridge
//
//  1. Presents CKEpisodeLauncher (Keen 4 / 5 / 6) or resolves /var/mobile/Documents/Omnispeak.
//  2. Boots Omnispeak via SDL_main() with /GAMEPATH, /USERPATH, and /EPISODE.
//  3. Attaches CKVirtualGamepadOverlay to SDL's active UIWindow on iOS 6.
//

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include <unistd.h>
#include <string.h>
#include "SDL.h"
#import "CKVirtualGamepadOverlay.h"
#import "CKEpisodeLauncher.h"

extern int omnispeak_main(int argc, char *argv[]);

static CKVirtualGamepadOverlay *gOverlay = nil;
static volatile BOOL gGameStarted = NO;

static void CKAttachGamepadOverlayToKeyWindow(void) {
    if (!gGameStarted) return;

    UIWindow *win = [[UIApplication sharedApplication] keyWindow];
    if (!win || win.hidden) {
        NSArray *windows = [[UIApplication sharedApplication] windows];
        for (UIWindow *candidate in [windows reverseObjectEnumerator]) {
            if (!candidate.hidden) {
                win = candidate;
                break;
            }
        }
    }
    if (!win || win.hidden) return;

    UIView *hostView = win.rootViewController ? win.rootViewController.view : win;
    if (!hostView) return;

    if (!gOverlay) {
        gOverlay = [[CKVirtualGamepadOverlay alloc] initWithFrame:hostView.bounds];
    }
    if (gOverlay.superview != hostView) {
        gOverlay.frame = hostView.bounds;
        [hostView addSubview:gOverlay];
        [hostView bringSubviewToFront:gOverlay];
    }
}

@interface CKOverlayBoot : NSObject
@end

@implementation CKOverlayBoot

+ (void)load {
    @autoreleasepool {
        // Defer overlay injection until gameplay begins and SDL creates its UIWindow
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(300 * NSEC_PER_MSEC)),
                           dispatch_get_main_queue(), ^{
                CKAttachGamepadOverlayToKeyWindow();
            });
        }];

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationWillResignActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            [gOverlay releaseAllInputs];
        }];
    }
}

@end

// Invoked by SDL 2.0.3's SDL_uikitappdelegate after UIApplicationMain launches
int SDL_main(int argc, char *argv[]) {
    // Present native iOS 6 Episode 4 / 5 / 6 Launcher before booting Omnispeak
    CKEpisodeSelection *selection = [CKEpisodeLauncher presentAndWaitForSelectionWithDefaultDir:@"/var/mobile/Documents/Omnispeak"];
    NSString *dataDir = (selection && selection.dataDirectory.length > 0)
        ? selection.dataDirectory
        : @"/var/mobile/Documents/Omnispeak";
    char *cDir = strdup([dataDir UTF8String]);
    const char *epStr = (selection && selection.episodeArg.length > 0)
        ? strdup([selection.episodeArg UTF8String])
        : NULL;

    // /USERPATH (saves, OMNISPK.CFG) must be writable and must NOT be the staging folder or the app bundle.
    NSString *userDir = (selection && selection.userDirectory.length > 0) ? selection.userDirectory : dataDir;
    NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
    NSFileManager *ufm = [NSFileManager defaultManager];
    if ([userDir hasPrefix:bundlePath] || ![ufm isWritableFileAtPath:userDir]) {
        NSString *preferred = @"/var/mobile/Documents/Omnispeak";
        if ([ufm createDirectoryAtPath:preferred withIntermediateDirectories:YES attributes:nil error:nil] &&
            [ufm isWritableFileAtPath:preferred]) {
            userDir = preferred;
        } else {
            NSArray *sandboxDocs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
            if (sandboxDocs.count > 0) {
                userDir = [sandboxDocs[0] stringByAppendingPathComponent:@"Omnispeak"];
                [ufm createDirectoryAtPath:userDir withIntermediateDirectories:YES attributes:nil error:nil];
            }
        }
    }
    // Log stderr/stdout to a file next to the saves so launch failures can be diagnosed.
    {
        NSString *logPath = [userDir stringByAppendingPathComponent:@"omnispeak.log"];
        freopen([logPath UTF8String], "w", stderr);
        freopen([logPath UTF8String], "a", stdout);
        setvbuf(stderr, NULL, _IONBF, 0);
        setvbuf(stdout, NULL, _IONBF, 0);
        char cwdLog[1024] = {0};
        getcwd(cwdLog, sizeof(cwdLog) - 1);
        fprintf(stderr, "GAMEPATH=%s\nUSERPATH=%s\nCWD=%s\nEPISODE=%s\n", [dataDir UTF8String],
                [userDir UTF8String], cwdLog, selection.episodeArg ? [selection.episodeArg UTF8String] : "(none)");
        NSArray *names = [ufm contentsOfDirectoryAtPath:dataDir error:nil];
        fprintf(stderr, "GAMEPATH has %lu entries\n", (unsigned long)names.count);
        for (NSString *n in names) fprintf(stderr, "  %s\n", [n UTF8String]);
    }
    char *cUserDir = strdup([userDir UTF8String]);

    char *newArgv[16];
    int newArgc = 0;
    newArgv[newArgc++] = (argc > 0 && argv && argv[0]) ? argv[0] : (char *)"Omnispeak";
    newArgv[newArgc++] = (char *)"/GAMEPATH";
    newArgv[newArgc++] = (char *)cDir;
    newArgv[newArgc++] = (char *)"/USERPATH";
    newArgv[newArgc++] = (char *)cUserDir;
    newArgv[newArgc++] = (char *)"/FULLSCREEN";
    if (epStr) {
        newArgv[newArgc++] = (char *)"/EPISODE";
        newArgv[newArgc++] = (char *)epStr;
    }
    newArgv[newArgc] = NULL;

    gGameStarted = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(400 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        CKAttachGamepadOverlayToKeyWindow();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(900 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        CKAttachGamepadOverlayToKeyWindow();
    });

    int rc = omnispeak_main(newArgc, newArgv);
    if (rc != 0) {
        char cwdBuf[1024] = {0};
        getcwd(cwdBuf, sizeof(cwdBuf) - 1);
        NSString *errMsg = [NSString stringWithFormat:@"Omnispeak exited with code %d.\nGAMEPATH: %@\nUSERPATH: %@\nCWD: %s",
                            rc, dataDir, userDir, cwdBuf];
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Omnispeak Launch Error"
                                                        message:errMsg
                                                       delegate:nil
                                              cancelButtonTitle:@"OK"
                                              otherButtonTitles:nil];
        [alert show];
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:5.0]];
    }
    return rc;
}
