//
//  CKEpisodeLauncher.m
//  Omnispeak iOS 6 Port — Native UIKit Episode Selector (Episodes 4, 5, 6)
//
//  Compatible with iPhoneOS 6.0 / 6.1 SDK (32-bit armv7 / armv7s).
//
//  Data layout (installed by the .deb, game files added by the user):
//
//    /var/mobile/Documents/Omnispeak/keen4/      Omnispeak files + GAMEMAPS/EGAGRAPH/AUDIO.CK4
//    /var/mobile/Documents/Omnispeak/keen5/      ... .CK5
//    /var/mobile/Documents/Omnispeak/keen6e15/   ... .CK6 (Keen 6 v1.5)
//    /var/mobile/Documents/Omnispeak/keen6e14/   ... .CK6 (Keen 6 v1.4)
//
//  The launcher never searches the disk. It looks at those fixed folders only, lists each
//  one once, and shows an error window naming the missing files and the folder to put them in.
//

#import "CKEpisodeLauncher.h"
#import <QuartzCore/QuartzCore.h>
#include <unistd.h>

@implementation CKEpisodeSelection
@end

static NSString *const kCKDefaultDataBase = @"/var/mobile/Documents/Omnispeak";

// Files Omnispeak needs for every episode (the ".CKn" extension is appended).
// The first three come from the user's original DOS game, the rest are Omnispeak's own
// data files that the package installs next to them.
static NSArray *CKDosFileStems(void) {
    return @[@"GAMEMAPS", @"EGAGRAPH", @"AUDIO"];
}
static NSArray *CKOmniFileStems(void) {
    return @[@"EPISODE", @"ACTION", @"STRINGS", @"GFXINFOE", @"TILEINFO", @"AUDINFOE",
             @"AUDIODCT", @"AUDIOHHD", @"EGADICT", @"EGAHEAD", @"GFXCHUNK", @"MAPHEAD"];
}

static NSString *CKJoinLimited(NSArray *names, NSUInteger limit) {
    if (names.count <= limit) return [names componentsJoinedByString:@", "];
    NSArray *shown = [names subarrayWithRange:NSMakeRange(0, limit)];
    return [NSString stringWithFormat:@"%@ and %lu more",
            [shown componentsJoinedByString:@", "], (unsigned long)(names.count - limit)];
}

static long long CKFileSize(NSString *path) {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nil];
    return attrs ? (long long)[attrs fileSize] : -1;
}

// The last entry of EGAHEAD.CKn is the end offset of the matching EGAGRAPH.CKn, i.e. its size.
// Returns -1 when the header is missing or has an unexpected length.
static long long CKExpectedEgaGraphSize(NSString *dir, int ep) {
    NSString *path = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"EGAHEAD.CK%d", ep]];
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!fh) return -1;
    unsigned long long len = [fh seekToEndOfFile];
    if (len < 3 || (len % 3) != 0) {
        [fh closeFile];
        return -1;
    }
    [fh seekToFileOffset:len - 3];
    NSData *data = [fh readDataOfLength:3];
    [fh closeFile];
    if (data.length != 3) return -1;
    const unsigned char *b = (const unsigned char *)[data bytes];
    return (long long)(b[0] | (b[1] << 8) | (b[2] << 16));
}


#pragma mark - Generated banner art (original pixel art drawn in code, no game assets)

#define CK_BANNER_W 192.0f
#define CK_BANNER_H 76.0f

static uint32_t CKNextRand(uint32_t *seed) {
    *seed = (*seed) * 1664525u + 1013904223u;
    return (*seed) >> 8;
}

static CGFloat CKRandUnit(uint32_t *seed) {
    return (CGFloat)(CKNextRand(seed) & 0xFFFF) / 65535.0f;
}

static void CKFillRect(CGContextRef ctx, CGFloat x, CGFloat y, CGFloat w, CGFloat h,
                       CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGContextSetRGBFillColor(ctx, r, g, b, a);
    CGContextFillRect(ctx, CGRectMake(floorf((float)x), floorf((float)y), ceilf((float)w), ceilf((float)h)));
}

static void CKFillEllipse(CGContextRef ctx, CGFloat x, CGFloat y, CGFloat w, CGFloat h,
                          CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGContextSetRGBFillColor(ctx, r, g, b, a);
    CGContextFillEllipseInRect(ctx, CGRectMake(x, y, w, h));
}

static void CKStrokeEllipse(CGContextRef ctx, CGRect rect, CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    CGContextSetRGBStrokeColor(ctx, r, g, b, a);
    CGContextSetLineWidth(ctx, 1.0f);
    CGContextStrokeEllipseInRect(ctx, rect);
}

static void CKFillTriangle(CGContextRef ctx, CGFloat cx, CGFloat baseY, CGFloat w, CGFloat h,
                           CGFloat r, CGFloat g, CGFloat b) {
    CGContextSetRGBFillColor(ctx, r, g, b, 1.0f);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, cx - w * 0.5f, baseY);
    CGContextAddLineToPoint(ctx, cx + w * 0.5f, baseY);
    CGContextAddLineToPoint(ctx, cx, baseY - h);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
}

// Sky gradient drawn as 4 px bands for a retro, banded look.
static void CKBandedGradient(CGContextRef ctx, CGFloat W, CGFloat H,
                             CGFloat r1, CGFloat g1, CGFloat b1,
                             CGFloat r2, CGFloat g2, CGFloat b2) {
    CGFloat band = 4.0f;
    CGFloat steps = ceilf((float)(H / band));
    for (CGFloat i = 0; i < steps; i += 1.0f) {
        CGFloat t = (steps <= 1.0f) ? 0.0f : i / (steps - 1.0f);
        CKFillRect(ctx, 0, i * band, W, band + 1.0f,
                   r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t, 1.0f);
    }
}

static void CKStars(CGContextRef ctx, CGFloat W, CGFloat maxY, int count, uint32_t seed) {
    for (int i = 0; i < count; i++) {
        CGFloat x = CKRandUnit(&seed) * W;
        CGFloat y = CKRandUnit(&seed) * maxY;
        CGFloat a = 0.40f + 0.60f * CKRandUnit(&seed);
        CGFloat size = (CKNextRand(&seed) % 7u == 0u) ? 2.0f : 1.0f;
        CKFillRect(ctx, x, y, size, size, 1.0f, 1.0f, 1.0f, a);
    }
}

