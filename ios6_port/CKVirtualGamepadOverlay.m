//
//  CKVirtualGamepadOverlay.m
//  Omnispeak iOS 6 Port — UIKit Virtual Gamepad Overlay Module
//
//  Maps multi-touch D-Pad, face buttons (Jump / Pogo / Fire), utility strip
//  (Status / Menu / F5 / F9), and swipe/double-tap gestures to Omnispeak
//  SDL2 scancodes on 32-bit iOS 6.
//

#import "CKVirtualGamepadOverlay.h"
#import <QuartzCore/QuartzCore.h>
#include "SDL.h"

typedef NS_ENUM(NSInteger, CKControlRegion) {
    CKControlNone = 0,
    CKControlDPad,
    CKControlJump,
    CKControlPogo,
    CKControlFire,
    CKControlStatus,
    CKControlMenu,
    CKControlQuickSave,
    CKControlQuickLoad,
    CKControlYes
};

// A key must stay down at least this long. Omnispeak reads key *state* once per game tick,
// so a press and release that land inside one tick would otherwise be lost completely.
static const CFTimeInterval kCKMinKeyHold = 0.055;
#define CK_KEY_TABLE 512   // SDL_NUM_SCANCODES

static CKGamepadKeyInjectorFn gKeyInjector = NULL;

static void CKDefaultSDLKeyInjector(int sdlScancode, bool pressed) {
    SDL_Event ev;
    SDL_memset(&ev, 0, sizeof(ev));
    ev.type = pressed ? SDL_KEYDOWN : SDL_KEYUP;
    ev.key.state = pressed ? SDL_PRESSED : SDL_RELEASED;
    ev.key.repeat = 0;
    ev.key.keysym.scancode = (SDL_Scancode)sdlScancode;
    ev.key.keysym.sym = SDL_GetKeyFromScancode((SDL_Scancode)sdlScancode);
    SDL_PushEvent(&ev);
}

void CKGamepadSetKeyInjector(CKGamepadKeyInjectorFn fn) {
    gKeyInjector = fn;
}

CKGamepadKeyMap CKGamepadDefaultKeyMap(void) {
    CKGamepadKeyMap map;
    map.upScancode     = SDL_SCANCODE_UP;
    map.downScancode   = SDL_SCANCODE_DOWN;
    map.leftScancode   = SDL_SCANCODE_LEFT;
    map.rightScancode  = SDL_SCANCODE_RIGHT;
    map.jumpScancode   = SDL_SCANCODE_LCTRL;
    map.pogoScancode   = SDL_SCANCODE_LALT;
    map.fireScancode   = SDL_SCANCODE_SPACE;
    map.statusScancode = SDL_SCANCODE_RETURN;
    map.menuScancode   = SDL_SCANCODE_ESCAPE;
    map.yesScancode    = SDL_SCANCODE_Y;
    return map;
}

@interface CKVirtualGamepadOverlay () <UIGestureRecognizerDelegate>
@end

