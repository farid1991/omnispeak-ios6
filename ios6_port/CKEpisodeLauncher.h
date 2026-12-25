//
//  CKEpisodeLauncher.h
//  Omnispeak iOS 6 Port — Native UIKit Episode Selector (Episodes 4, 5, 6)
//
//  Checks the fixed data folders (Documents/Omnispeak/keen4, keen5, keen6e15, keen6e14),
//  displays an iOS 6 landscape launcher, and returns the chosen episode + path.
//  Missing files are reported in an error window; nothing is scanned recursively.
//

#import <UIKit/UIKit.h>

@interface CKEpisodeSelection : NSObject
@property (nonatomic, assign) int episodeNumber;      // 4, 5, or 6
@property (nonatomic, copy) NSString *episodeArg;     // "4", "5", or "6"
@property (nonatomic, copy) NSString *dataDirectory;  // /GAMEPATH + cwd: folder with DOS files AND Omnispeak's own data files
@property (nonatomic, copy) NSString *userDirectory;  // /USERPATH: saves and config (same folder as the data)
@end

@interface CKEpisodeLauncher : NSObject

// Presents the iOS 6 UIKit launcher modally on a temporary UIWindow before SDL_main boots Omnispeak.
// Returns nil only if cancelled (unused on iOS).
+ (CKEpisodeSelection *)presentAndWaitForSelectionWithDefaultDir:(NSString *)defaultDir;

@end