static void CKFillHills(CGContextRef ctx, CGFloat W, CGFloat H, CGFloat baseY,
                        CGFloat amp1, CGFloat f1, CGFloat amp2, CGFloat f2, CGFloat phase,
                        CGFloat r, CGFloat g, CGFloat b) {
    CGContextSetRGBFillColor(ctx, r, g, b, 1.0f);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 0, H);
    for (CGFloat x = 0; x <= W; x += 2.0f) {
        CGFloat y = baseY + sinf((float)(x * f1 + phase)) * amp1 + sinf((float)(x * f2 + phase * 1.7f)) * amp2;
        CGContextAddLineToPoint(ctx, x, floorf((float)y));
    }
    CGContextAddLineToPoint(ctx, W, H);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
}

// Keen 4: twilight Shadowlands forest under a big moon.
static void CKDrawKeen4(CGContextRef ctx, CGFloat W, CGFloat H) {
    CKBandedGradient(ctx, W, H, 0.04f, 0.06f, 0.22f, 0.62f, 0.38f, 0.52f);
    CKStars(ctx, W, H * 0.50f, 40, 4u);
    CKFillEllipse(ctx, W * 0.72f, H * 0.10f, H * 0.34f, H * 0.34f, 0.98f, 0.93f, 0.62f, 1.0f);
    CKFillEllipse(ctx, W * 0.72f + H * 0.07f, H * 0.10f + H * 0.09f, H * 0.08f, H * 0.08f, 0.85f, 0.78f, 0.48f, 1.0f);
    CKFillEllipse(ctx, W * 0.72f + H * 0.18f, H * 0.10f + H * 0.18f, H * 0.06f, H * 0.06f, 0.85f, 0.78f, 0.48f, 1.0f);
    CKFillHills(ctx, W, H, H * 0.60f, H * 0.07f, 0.045f, H * 0.03f, 0.11f, 0.5f, 0.10f, 0.16f, 0.30f);
    CKFillHills(ctx, W, H, H * 0.74f, H * 0.05f, 0.060f, H * 0.02f, 0.15f, 2.0f, 0.05f, 0.22f, 0.20f);
    uint32_t seed = 11u;
    CGFloat baseY = H * 0.90f;
    for (CGFloat x = 3.0f; x < W; x += 9.0f + CKRandUnit(&seed) * 7.0f) {
        CGFloat h = H * (0.20f + 0.16f * CKRandUnit(&seed));
        CKFillRect(ctx, x - 1.0f, baseY - h * 0.25f, 2.0f, h * 0.25f + 2.0f, 0.10f, 0.07f, 0.05f, 1.0f);
        CKFillTriangle(ctx, x, baseY - h * 0.20f, h * 0.75f, h * 0.65f, 0.04f, 0.20f, 0.15f);
        CKFillTriangle(ctx, x, baseY - h * 0.45f, h * 0.55f, h * 0.55f, 0.03f, 0.16f, 0.12f);
    }
    CKFillRect(ctx, 0, baseY, W, H - baseY, 0.02f, 0.12f, 0.09f, 1.0f);
}

// Keen 5: ringed planet and a space station with a red beacon.
static void CKDrawKeen5(CGContextRef ctx, CGFloat W, CGFloat H) {
    CKBandedGradient(ctx, W, H, 0.02f, 0.02f, 0.10f, 0.26f, 0.08f, 0.16f);
    CKStars(ctx, W, H * 0.85f, 90, 5u);
    CKFillEllipse(ctx, -W * 0.12f, H * 0.45f, H * 1.35f, H * 1.35f, 0.58f, 0.24f, 0.12f, 1.0f);
    CKFillEllipse(ctx, -W * 0.12f + H * 0.10f, H * 0.52f, H * 1.05f, H * 1.05f, 0.72f, 0.34f, 0.16f, 0.55f);
    CKStrokeEllipse(ctx, CGRectMake(-W * 0.22f, H * 0.72f, H * 1.9f, H * 0.38f), 0.95f, 0.70f, 0.45f, 0.55f);

    CGFloat ground = H * 0.90f;
    CGFloat tw[6] = { 0.04f, 0.07f, 0.05f, 0.09f, 0.05f, 0.06f };
    CGFloat th[6] = { 0.30f, 0.52f, 0.40f, 0.62f, 0.34f, 0.26f };
    CGFloat x = W * 0.58f;
    uint32_t seed = 55u;
    CGFloat tallX = x, tallTop = ground;
    for (int i = 0; i < 6; i++) {
        CGFloat w = tw[i] * W, h = th[i] * H;
        CKFillRect(ctx, x, ground - h, w, h, 0.20f, 0.22f, 0.32f, 1.0f);
        CKFillRect(ctx, x, ground - h, w, 2.0f, 0.38f, 0.42f, 0.55f, 1.0f);
        for (CGFloat wy = ground - h + 5.0f; wy < ground - 3.0f; wy += 5.0f) {
            for (CGFloat wx = x + 2.0f; wx < x + w - 2.0f; wx += 4.0f) {
                if (CKRandUnit(&seed) > 0.45f) CKFillRect(ctx, wx, wy, 2.0f, 2.0f, 1.0f, 0.88f, 0.40f, 1.0f);
            }
        }
        if (ground - h < tallTop) { tallTop = ground - h; tallX = x + w * 0.5f; }
        x += w + 2.0f;
    }
    CKFillRect(ctx, tallX, tallTop - H * 0.20f, 1.0f, H * 0.20f, 0.70f, 0.72f, 0.80f, 1.0f);
    CKFillEllipse(ctx, tallX - 4.0f, tallTop - H * 0.20f - 4.0f, 9.0f, 9.0f, 1.0f, 0.15f, 0.10f, 0.28f);
    CKFillEllipse(ctx, tallX - 2.0f, tallTop - H * 0.20f - 2.0f, 5.0f, 5.0f, 1.0f, 0.25f, 0.18f, 1.0f);
    CKFillRect(ctx, 0, ground, W, H - ground, 0.08f, 0.07f, 0.12f, 1.0f);
}