@implementation CKVirtualGamepadOverlay {
    // Pointer-keyed touch table compatible with iOS 6 ARC & non-ARC
    CFMutableDictionaryRef _activeTouches;
    UITouch *_dpadTouch;
    CGPoint _dpadOrigin;
    CGPoint _dpadThumbOffset;

    // Current latched key states
    BOOL _dirUp;
    BOOL _dirDown;
    BOOL _dirLeft;
    BOOL _dirRight;
    BOOL _btnJump;
    BOOL _btnPogo;
    BOOL _btnFire;
    BOOL _btnStatus;
    BOOL _btnMenu;
    BOOL _btnQuickSave;
    BOOL _btnQuickLoad;
    BOOL _btnYes;
    BOOL _releasingAll;   // releaseAllInputs: skip the minimum-hold delay

    // Per-scancode press tracking (minimum hold time, delayed release)
    BOOL _keyIsDown[CK_KEY_TABLE];
    BOOL _pendingRelease[CK_KEY_TABLE];
    uint32_t _releaseGen[CK_KEY_TABLE];
    CFTimeInterval _pressedAt[CK_KEY_TABLE];

    // Cached button rects recomputed on layoutSubviews
    CGRect _dpadRect;
    CGRect _jumpRect;
    CGRect _pogoRect;
    CGRect _fireRect;
    CGRect _statusRect;
    CGRect _menuRect;
    CGRect _quickSaveRect;
    CGRect _quickLoadRect;
    CGRect _yesRect;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor clearColor];
        self.opaque = NO;
        self.multipleTouchEnabled = YES;
        self.exclusiveTouch = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        _keyMap = CKGamepadDefaultKeyMap();
        _dpadMode = CKDPadModeFixed;
        _visualStyle = CKGamepadVisualTactical;
        _overlayAlpha = 0.72f;
        _buttonScale = 1.00f;
        _dpadRadius = 68.0f;
        _deadzoneRatio = 0.22f;
        _diagonalBias = 0.38f;
        _edgeMargin = 18.0f;
        _swipeDownTriggersStatus = YES;
        _doubleTapTopTriggersMenu = YES;
        _twoButtonFireEnabled = NO;
        _showUtilityStrip = YES;

        _activeTouches = CFDictionaryCreateMutable(kCFAllocatorDefault, 16, NULL, NULL);

        if (_swipeDownTriggersStatus) {
            UISwipeGestureRecognizer *swipeDown = [[UISwipeGestureRecognizer alloc]
                initWithTarget:self action:@selector(handleSwipeStatus:)];
            swipeDown.direction = UISwipeGestureRecognizerDirectionDown;
            swipeDown.numberOfTouchesRequired = 2;
            swipeDown.cancelsTouchesInView = NO;
            swipeDown.delaysTouchesBegan = NO;
            swipeDown.delaysTouchesEnded = NO;   // default YES would hold back button releases
            swipeDown.delegate = self;
            [self addGestureRecognizer:swipeDown];
        }

        if (_doubleTapTopTriggersMenu) {
            UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc]
                initWithTarget:self action:@selector(handleDoubleTapMenu:)];
            doubleTap.numberOfTapsRequired = 2;
            doubleTap.cancelsTouchesInView = NO;
            doubleTap.delaysTouchesBegan = NO;
            doubleTap.delaysTouchesEnded = NO;   // default YES made quick button taps merge into one long press
            doubleTap.delegate = self;
            [self addGestureRecognizer:doubleTap];
        }
    }
    return self;
}

