//
//  CKVirtualGamepadOverlay.h
//  Omnispeak iOS 6 Port — UIKit Virtual Gamepad Overlay Module
//
//  Compatible with iPhoneOS 6.0 / 6.1 SDK (32-bit armv7 / armv7s).
//  No iOS 7+ APIs used; tracks simultaneous UITouch pointers via CFMutableDictionaryRef.
//

#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    CKGamepadVisualTactical  = 0,
    CKGamepadVisualEGA       = 1,
    CKGamepadVisualWireframe = 2
} CKGamepadVisualStyle;

typedef enum {
    CKDPadModeFixed    = 0,
    CKDPadModeFloating = 1
} CKDPadMode;

typedef struct {
    int upScancode;      // Default: SDL_SCANCODE_UP (IN_SC_UpArrow)
    int downScancode;    // Default: SDL_SCANCODE_DOWN (IN_SC_DownArrow)
    int leftScancode;    // Default: SDL_SCANCODE_LEFT (IN_SC_LeftArrow)
    int rightScancode;   // Default: SDL_SCANCODE_RIGHT (IN_SC_RightArrow)
    int jumpScancode;    // Default: SDL_SCANCODE_LCTRL (IN_SC_Control)
    int pogoScancode;    // Default: SDL_SCANCODE_LALT (IN_SC_Alt)
    int fireScancode;    // Default: SDL_SCANCODE_SPACE (IN_SC_Space)
    int statusScancode;  // Default: SDL_SCANCODE_RETURN (IN_SC_Enter)
    int menuScancode;    // Default: SDL_SCANCODE_ESCAPE (IN_SC_Escape)
    int yesScancode;     // Default: SDL_SCANCODE_Y (answers Y/N prompts such as the quit window)
} CKGamepadKeyMap;

typedef void (*CKGamepadKeyInjectorFn)(int sdlScancode, bool pressed);

// Registers the C callback used to push key transitions into SDL2 / Omnispeak id_in
void CKGamepadSetKeyInjector(CKGamepadKeyInjectorFn fn);
CKGamepadKeyMap CKGamepadDefaultKeyMap(void);

#ifdef __cplusplus
}
#endif

@interface CKVirtualGamepadOverlay : UIView

@property (nonatomic, assign) CKGamepadKeyMap keyMap;
@property (nonatomic, assign) CKDPadMode dpadMode;
@property (nonatomic, assign) CKGamepadVisualStyle visualStyle;
@property (nonatomic, assign) CGFloat overlayAlpha;
@property (nonatomic, assign) CGFloat buttonScale;
@property (nonatomic, assign) CGFloat dpadRadius;
@property (nonatomic, assign) CGFloat deadzoneRatio;
@property (nonatomic, assign) CGFloat diagonalBias;
@property (nonatomic, assign) CGFloat edgeMargin;
@property (nonatomic, assign) BOOL swipeDownTriggersStatus;
@property (nonatomic, assign) BOOL doubleTapTopTriggersMenu;
@property (nonatomic, assign) BOOL twoButtonFireEnabled;
@property (nonatomic, assign) BOOL showUtilityStrip;

- (instancetype)initWithFrame:(CGRect)frame;
- (void)releaseAllInputs;

@end