// Keen 6: alien sky, ringed planet, a flying saucer and mushroom hills. v1.4 green, v1.5 purple.
static void CKDrawKeen6(CGContextRef ctx, CGFloat W, CGFloat H, BOOL v15) {
    CGFloat sky1[3], sky2[3], pl[3], h1[3], h2[3], cap[3];
    if (!v15) {
        sky1[0] = 0.04f; sky1[1] = 0.20f; sky1[2] = 0.22f;
        sky2[0] = 0.30f; sky2[1] = 0.78f; sky2[2] = 0.50f;
        pl[0] = 0.62f;   pl[1] = 0.35f;   pl[2] = 0.85f;
        h1[0] = 0.08f;   h1[1] = 0.36f;   h1[2] = 0.28f;
        h2[0] = 0.04f;   h2[1] = 0.24f;   h2[2] = 0.18f;
        cap[0] = 0.90f;  cap[1] = 0.35f;  cap[2] = 0.55f;
    } else {
        sky1[0] = 0.14f; sky1[1] = 0.06f; sky1[2] = 0.30f;
        sky2[0] = 0.80f; sky2[1] = 0.40f; sky2[2] = 0.62f;
        pl[0] = 0.30f;   pl[1] = 0.78f;   pl[2] = 0.90f;
        h1[0] = 0.24f;   h1[1] = 0.12f;   h1[2] = 0.38f;
        h2[0] = 0.15f;   h2[1] = 0.07f;   h2[2] = 0.26f;
        cap[0] = 0.98f;  cap[1] = 0.78f;  cap[2] = 0.28f;
    }
    CKBandedGradient(ctx, W, H, sky1[0], sky1[1], sky1[2], sky2[0], sky2[1], sky2[2]);
    CKStars(ctx, W, H * 0.45f, 26, v15 ? 16u : 14u);

    CKFillEllipse(ctx, W * 0.66f, H * 0.08f, H * 0.42f, H * 0.42f, pl[0], pl[1], pl[2], 1.0f);
    CKFillEllipse(ctx, W * 0.66f + H * 0.04f, H * 0.08f + H * 0.04f, H * 0.22f, H * 0.22f, 1.0f, 1.0f, 1.0f, 0.18f);
    CKStrokeEllipse(ctx, CGRectMake(W * 0.62f, H * 0.22f, H * 0.62f + W * 0.02f, H * 0.14f), 1.0f, 1.0f, 1.0f, 0.55f);

    // saucer with a tractor beam
    CGContextSetRGBFillColor(ctx, 1.0f, 0.95f, 0.50f, 0.18f);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, W * 0.26f, H * 0.34f);
    CGContextAddLineToPoint(ctx, W * 0.30f, H * 0.34f);
    CGContextAddLineToPoint(ctx, W * 0.36f, H * 0.90f);
    CGContextAddLineToPoint(ctx, W * 0.20f, H * 0.90f);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CKFillEllipse(ctx, W * 0.235f, H * 0.17f, W * 0.09f, H * 0.14f, 0.70f, 0.92f, 1.0f, 0.95f);
    CKFillEllipse(ctx, W * 0.19f, H * 0.25f, W * 0.18f, H * 0.12f, 0.62f, 0.66f, 0.74f, 1.0f);
    CKFillRect(ctx, W * 0.215f, H * 0.30f, 2.0f, 2.0f, 1.0f, 0.90f, 0.30f, 1.0f);
    CKFillRect(ctx, W * 0.255f, H * 0.31f, 2.0f, 2.0f, 1.0f, 0.90f, 0.30f, 1.0f);
    CKFillRect(ctx, W * 0.295f, H * 0.30f, 2.0f, 2.0f, 1.0f, 0.90f, 0.30f, 1.0f);

    CKFillHills(ctx, W, H, H * 0.70f, H * 0.06f, 0.050f, H * 0.03f, 0.13f, 1.0f, h1[0], h1[1], h1[2]);
    CKFillHills(ctx, W, H, H * 0.82f, H * 0.04f, 0.070f, H * 0.02f, 0.17f, 3.0f, h2[0], h2[1], h2[2]);
    uint32_t seed = v15 ? 77u : 66u;
    CGFloat ground = H * 0.92f;
    for (CGFloat x = 6.0f; x < W; x += 14.0f + CKRandUnit(&seed) * 12.0f) {
        CGFloat stem = H * (0.10f + 0.10f * CKRandUnit(&seed));
        CGFloat capW = 8.0f + 6.0f * CKRandUnit(&seed);
        CKFillRect(ctx, x, ground - stem, 2.0f, stem + 2.0f, 0.88f, 0.84f, 0.70f, 1.0f);
        CKFillEllipse(ctx, x - capW * 0.5f + 1.0f, ground - stem - capW * 0.45f, capW, capW * 0.65f, cap[0], cap[1], cap[2], 1.0f);
    }
    CKFillRect(ctx, 0, ground, W, H - ground, h2[0] * 0.6f, h2[1] * 0.6f, h2[2] * 0.6f, 1.0f);
}

static UIImage *CKDefaultBannerArt(NSString *folder) {
    static NSMutableDictionary *cache = nil;
    if (!cache) cache = [NSMutableDictionary dictionary];
    UIImage *cached = cache[folder];
    if (cached) return cached;

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(CK_BANNER_W, CK_BANNER_H), YES, 1.0f);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetShouldAntialias(ctx, false);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationNone);
    if ([folder isEqualToString:@"keen4"]) {
        CKDrawKeen4(ctx, CK_BANNER_W, CK_BANNER_H);
    } else if ([folder isEqualToString:@"keen5"]) {
        CKDrawKeen5(ctx, CK_BANNER_W, CK_BANNER_H);
    } else {
        CKDrawKeen6(ctx, CK_BANNER_W, CK_BANNER_H, [folder isEqualToString:@"keen6e15"]);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) cache[folder] = img;
    return img;
}

// Overlay that fades from transparent (top) to dark (bottom) so card text stays readable.
@interface CKGradientView : UIView
@end

@implementation CKGradientView
+ (Class)layerClass {
    return [CAGradientLayer class];
}
@end