- (void)dealloc {
    [self releaseAllInputs];
    if (_activeTouches) {
        CFRelease(_activeTouches);
        _activeTouches = NULL;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize sz = self.bounds.size;
    CGFloat m = _edgeMargin;
    CGFloat r = _dpadRadius * _buttonScale;

    // Bottom-left 8-way D-Pad
    _dpadOrigin = CGPointMake(m + r + 8.0f, sz.height - m - r - 8.0f);
    _dpadRect = CGRectMake(_dpadOrigin.x - r, _dpadOrigin.y - r, r * 2.0f, r * 2.0f);

    // Bottom-right ergonomic arc: Jump (bottom-inner), Pogo (top-inner), Fire (outer-right)
    CGFloat btnSize = 54.0f * _buttonScale;
    CGFloat rightEdge = sz.width - m - btnSize;
    CGFloat bottomEdge = sz.height - m - btnSize;

    _jumpRect = CGRectMake(rightEdge - btnSize * 1.18f, bottomEdge - 4.0f, btnSize, btnSize);
    _fireRect = CGRectMake(rightEdge, bottomEdge - btnSize * 0.58f, btnSize, btnSize);
    _pogoRect = CGRectMake(rightEdge - btnSize * 0.95f, bottomEdge - btnSize * 1.32f, btnSize, btnSize);

    // Top utility strip (Status / Menu / F5 / F9)
    CGFloat utilW = 58.0f;
    CGFloat utilH = 26.0f;
    _menuRect      = CGRectMake(m, m, utilW, utilH);
    _statusRect    = CGRectMake(sz.width - m - utilW, m, utilW, utilH);
    _quickSaveRect = CGRectMake(m + utilW + 8.0f, m, 40.0f, utilH);
    _quickLoadRect = CGRectMake(sz.width - m - utilW - 48.0f, m, 40.0f, utilH);
    _yesRect       = CGRectMake(sz.width * 0.5f - 20.0f, m, 40.0f, utilH);

    [self setNeedsDisplay];
}

#pragma mark - Scancode Dispatch

- (void)sendKey:(int)scancode pressed:(BOOL)pressed {
    CKGamepadKeyInjectorFn injector = gKeyInjector ? gKeyInjector : CKDefaultSDLKeyInjector;
    injector(scancode, pressed ? true : false);
}

- (void)emitScancode:(int)scancode pressed:(BOOL)pressed {
    if (scancode <= 0) return;
    if (scancode >= CK_KEY_TABLE) {
        [self sendKey:scancode pressed:pressed];
        return;
    }

    CFTimeInterval now = CACurrentMediaTime();
    if (pressed) {
        if (_pendingRelease[scancode]) {
            // The previous tap is still waiting for its release: finish it first so the
            // game sees two separate presses instead of one long one.
            _pendingRelease[scancode] = NO;
            _releaseGen[scancode]++;
            _keyIsDown[scancode] = NO;
            [self sendKey:scancode pressed:NO];
        }
        if (_keyIsDown[scancode]) return;   // already down
        _keyIsDown[scancode] = YES;
        _pressedAt[scancode] = now;
        [self sendKey:scancode pressed:YES];
        return;
    }

    if (!_keyIsDown[scancode]) return;
    CFTimeInterval held = now - _pressedAt[scancode];
    if (held >= kCKMinKeyHold || _releasingAll) {
        _pendingRelease[scancode] = NO;
        _releaseGen[scancode]++;
        _keyIsDown[scancode] = NO;
        [self sendKey:scancode pressed:NO];
        return;
    }
    if (_pendingRelease[scancode]) return;

    _pendingRelease[scancode] = YES;
    uint32_t gen = ++_releaseGen[scancode];
    int64_t delayNs = (int64_t)((kCKMinKeyHold - held) * (double)NSEC_PER_SEC);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delayNs), dispatch_get_main_queue(), ^{
        if (!self->_pendingRelease[scancode] || self->_releaseGen[scancode] != gen) return;
        self->_pendingRelease[scancode] = NO;
        self->_keyIsDown[scancode] = NO;
        [self sendKey:scancode pressed:NO];
    });
}

// Releases every key immediately (app going to background, overlay torn down).
- (void)forceReleaseAllKeys {
    for (int sc = 1; sc < CK_KEY_TABLE; sc++) {
        if (_keyIsDown[sc]) {
            _pendingRelease[sc] = NO;
            _releaseGen[sc]++;
            _keyIsDown[sc] = NO;
            [self sendKey:sc pressed:NO];
        }
    }
}

- (void)syncKeyFlag:(BOOL *)flag scancode:(int)scancode next:(BOOL)next {
    if (*flag != next) {
        *flag = next;
        [self emitScancode:scancode pressed:next];
    }
}

- (void)releaseAllInputs {
    _releasingAll = YES;
    [self syncKeyFlag:&_dirUp scancode:_keyMap.upScancode next:NO];
    [self syncKeyFlag:&_dirDown scancode:_keyMap.downScancode next:NO];
    [self syncKeyFlag:&_dirLeft scancode:_keyMap.leftScancode next:NO];
    [self syncKeyFlag:&_dirRight scancode:_keyMap.rightScancode next:NO];
    [self syncKeyFlag:&_btnJump scancode:_keyMap.jumpScancode next:NO];
    [self syncKeyFlag:&_btnPogo scancode:_keyMap.pogoScancode next:NO];
    [self syncKeyFlag:&_btnFire scancode:_keyMap.fireScancode next:NO];
    [self syncKeyFlag:&_btnStatus scancode:_keyMap.statusScancode next:NO];
    [self syncKeyFlag:&_btnMenu scancode:_keyMap.menuScancode next:NO];
    [self syncKeyFlag:&_btnQuickSave scancode:SDL_SCANCODE_F5 next:NO];
    [self syncKeyFlag:&_btnQuickLoad scancode:SDL_SCANCODE_F9 next:NO];
    [self syncKeyFlag:&_btnYes scancode:_keyMap.yesScancode next:NO];
    [self forceReleaseAllKeys];
    _releasingAll = NO;
    _dpadTouch = nil;
    _dpadThumbOffset = CGPointZero;
    if (_activeTouches) {
        CFDictionaryRemoveAllValues(_activeTouches);
    }
    [self setNeedsDisplay];
}