@interface CKEpisodeSlot : NSObject
@property (nonatomic, assign) int episodeNumber;    // 4, 5 or 6: selects the .CKn file names and /EPISODE
@property (nonatomic, copy) NSString *folder;       // keen4, keen5, keen6e14 or keen6e15
@property (nonatomic, copy) NSString *badge;        // card label, e.g. "KEEN 6 v1.4"
@property (nonatomic, copy) NSString *shortName;    // used in messages, e.g. "Keen 6 v1.4"
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *resolvedDir;   // folder holding every required file (launchable)
@property (nonatomic, copy) NSString *bestDir;       // closest existing folder (used in messages)
@property (nonatomic, copy) NSString *expectedDir;   // where the files are supposed to be
@property (nonatomic, strong) NSArray *missingDos;   // game files the user has to copy
@property (nonatomic, strong) NSArray *missingOmni;  // Omnispeak files the package should have installed
@property (nonatomic, assign) BOOL available;
@property (nonatomic, strong) UIImage *bannerImage;   // generated art, or the user's own banner/screenshot
@property (nonatomic, assign) BOOL customBanner;
@property (nonatomic, copy) NSString *versionWarning; // Keen 6 files do not match the data version of their folder
@property (nonatomic, strong) UIColor *accentColor;
@end

@implementation CKEpisodeSlot
@end

@interface CKEpisodeLauncherVC : UIViewController <UIAlertViewDelegate>
@property (nonatomic, copy) NSString *defaultDir;
@property (nonatomic, strong) CKEpisodeSelection *selection;
@end

@implementation CKEpisodeLauncherVC {
    NSArray *_slots;
    NSMutableArray *_cardButtons;
    UILabel *_statusLabel;
    CKEpisodeSlot *_pendingSlot;   // slot waiting for "Launch Anyway"
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)interfaceOrientation {
    return UIInterfaceOrientationIsLandscape(interfaceOrientation);
}

- (BOOL)shouldAutorotate {
    return YES;
}

- (NSUInteger)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskLandscape;
}

#pragma mark - Data checks (no scanning: a handful of fixed folders, one listing each)

// Base folders that may hold keen4/ keen5/ keen6e15/ keen6e14/ (highest priority first).
- (NSArray *)dataBases {
    NSMutableArray *raw = [NSMutableArray array];
    if (self.defaultDir.length > 0) [raw addObject:self.defaultDir];
    [raw addObject:kCKDefaultDataBase];
    NSArray *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    if (docs.count > 0) [raw addObject:[docs[0] stringByAppendingPathComponent:@"Omnispeak"]];

    NSMutableArray *unique = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSString *p in raw) {
        NSString *std = [p stringByStandardizingPath];
        if (std.length > 0 && ![seen containsObject:std]) {
            [seen addObject:std];
            [unique addObject:std];
        }
    }
    return unique;
}

// The one folder a card reads, under each base folder (highest priority first).
- (NSArray *)candidateDirsForSlot:(CKEpisodeSlot *)slot bases:(NSArray *)bases {
    NSMutableArray *dirs = [NSMutableArray array];
    for (NSString *base in bases) {
        [dirs addObject:[base stringByAppendingPathComponent:slot.folder]];
    }
    return dirs;
}

// Lists `dir` once and returns the names (".CKn" appended) of the required stems that are
// absent. Returns nil when the folder does not exist.
- (NSArray *)missingFilesInDir:(NSString *)dir
                         stems:(NSArray *)stems
                       listing:(NSSet *)listing
                       episode:(int)ep {
    NSMutableArray *missing = [NSMutableArray array];
    for (NSString *stem in stems) {
        NSString *name = [NSString stringWithFormat:@"%@.CK%d", stem, ep];
        if (![listing containsObject:name]) [missing addObject:name];
    }
    return missing;
}

- (NSSet *)uppercaseListingOfDir:(NSString *)dir {
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDir = NO;
    if (![fm fileExistsAtPath:dir isDirectory:&isDir] || !isDir) return nil;
    NSArray *items = [fm contentsOfDirectoryAtPath:dir error:nil];
    if (!items) return nil;
    NSMutableSet *set = [NSMutableSet setWithCapacity:items.count];
    for (NSString *item in items) [set addObject:[item uppercaseString]];
    return set;
}

- (void)evaluateSlot:(CKEpisodeSlot *)slot bases:(NSArray *)bases {
    int ep = slot.episodeNumber;
    NSArray *cands = [self candidateDirsForSlot:slot bases:bases];

    NSMutableArray *allDos = [NSMutableArray array];
    for (NSString *stem in CKDosFileStems()) {
        [allDos addObject:[NSString stringWithFormat:@"%@.CK%d", stem, ep]];
    }
    NSMutableArray *allOmni = [NSMutableArray array];
    for (NSString *stem in CKOmniFileStems()) {
        [allOmni addObject:[NSString stringWithFormat:@"%@.CK%d", stem, ep]];
    }

    slot.expectedDir = [bases[0] stringByAppendingPathComponent:slot.folder];
    slot.resolvedDir = nil;
    slot.bestDir = nil;
    slot.available = NO;
    slot.missingDos = allDos;
    slot.missingOmni = allOmni;

    slot.versionWarning = nil;

    NSUInteger bestTotal = NSUIntegerMax;
    for (NSString *dir in cands) {
        NSSet *listing = [self uppercaseListingOfDir:dir];
        if (!listing) continue;   // folder does not exist
        NSArray *mDos = [self missingFilesInDir:dir stems:CKDosFileStems() listing:listing episode:ep];
        NSArray *mOmni = [self missingFilesInDir:dir stems:CKOmniFileStems() listing:listing episode:ep];
        NSUInteger total = mDos.count + mOmni.count;
        if (total == 0) {
            slot.resolvedDir = dir;
            slot.bestDir = dir;
            slot.missingDos = @[];
            slot.missingOmni = @[];
            slot.available = YES;
            if (ep == 6) [self checkKeen6VersionForSlot:slot bases:bases];
            return;
        }
        if (total < bestTotal) {          // closest folder, used in the error message
            bestTotal = total;
            slot.bestDir = dir;
            slot.missingDos = mDos;
            slot.missingOmni = mOmni;
        }
    }
}