#pragma mark - Gestures

- (void)handleSwipeStatus:(UISwipeGestureRecognizer *)gr {
    if (gr.state == UIGestureRecognizerStateRecognized) {
        [self emitScancode:_keyMap.statusScancode pressed:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(80 * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            [self emitScancode:self->_keyMap.statusScancode pressed:NO];
        });
    }
}

- (void)handleDoubleTapMenu:(UITapGestureRecognizer *)gr {
    CGPoint pt = [gr locationInView:self];
    if (gr.state == UIGestureRecognizerStateRecognized && pt.y < self.bounds.size.height * 0.25f) {
        [self emitScancode:_keyMap.menuScancode pressed:YES];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(80 * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            [self emitScancode:self->_keyMap.menuScancode pressed:NO];
        });
    }
}

#pragma mark - UIGestureRecognizerDelegate

// Touches that start on a control belong to the controls only. Letting the double-tap /
// swipe recognizers watch them delays and merges button taps.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    return [self controlForPoint:[touch locationInView:self]] == CKControlNone;
}

#pragma mark - Hit Testing & Multi-Touch Tracking

- (CGRect)rectForRegion:(CKControlRegion)reg {
    switch (reg) {
        case CKControlJump:      return _jumpRect;
        case CKControlPogo:      return _pogoRect;
        case CKControlFire:      return _fireRect;
        case CKControlStatus:    return _statusRect;
        case CKControlMenu:      return _menuRect;
        case CKControlQuickSave: return _quickSaveRect;
        case CKControlQuickLoad: return _quickLoadRect;
        case CKControlYes:       return _yesRect;
        default:                 return CGRectZero;
    }
}

- (CKControlRegion)controlForPoint:(CGPoint)pt {
    CGFloat padSlop = 14.0f;
    if (_showUtilityStrip) {
        if (CGRectContainsPoint(CGRectInset(_menuRect, -6, -6), pt)) return CKControlMenu;
        if (CGRectContainsPoint(CGRectInset(_statusRect, -6, -6), pt)) return CKControlStatus;
        if (CGRectContainsPoint(CGRectInset(_quickSaveRect, -4, -6), pt)) return CKControlQuickSave;
        if (CGRectContainsPoint(CGRectInset(_quickLoadRect, -4, -6), pt)) return CKControlQuickLoad;
        if (CGRectContainsPoint(CGRectInset(_yesRect, -4, -6), pt)) return CKControlYes;
    }

    // Jump / Pogo / Fire: their enlarged hit areas overlap, so pick the button whose centre
    // is closest instead of whichever is tested first.
    CKControlRegion actionRegions[3] = { CKControlJump, CKControlPogo, CKControlFire };
    CKControlRegion bestRegion = CKControlNone;
    CGFloat bestDist = CGFLOAT_MAX;
    for (int i = 0; i < 3; i++) {
        CGRect r = [self rectForRegion:actionRegions[i]];
        if (!CGRectContainsPoint(CGRectInset(r, -padSlop, -padSlop), pt)) continue;
        CGFloat d = hypotf((float)(pt.x - CGRectGetMidX(r)), (float)(pt.y - CGRectGetMidY(r)));
        if (d < bestDist) {
            bestDist = d;
            bestRegion = actionRegions[i];
        }
    }
    if (bestRegion != CKControlNone) return bestRegion;

    // Left-half floating or fixed D-Pad zone
    if (_dpadMode == CKDPadModeFloating && pt.x < self.bounds.size.width * 0.45f && pt.y > 48.0f) {
        return CKControlDPad;
    }
    if (CGRectContainsPoint(CGRectInset(_dpadRect, -22.0f, -22.0f), pt)) {
        return CKControlDPad;
    }
    return CKControlNone;
}