// Omnispeak ships separate data for Keen 6 v1.4 (keen6e14) and v1.5 (keen6e15). Using the wrong
// one, or an unsupported release, makes the game read garbage chunk sizes and stop with
// "MM_GetPtr: Out of Memory!". The two versions' EGAGRAPH.CK6 files have different sizes, so
// the mismatch can be detected before launching.
- (void)checkKeen6VersionForSlot:(CKEpisodeSlot *)slot bases:(NSArray *)bases {
    long long actual = CKFileSize([slot.resolvedDir stringByAppendingPathComponent:@"EGAGRAPH.CK6"]);
    long long here = CKExpectedEgaGraphSize(slot.resolvedDir, 6);
    if (actual < 0 || here < 0 || actual == here) return;   // matches, or cannot tell

    long long size14 = -1, size15 = -1;
    for (NSString *base in bases) {
        if (size14 < 0) size14 = CKExpectedEgaGraphSize([base stringByAppendingPathComponent:@"keen6e14"], 6);
        if (size15 < 0) size15 = CKExpectedEgaGraphSize([base stringByAppendingPathComponent:@"keen6e15"], 6);
    }

    NSString *rightFolder = nil;
    NSString *rightVersion = nil;
    if (actual == size15) { rightFolder = @"keen6e15"; rightVersion = @"1.5"; }
    else if (actual == size14) { rightFolder = @"keen6e14"; rightVersion = @"1.4"; }

    if (rightFolder) {
        slot.versionWarning = [NSString stringWithFormat:
            @"Your Keen 6 files (EGAGRAPH.CK6 is %lld bytes) are version %@, but they are in %@.\n\n"
            @"Move GAMEMAPS.CK6, EGAGRAPH.CK6 and AUDIO.CK6 into %@.\n\n"
            @"Launching anyway will most likely stop with \"Out of Memory\".",
            actual, rightVersion, [slot.resolvedDir lastPathComponent], rightFolder];
    } else {
        slot.versionWarning = [NSString stringWithFormat:
            @"EGAGRAPH.CK6 is %lld bytes. Omnispeak needs the EGA release of Keen 6 v1.4 (%lld bytes) or v1.5 (%lld bytes).\n\n"
            @"CGA, v1.0, FormGen / GT Interactive and id Anthology releases are not supported and stop with \"Out of Memory\".",
            actual, size14, size15];
    }
}

#pragma mark - Messages

- (NSString *)errorMessageForSlot:(CKEpisodeSlot *)slot {
    int ep = slot.episodeNumber;
    NSMutableString *msg = [NSMutableString string];

    if (slot.bestDir.length == 0) {
        [msg appendFormat:@"Folder not found:\n%@\n\n", slot.expectedDir];
        [msg appendFormat:@"Install the Omnispeak package again to create it, then copy your original Keen %d files (%@) into it.",
         ep, CKJoinLimited(slot.missingDos, 3)];
        return msg;
    }

    [msg appendFormat:@"Folder:\n%@\n", slot.bestDir];
    if (slot.missingDos.count > 0) {
        [msg appendFormat:@"\nMissing game files, copy them from your original Commander Keen %d:\n%@\n",
         ep, CKJoinLimited(slot.missingDos, 6)];
    }
    if (slot.missingOmni.count > 0) {
        [msg appendFormat:@"\nMissing Omnispeak files, reinstall the Omnispeak package:\n%@\n",
         CKJoinLimited(slot.missingOmni, 6)];
    }
    return msg;
}

- (void)showErrorForSlot:(CKEpisodeSlot *)slot {
    NSString *title = (slot.bestDir.length == 0)
        ? [NSString stringWithFormat:@"%@: data not found", slot.shortName]
        : [NSString stringWithFormat:@"%@: files missing", slot.shortName];
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:title
                                                    message:[self errorMessageForSlot:slot]
                                                   delegate:nil
                                          cancelButtonTitle:@"OK"
                                          otherButtonTitles:nil];
    [alert show];
}

- (void)showNoDataAlert {
    NSMutableString *msg = [NSMutableString stringWithString:
        @"No playable Commander Keen episode was found.\n\n"
        @"Copy GAMEMAPS, EGAGRAPH and AUDIO (.CK4, .CK5 or .CK6) from your original game into:\n"];
    [msg appendFormat:@"%@/\n  keen4, keen5,\n  keen6e14 (Keen 6 v1.4) or\n  keen6e15 (Keen 6 v1.5)\n\n", kCKDefaultDataBase];
    for (CKEpisodeSlot *slot in _slots) {
        NSMutableArray *all = [NSMutableArray arrayWithArray:slot.missingDos];
        [all addObjectsFromArray:slot.missingOmni];
        [msg appendFormat:@"%@: %@\n", slot.shortName,
         slot.bestDir.length == 0 ? @"folder not found" : CKJoinLimited(all, 2)];
    }
    [msg appendString:@"\nThen tap an episode to check again."];

    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Keen data not found"
                                                    message:msg
                                                   delegate:nil
                                          cancelButtonTitle:@"OK"
                                          otherButtonTitles:nil];
    [alert show];
}

- (NSString *)buildDiagnosticReport {
    NSMutableString *rep = [NSMutableString string];
    [rep appendString:@"Data folders checked:\n"];
    for (NSString *base in [self dataBases]) {
        BOOL isDir = NO;
        BOOL ok = [[NSFileManager defaultManager] fileExistsAtPath:base isDirectory:&isDir] && isDir;
        [rep appendFormat:@"- %@%@\n", base, ok ? @"" : @" [missing]"];
    }
    [rep appendString:@"\nOptional banners: Omnispeak/banners/<folder>.png (or .jpg),\ne.g. keen4.png, keen6e14.png\n\nResult:\n"];
    for (CKEpisodeSlot *slot in _slots) {
        if (slot.available) {
            [rep appendFormat:@"- %@: OK (%@)%@\n", slot.shortName, slot.resolvedDir,
             slot.versionWarning.length > 0 ? @" [version mismatch]" : @""];
        } else if (slot.bestDir.length == 0) {
            [rep appendFormat:@"- %@: folder not found (%@)\n", slot.shortName, slot.expectedDir];
        } else {
            NSMutableArray *all = [NSMutableArray arrayWithArray:slot.missingDos];
            [all addObjectsFromArray:slot.missingOmni];
            [rep appendFormat:@"- %@: %@ missing %@\n", slot.shortName, slot.bestDir, CKJoinLimited(all, 4)];
        }
    }
    return rep;
}

#pragma mark - Scan