- (void)updateDPadForPoint:(CGPoint)pt {
    CGFloat maxR = _dpadRadius * _buttonScale;
    CGFloat dx = pt.x - _dpadOrigin.x;
    CGFloat dy = pt.y - _dpadOrigin.y;
    CGFloat dist = hypotf((float)dx, (float)dy);

    if (dist > maxR && dist > 0.001f) {
        _dpadThumbOffset = CGPointMake((dx / dist) * maxR, (dy / dist) * maxR);
    } else {
        _dpadThumbOffset = CGPointMake(dx, dy);
    }

    CGFloat deadzone = maxR * _deadzoneRatio;
    BOOL nextUp = NO, nextDown = NO, nextLeft = NO, nextRight = NO;

    if (dist >= deadzone) {
        CGFloat nx = dx / dist;
        CGFloat ny = dy / dist;
        CGFloat thresh = _diagonalBias; // e.g. 0.38 (~22 deg cone for clean 8-way diagonals)
        nextRight = (nx >  thresh);
        nextLeft  = (nx < -thresh);
        nextDown  = (ny >  thresh);
        nextUp    = (ny < -thresh);
    }

    [self syncKeyFlag:&_dirUp    scancode:_keyMap.upScancode    next:nextUp];
    [self syncKeyFlag:&_dirDown  scancode:_keyMap.downScancode  next:nextDown];
    [self syncKeyFlag:&_dirLeft  scancode:_keyMap.leftScancode  next:nextLeft];
    [self syncKeyFlag:&_dirRight scancode:_keyMap.rightScancode next:nextRight];
}