// Optional user banners/screenshots: Omnispeak/banners/<folder>.png|jpg or Omnispeak/<folder>/banner.png|jpg.
// Otherwise the generated pixel art is used.
- (void)loadBannerForSlot:(CKEpisodeSlot *)slot bases:(NSArray *)bases {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *exts = @[@"png", @"jpg", @"jpeg"];
    for (NSString *base in bases) {
        for (NSString *ext in exts) {
            NSArray *paths = @[
                [[[base stringByAppendingPathComponent:@"banners"] stringByAppendingPathComponent:slot.folder]
                    stringByAppendingPathExtension:ext],
                [[[base stringByAppendingPathComponent:slot.folder] stringByAppendingPathComponent:@"banner"]
                    stringByAppendingPathExtension:ext]
            ];
            for (NSString *path in paths) {
                if (![fm fileExistsAtPath:path]) continue;
                UIImage *img = [UIImage imageWithContentsOfFile:path];
                if (img) {
                    slot.bannerImage = img;
                    slot.customBanner = YES;
                    return;
                }
            }
        }
    }
    slot.customBanner = NO;
    slot.bannerImage = CKDefaultBannerArt(slot.folder);
}

- (CKEpisodeSlot *)makeSlotEpisode:(int)ep
                            folder:(NSString *)folder
                             badge:(NSString *)badge
                         shortName:(NSString *)shortName
                             title:(NSString *)title
                             color:(UIColor *)color {
    CKEpisodeSlot *slot = [[CKEpisodeSlot alloc] init];
    slot.episodeNumber = ep;
    slot.folder = folder;
    slot.badge = badge;
    slot.shortName = shortName;
    slot.title = title;
    slot.accentColor = color;
    return slot;
}

- (void)scanEpisodesShowingErrors:(BOOL)showErrors {
    NSArray *bases = [self dataBases];

    _slots = @[
        [self makeSlotEpisode:4 folder:@"keen4" badge:@"KEEN 4" shortName:@"Keen 4"
                        title:@"Secret of the Oracle"
                        color:[UIColor colorWithRed:0.20f green:0.55f blue:0.98f alpha:1.0f]],
        [self makeSlotEpisode:5 folder:@"keen5" badge:@"KEEN 5" shortName:@"Keen 5"
                        title:@"The Armageddon Machine"
                        color:[UIColor colorWithRed:0.92f green:0.58f blue:0.14f alpha:1.0f]],
        [self makeSlotEpisode:6 folder:@"keen6e14" badge:@"KEEN 6 v1.4" shortName:@"Keen 6 v1.4"
                        title:@"Aliens Ate My Babysitter!"
                        color:[UIColor colorWithRed:0.20f green:0.76f blue:0.46f alpha:1.0f]],
        [self makeSlotEpisode:6 folder:@"keen6e15" badge:@"KEEN 6 v1.5" shortName:@"Keen 6 v1.5"
                        title:@"Aliens Ate My Babysitter!"
                        color:[UIColor colorWithRed:0.66f green:0.46f blue:0.96f alpha:1.0f]]
    ];
    for (CKEpisodeSlot *slot in _slots) {
        [self evaluateSlot:slot bases:bases];
        [self loadBannerForSlot:slot bases:bases];
    }
    [self refreshCards];

    if (showErrors) {
        BOOL anyReady = NO;
        for (CKEpisodeSlot *slot in _slots) {
            if (slot.available) anyReady = YES;
        }
        if (!anyReady) [self showNoDataAlert];
    }
}