- (void)recomputeButtonStatesFromActiveTouches {
    BOOL j = NO, p = NO, f = NO, s = NO, m = NO, f5 = NO, f9 = NO, y = NO;
    BOOL hasDpad = NO;

    CFIndex count = CFDictionaryGetCount(_activeTouches);
    if (count > 0) {
        const void **values = (const void **)calloc((size_t)count, sizeof(void *));
        const void **keys   = (const void **)calloc((size_t)count, sizeof(void *));
        CFDictionaryGetKeysAndValues(_activeTouches, keys, values);
        for (CFIndex i = 0; i < count; i++) {
            CKControlRegion reg = (CKControlRegion)(intptr_t)values[i];
            switch (reg) {
                case CKControlDPad:      hasDpad = YES; break;
                case CKControlJump:      j = YES; break;
                case CKControlPogo:      p = YES; break;
                case CKControlFire:      f = YES; break;
                case CKControlStatus:    s = YES; break;
                case CKControlMenu:      m = YES; break;
                case CKControlQuickSave: f5 = YES; break;
                case CKControlQuickLoad: f9 = YES; break;
                case CKControlYes:       y = YES; break;
                default: break;
            }
        }
        free(values);
        free(keys);
    }

    if (!hasDpad) {
        _dpadThumbOffset = CGPointZero;
        [self syncKeyFlag:&_dirUp    scancode:_keyMap.upScancode    next:NO];
        [self syncKeyFlag:&_dirDown  scancode:_keyMap.downScancode  next:NO];
        [self syncKeyFlag:&_dirLeft  scancode:_keyMap.leftScancode  next:NO];
        [self syncKeyFlag:&_dirRight scancode:_keyMap.rightScancode next:NO];
    }

    if (_twoButtonFireEnabled && f) {
        // Two-button firing mode maps Fire button to simultaneous Jump+Pogo
        j = YES;
        p = YES;
    }

    [self syncKeyFlag:&_btnJump      scancode:_keyMap.jumpScancode   next:j];
    [self syncKeyFlag:&_btnPogo      scancode:_keyMap.pogoScancode   next:p];
    [self syncKeyFlag:&_btnFire      scancode:_keyMap.fireScancode   next:f];
    [self syncKeyFlag:&_btnStatus    scancode:_keyMap.statusScancode next:s];
    [self syncKeyFlag:&_btnMenu      scancode:_keyMap.menuScancode   next:m];
    [self syncKeyFlag:&_btnQuickSave scancode:SDL_SCANCODE_F5        next:f5];
    [self syncKeyFlag:&_btnQuickLoad scancode:SDL_SCANCODE_F9        next:f9];
    [self syncKeyFlag:&_btnYes       scancode:_keyMap.yesScancode    next:y];

    [self setNeedsDisplay];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        CGPoint pt = [touch locationInView:self];
        CKControlRegion reg = [self controlForPoint:pt];
        if (reg == CKControlDPad && _dpadTouch == nil) {
            _dpadTouch = touch;
            if (_dpadMode == CKDPadModeFloating) {
                _dpadOrigin = pt;
                CGFloat r = _dpadRadius * _buttonScale;
                _dpadRect = CGRectMake(pt.x - r, pt.y - r, r * 2.0f, r * 2.0f);
            }
            [self updateDPadForPoint:pt];
        } else if (reg == CKControlDPad) {
            reg = CKControlNone;   // only one finger drives the D-Pad
        }
        CFDictionarySetValue(_activeTouches, (__bridge const void *)touch, (const void *)(intptr_t)reg);
    }
    [self recomputeButtonStatesFromActiveTouches];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        CGPoint pt = [touch locationInView:self];
        if (touch == _dpadTouch) {
            [self updateDPadForPoint:pt];
        } else {
            CKControlRegion reg = [self controlForPoint:pt];
            CKControlRegion prev = (CKControlRegion)(intptr_t)CFDictionaryGetValue(_activeTouches, (__bridge const void *)touch);
            if (reg == CKControlNone && prev != CKControlNone && prev != CKControlDPad) {
                // Finger rolled just off the button: keep it held within a generous margin.
                CGRect keepRect = CGRectInset([self rectForRegion:prev], -36.0f, -36.0f);
                if (CGRectContainsPoint(keepRect, pt)) reg = prev;
            }
            if (reg != CKControlDPad) {
                CFDictionarySetValue(_activeTouches, (__bridge const void *)touch, (const void *)(intptr_t)reg);
            }
        }
    }
    [self recomputeButtonStatesFromActiveTouches];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
    for (UITouch *touch in touches) {
        if (touch == _dpadTouch) {
            _dpadTouch = nil;
        }
        CFDictionaryRemoveValue(_activeTouches, (__bridge const void *)touch);
    }
    [self recomputeButtonStatesFromActiveTouches];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
    [self touchesEnded:touches withEvent:event];
}

#pragma mark - CoreGraphics Rendering (iOS 6 Compatible)