- (void)startupScan {
    [self scanEpisodesShowingErrors:YES];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithRed:0.06f green:0.08f blue:0.12f alpha:1.0f];

    _cardButtons = [NSMutableArray array];

    // Header Bar
    UILabel *titleLbl = [[UILabel alloc] initWithFrame:CGRectZero];
    titleLbl.tag = 101;
    titleLbl.backgroundColor = [UIColor clearColor];
    titleLbl.textColor = [UIColor whiteColor];
    titleLbl.font = [UIFont boldSystemFontOfSize:19.0f];
    titleLbl.text = @"Omnispeak — Select Commander Keen Episode";
    [self.view addSubview:titleLbl];

    UILabel *subLbl = [[UILabel alloc] initWithFrame:CGRectZero];
    subLbl.tag = 102;
    subLbl.backgroundColor = [UIColor clearColor];
    subLbl.textColor = [UIColor colorWithWhite:0.68f alpha:1.0f];
    subLbl.font = [UIFont systemFontOfSize:11.5f];
    subLbl.text = @"Copy DOS GAMEMAPS/EGAGRAPH/AUDIO.CKx into /var/mobile/Documents/Omnispeak/keen4, keen5, keen6e14 or keen6e15";
    [self.view addSubview:subLbl];

    // Episode cards (2 x 2 grid): banner, dark fade, episode badge, title, status and action chip.
    for (int i = 0; i < 4; i++) {
        UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
        card.tag = 200 + i;
        card.clipsToBounds = YES;
        card.backgroundColor = [UIColor colorWithRed:0.08f green:0.10f blue:0.15f alpha:1.0f];
        card.layer.cornerRadius = 12.0f;
        card.layer.borderWidth = 2.0f;
        [card addTarget:self action:@selector(handleCardTapped:) forControlEvents:UIControlEventTouchUpInside];
        [card addTarget:self action:@selector(cardPressed:)
       forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
        [card addTarget:self action:@selector(cardReleased:)
       forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside |
                        UIControlEventTouchCancel | UIControlEventTouchDragExit];

        UIImageView *banner = [[UIImageView alloc] initWithFrame:CGRectZero];
        banner.tag = 305;
        banner.userInteractionEnabled = NO;
        banner.contentMode = UIViewContentModeScaleAspectFill;
        banner.clipsToBounds = YES;
        [card addSubview:banner];

        CKGradientView *fade = [[CKGradientView alloc] initWithFrame:CGRectZero];
        fade.tag = 306;
        fade.userInteractionEnabled = NO;
        CAGradientLayer *grad = (CAGradientLayer *)fade.layer;
        grad.colors = @[(id)[UIColor colorWithWhite:0.0f alpha:0.10f].CGColor,
                        (id)[UIColor colorWithWhite:0.0f alpha:0.30f].CGColor,
                        (id)[UIColor colorWithWhite:0.0f alpha:0.90f].CGColor];
        grad.locations = @[@0.0f, @0.45f, @1.0f];
        [card addSubview:fade];

        UILabel *epBadge = [[UILabel alloc] initWithFrame:CGRectZero];
        epBadge.tag = 301;
        epBadge.userInteractionEnabled = NO;
        epBadge.textAlignment = NSTextAlignmentCenter;
        epBadge.textColor = [UIColor whiteColor];
        epBadge.font = [UIFont boldSystemFontOfSize:10.0f];
        epBadge.layer.cornerRadius = 8.0f;
        epBadge.clipsToBounds = YES;
        [card addSubview:epBadge];

        UILabel *epTitle = [[UILabel alloc] initWithFrame:CGRectZero];
        epTitle.tag = 302;
        epTitle.userInteractionEnabled = NO;
        epTitle.backgroundColor = [UIColor clearColor];
        epTitle.textColor = [UIColor whiteColor];
        epTitle.font = [UIFont boldSystemFontOfSize:14.0f];
        epTitle.shadowColor = [UIColor colorWithWhite:0.0f alpha:0.8f];
        epTitle.shadowOffset = CGSizeMake(0.0f, 1.0f);
        epTitle.adjustsFontSizeToFitWidth = YES;
        epTitle.minimumScaleFactor = 0.7f;
        [card addSubview:epTitle];

        UILabel *epPath = [[UILabel alloc] initWithFrame:CGRectZero];
        epPath.tag = 303;
        epPath.userInteractionEnabled = NO;
        epPath.backgroundColor = [UIColor clearColor];
        epPath.textColor = [UIColor colorWithWhite:0.80f alpha:1.0f];
        epPath.font = [UIFont fontWithName:@"Courier" size:9.5f];
        epPath.adjustsFontSizeToFitWidth = YES;
        epPath.minimumScaleFactor = 0.7f;
        [card addSubview:epPath];

        UILabel *epAction = [[UILabel alloc] initWithFrame:CGRectZero];
        epAction.tag = 304;
        epAction.userInteractionEnabled = NO;
        epAction.backgroundColor = [UIColor colorWithWhite:0.0f alpha:0.60f];
        epAction.textAlignment = NSTextAlignmentCenter;
        epAction.font = [UIFont boldSystemFontOfSize:10.0f];
        epAction.layer.cornerRadius = 9.0f;
        epAction.clipsToBounds = YES;
        [card addSubview:epAction];

        [self.view addSubview:card];
        [_cardButtons addObject:card];
    }

    // Footer controls: Data Info + Status
    UIButton *diagBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    diagBtn.tag = 402;
    diagBtn.backgroundColor = [UIColor colorWithWhite:0.16f alpha:1.0f];
    diagBtn.layer.cornerRadius = 6.0f;
    diagBtn.layer.borderWidth = 1.0f;
    diagBtn.layer.borderColor = [UIColor colorWithWhite:0.35f alpha:1.0f].CGColor;
    diagBtn.titleLabel.font = [UIFont boldSystemFontOfSize:11.5f];
    [diagBtn setTitle:@"Data Info" forState:UIControlStateNormal];
    [diagBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [diagBtn addTarget:self action:@selector(handleDiagTapped:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:diagBtn];

    _statusLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    _statusLabel.backgroundColor = [UIColor clearColor];
    _statusLabel.textColor = [UIColor colorWithWhite:0.68f alpha:1.0f];
    _statusLabel.font = [UIFont systemFontOfSize:11.0f];
    _statusLabel.text = @"Checking /var/mobile/Documents/Omnispeak...";
    [self.view addSubview:_statusLabel];

    [self performSelector:@selector(startupScan) withObject:nil afterDelay:0.05];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize sz = self.view.bounds.size;
    CGFloat pad = 16.0f;
    CGFloat contentW = sz.width - pad * 2.0f;

    UILabel *titleLbl = (UILabel *)[self.view viewWithTag:101];
    UILabel *subLbl = (UILabel *)[self.view viewWithTag:102];
    titleLbl.frame = CGRectMake(pad, 8.0f, contentW, 22.0f);
    subLbl.frame = CGRectMake(pad, 30.0f, contentW, 14.0f);

    CGFloat topY = 50.0f;
    CGFloat footerH = 40.0f;
    CGFloat gap = 10.0f;
    CGFloat availH = sz.height - topY - footerH - 6.0f;
    CGFloat cardW = floorf((float)((contentW - gap) * 0.5f));
    CGFloat cardH = floorf((float)MAX(70.0f, (availH - gap) * 0.5f));

    for (NSUInteger i = 0; i < _cardButtons.count; i++) {
        UIButton *card = _cardButtons[i];
        NSUInteger col = i % 2, row = i / 2;
        card.frame = CGRectMake(pad + col * (cardW + gap), topY + row * (cardH + gap), cardW, cardH);

        UIImageView *banner = (UIImageView *)[card viewWithTag:305];
        UIView *fade = [card viewWithTag:306];
        UILabel *epBadge = (UILabel *)[card viewWithTag:301];
        UILabel *epTitle = (UILabel *)[card viewWithTag:302];
        UILabel *epPath  = (UILabel *)[card viewWithTag:303];
        UILabel *epAct   = (UILabel *)[card viewWithTag:304];

        banner.frame = card.bounds;
        fade.frame = card.bounds;

        CGFloat badgeW = ceilf((float)[epBadge.text sizeWithFont:epBadge.font].width) + 16.0f;
        epBadge.frame = CGRectMake(8.0f, 8.0f, MIN(badgeW, cardW * 0.55f), 17.0f);
        epAct.frame   = CGRectMake(cardW - 8.0f - 70.0f, 8.0f, 70.0f, 17.0f);
        epTitle.frame = CGRectMake(10.0f, cardH - 40.0f, cardW - 20.0f, 19.0f);
        epPath.frame  = CGRectMake(10.0f, cardH - 21.0f, cardW - 20.0f, 13.0f);
    }

    UIButton *diagBtn = (UIButton *)[self.view viewWithTag:402];
    CGFloat yBtn = sz.height - 36.0f;
    diagBtn.frame = CGRectMake(pad, yBtn, 84.0f, 26.0f);
    _statusLabel.frame = CGRectMake(pad + 94.0f, yBtn, MAX(60.0f, contentW - 94.0f), 26.0f);
}

- (void)cardPressed:(UIButton *)sender {
    sender.alpha = 0.80f;
}

- (void)cardReleased:(UIButton *)sender {
    sender.alpha = 1.0f;
}

- (void)refreshCards {
    UIColor *warnColor = [UIColor colorWithRed:0.98f green:0.66f blue:0.26f alpha:1.0f];
    int readyCount = 0;
    for (NSUInteger i = 0; i < _slots.count && i < _cardButtons.count; i++) {
        CKEpisodeSlot *slot = _slots[i];
        UIButton *card = _cardButtons[i];

        UIImageView *banner = (UIImageView *)[card viewWithTag:305];
        UILabel *epBadge = (UILabel *)[card viewWithTag:301];
        UILabel *epTitle = (UILabel *)[card viewWithTag:302];
        UILabel *epPath  = (UILabel *)[card viewWithTag:303];
        UILabel *epAct   = (UILabel *)[card viewWithTag:304];

        banner.image = slot.bannerImage;
        // Generated art is low-resolution pixel art: keep its pixels sharp. Real screenshots stay smooth.
        banner.layer.magnificationFilter = slot.customBanner ? kCAFilterLinear : kCAFilterNearest;

        epBadge.text = slot.badge;
        epTitle.text = slot.title;

        // Cards stay tappable: an episode with missing files opens the error window.
        card.enabled = YES;

        if (slot.available) {
            readyCount++;
            card.layer.borderColor = slot.accentColor.CGColor;
            banner.alpha = 1.0f;
            epBadge.backgroundColor = slot.accentColor;
            epTitle.textColor = [UIColor whiteColor];
            if (slot.versionWarning.length > 0) {
                epPath.text = @"Version mismatch - tap for details";
                epPath.textColor = warnColor;
                epAct.text = @"CHECK >";
                epAct.textColor = warnColor;
            } else {
                epPath.text = [NSString stringWithFormat:@"Omnispeak/%@", slot.folder];
                epPath.textColor = [UIColor colorWithWhite:0.80f alpha:1.0f];
                epAct.text = @"LAUNCH >";
                epAct.textColor = [UIColor whiteColor];
            }
        } else {
            card.layer.borderColor = [UIColor colorWithWhite:0.25f alpha:1.0f].CGColor;
            banner.alpha = 0.35f;
            epBadge.backgroundColor = [UIColor colorWithWhite:0.35f alpha:1.0f];
            epTitle.textColor = [UIColor colorWithWhite:0.75f alpha:1.0f];
            if (slot.bestDir.length == 0) {
                epPath.text = [NSString stringWithFormat:@"Folder not found: Omnispeak/%@", slot.folder];
            } else {
                NSMutableArray *all = [NSMutableArray arrayWithArray:slot.missingDos];
                [all addObjectsFromArray:slot.missingOmni];
                epPath.text = [NSString stringWithFormat:@"Missing: %@", CKJoinLimited(all, 2)];
            }
            epPath.textColor = warnColor;
            epAct.text = @"MISSING >";
            epAct.textColor = warnColor;
        }
    }

    if (readyCount == 0) {
        _statusLabel.text = @"No Keen data found. Tap an episode for details.";
        _statusLabel.textColor = warnColor;
    } else {
        _statusLabel.text = [NSString stringWithFormat:@"%d episode(s) ready. Tap an episode to launch.", readyCount];
        _statusLabel.textColor = [UIColor colorWithWhite:0.72f alpha:1.0f];
    }
    [self.view setNeedsLayout];   // badge widths depend on the text
}

- (void)handleDiagTapped:(UIButton *)sender {
    UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Omnispeak Data Info"
                                                    message:[self buildDiagnosticReport]
                                                   delegate:nil
                                          cancelButtonTitle:@"OK"
                                          otherButtonTitles:nil];
    [alert show];
}

- (void)handleCardTapped:(UIButton *)sender {
    NSInteger idx = sender.tag - 200;
    if (idx < 0 || idx >= (NSInteger)_slots.count) return;
    CKEpisodeSlot *slot = _slots[(NSUInteger)idx];

    // Re-check right before launching so files copied since the last scan are picked up
    // (and files deleted since then are reported instead of crashing the game).
    [self evaluateSlot:slot bases:[self dataBases]];
    [self refreshCards];

    if (!slot.available) {
        [self showErrorForSlot:slot];
        return;
    }
    if (slot.versionWarning.length > 0) {
        _pendingSlot = slot;
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:[NSString stringWithFormat:@"%@: data version mismatch", slot.shortName]
                                                        message:slot.versionWarning
                                                       delegate:self
                                              cancelButtonTitle:@"Cancel"
                                              otherButtonTitles:@"Launch Anyway", nil];
        [alert show];
        return;
    }
    [self launchSlot:slot];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    CKEpisodeSlot *slot = _pendingSlot;
    _pendingSlot = nil;
    if (slot && buttonIndex != alertView.cancelButtonIndex) {
        [self launchSlot:slot];
    }
}

- (void)launchSlot:(CKEpisodeSlot *)slot {
    if (chdir([slot.resolvedDir UTF8String]) != 0) {
        UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"Cannot open data folder"
                                                        message:slot.resolvedDir
                                                       delegate:nil
                                              cancelButtonTitle:@"OK"
                                              otherButtonTitles:nil];
        [alert show];
        return;
    }

    CKEpisodeSelection *sel = [[CKEpisodeSelection alloc] init];
    sel.episodeNumber = slot.episodeNumber;
    sel.episodeArg = [NSString stringWithFormat:@"%d", slot.episodeNumber];
    sel.dataDirectory = slot.resolvedDir;   // /GAMEPATH and working directory: DOS + Omnispeak files together
    sel.userDirectory = slot.resolvedDir;   // saves and config go next to the data
    self.selection = sel;
}

@end

@implementation CKEpisodeLauncher

+ (CKEpisodeSelection *)presentAndWaitForSelectionWithDefaultDir:(NSString *)defaultDir {
    CKEpisodeLauncherVC *vc = [[CKEpisodeLauncherVC alloc] init];
    vc.defaultDir = defaultDir;

    UIWindow *launcherWindow = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    launcherWindow.backgroundColor = [UIColor colorWithRed:0.06f green:0.08f blue:0.12f alpha:1.0f];
    launcherWindow.windowLevel = UIWindowLevelNormal + 1.0f;
    launcherWindow.rootViewController = vc;
    [launcherWindow makeKeyAndVisible];

    while (vc.selection == nil) {
        @autoreleasepool {
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                                     beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.04]];
        }
    }

    CKEpisodeSelection *result = vc.selection;
    [launcherWindow resignKeyWindow];
    launcherWindow.hidden = YES;
    launcherWindow.rootViewController = nil;
    return result;
}

@end