- (void)drawActionButton:(CGRect)rect title:(NSString *)title active:(BOOL)active accent:(UIColor *)accent ctx:(CGContextRef)ctx {
    CGFloat alpha = active ? MIN(1.0f, _overlayAlpha + 0.25f) : _overlayAlpha;
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx, alpha);

    UIBezierPath *circle = [UIBezierPath bezierPathWithOvalInRect:rect];
    UIColor *fillColor = active
        ? [accent colorWithAlphaComponent:0.55f]
        : (_visualStyle == CKGamepadVisualWireframe
            ? [UIColor clearColor]
            : [UIColor colorWithWhite:0.08f alpha:0.65f]);
    [fillColor setFill];
    [circle fill];

    UIColor *strokeColor = active ? accent : [UIColor colorWithWhite:0.92f alpha:0.65f];
    [strokeColor setStroke];
    circle.lineWidth = active ? 2.5f : 1.5f;
    [circle stroke];

    UIFont *font = [UIFont boldSystemFontOfSize:11.0f * _buttonScale];
    CGSize textSz = [title sizeWithFont:font];
    CGRect textRect = CGRectMake(
        CGRectGetMidX(rect) - textSz.width * 0.5f,
        CGRectGetMidY(rect) - textSz.height * 0.5f,
        textSz.width, textSz.height
    );
    [[UIColor whiteColor] setFill];
    [title drawInRect:textRect withFont:font];
    CGContextRestoreGState(ctx);
}

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;

    // 1. D-Pad Base & Thumb Indicator
    CGContextSaveGState(ctx);
    CGContextSetAlpha(ctx, _overlayAlpha);

    UIBezierPath *padBg = [UIBezierPath bezierPathWithOvalInRect:_dpadRect];
    [[UIColor colorWithWhite:0.06f alpha:(_visualStyle == CKGamepadVisualWireframe ? 0.15f : 0.55f)] setFill];
    [padBg fill];
    [[UIColor colorWithWhite:0.9f alpha:0.55f] setStroke];
    padBg.lineWidth = 1.5f;
    [padBg stroke];

    // Thumb nub
    CGFloat nubR = 18.0f * _buttonScale;
    CGRect nubRect = CGRectMake(
        _dpadOrigin.x + _dpadThumbOffset.x - nubR,
        _dpadOrigin.y + _dpadThumbOffset.y - nubR,
        nubR * 2.0f, nubR * 2.0f
    );
    UIBezierPath *nubPath = [UIBezierPath bezierPathWithOvalInRect:nubRect];
    [[UIColor colorWithRed:0.22f green:0.56f blue:0.98f alpha:(_dpadTouch ? 0.85f : 0.45f)] setFill];
    [nubPath fill];
    CGContextRestoreGState(ctx);

    // 2. Action Buttons (Jump / Pogo / Fire)
    UIColor *jumpColor = (_visualStyle == CKGamepadVisualEGA)
        ? [UIColor colorWithRed:0.33f green:1.0f blue:0.33f alpha:1.0f]
        : [UIColor colorWithRed:0.20f green:0.55f blue:0.98f alpha:1.0f];
    UIColor *pogoColor = (_visualStyle == CKGamepadVisualEGA)
        ? [UIColor colorWithRed:1.0f green:1.0f blue:0.33f alpha:1.0f]
        : [UIColor colorWithRed:0.95f green:0.65f blue:0.15f alpha:1.0f];
    UIColor *fireColor = (_visualStyle == CKGamepadVisualEGA)
        ? [UIColor colorWithRed:1.0f green:0.33f blue:0.33f alpha:1.0f]
        : [UIColor colorWithRed:0.90f green:0.28f blue:0.28f alpha:1.0f];

    [self drawActionButton:_jumpRect title:@"JUMP" active:_btnJump accent:jumpColor ctx:ctx];
    [self drawActionButton:_pogoRect title:@"POGO" active:_btnPogo accent:pogoColor ctx:ctx];
    [self drawActionButton:_fireRect title:@"FIRE" active:_btnFire accent:fireColor ctx:ctx];

    // 3. Utility Strip
    if (_showUtilityStrip) {
        UIColor *utilAccent = [UIColor colorWithWhite:0.85f alpha:1.0f];
        [self drawActionButton:_menuRect title:@"MENU" active:_btnMenu accent:utilAccent ctx:ctx];
        [self drawActionButton:_statusRect title:@"STATUS" active:_btnStatus accent:utilAccent ctx:ctx];
        [self drawActionButton:_quickSaveRect title:@"F5" active:_btnQuickSave accent:utilAccent ctx:ctx];
        [self drawActionButton:_quickLoadRect title:@"F9" active:_btnQuickLoad accent:utilAccent ctx:ctx];
        [self drawActionButton:_yesRect title:@"Y" active:_btnYes
                        accent:[UIColor colorWithRed:0.33f green:1.0f blue:0.33f alpha:1.0f] ctx:ctx];
    }
}

@end
