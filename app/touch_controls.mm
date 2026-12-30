#import "touch_controls.h"

#include <algorithm>
#include <cmath>
#include <ctime>

#import "port_settings.h"
#import "touch_input.h"

namespace {

NSString* const kLayout = @"TouchLayout";

struct Key {
  NSString* name;    // also the name its position is saved under
  NSString* spoken;
  NSString* symbol;  // SF Symbol, or nil to write the name
  uint32_t button;
  uint32_t color;
};

const Key kKeys[] = {
    {@"Triangle", @"Triangle", @"triangle", PORT_PAD_TRIANGLE, 0x5FD6B4},
    {@"Circle", @"Circle", @"circle", PORT_PAD_CIRCLE, 0xF2707A},
    {@"Cross", @"Cross", @"xmark", PORT_PAD_CROSS, 0x8FB4F5},
    {@"Square", @"Square", @"square", PORT_PAD_SQUARE, 0xE59BD0},
    {@"Up", @"D-pad up", @"chevron.up", PORT_PAD_UP, 0xFFFFFF},
    {@"Down", @"D-pad down", @"chevron.down", PORT_PAD_DOWN, 0xFFFFFF},
    {@"Left", @"D-pad left", @"chevron.left", PORT_PAD_LEFT, 0xFFFFFF},
    {@"Right", @"D-pad right", @"chevron.right", PORT_PAD_RIGHT, 0xFFFFFF},
    {@"L1", @"L1", nil, PORT_PAD_L1, 0xFFFFFF},
    {@"R1", @"R1", nil, PORT_PAD_R1, 0xFFFFFF},
    {@"L2", @"L2", nil, PORT_PAD_L2, 0xFFFFFF},
    {@"R2", @"R2", nil, PORT_PAD_R2, 0xFFFFFF},
    {@"L3", @"L3", nil, PORT_PAD_L3, 0xFFFFFF},
    {@"R3", @"R3", nil, PORT_PAD_R3, 0xFFFFFF},
    {@"Touch pad", @"Touch pad", nil, PORT_PAD_TOUCH_PAD, 0xFFFFFF},
    {@"Shake", @"Shake controller", nil, PORT_PAD_SHAKE, 0xFFFFFF},
    {@"Options", @"Options", nil, PORT_PAD_OPTIONS, 0xFFFFFF},
};

uint64_t Now() { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000; }

UIColor* Color(uint32_t rgb, CGFloat alpha = 1) {
  return [UIColor colorWithRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0
                          blue:(rgb & 255) / 255.0 alpha:alpha];
}
UIColor* Rest() { return [UIColor colorWithWhite:0.06 alpha:0.42]; }
UIColor* Edge() { return [UIColor colorWithWhite:1 alpha:0.24]; }

CGPoint KeepInside(CGPoint center, CGSize size, CGRect area) {
  const CGFloat w = std::min(size.width, CGRectGetWidth(area)) / 2;
  const CGFloat h = std::min(size.height, CGRectGetHeight(area)) / 2;
  return CGPointMake(std::clamp(center.x, CGRectGetMinX(area) + w, CGRectGetMaxX(area) - w),
                     std::clamp(center.y, CGRectGetMinY(area) + h, CGRectGetMaxY(area) - h));
}

// A push from the start point, at most 1 long.
CGPoint Push(CGPoint from, CGPoint to, CGFloat reach) {
  CGPoint push = CGPointMake((to.x - from.x) / reach, (to.y - from.y) / reach);
  const CGFloat length = std::hypot(push.x, push.y);
  return length > 1 ? CGPointMake(push.x / length, push.y / length) : push;
}

}  // namespace

// MARK: - One control

@interface TouchPiece : UIView
@property(nonatomic, copy) NSString* name;
- (void)letGo;
- (BOOL)busy;  // a finger is on it
@end

@interface TouchControls ()
- (void)touched;
@end

@implementation TouchPiece
- (void)layoutSubviews {
  [super layoutSubviews];
  self.layer.cornerRadius = std::min(CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds)) / 2;
}
- (void)letGo {}
- (BOOL)busy { return NO; }
// A finger came or went.
- (void)noteTouch {
  if ([self.superview isKindOfClass:TouchControls.class]) [(TouchControls*)self.superview touched];
}
@end

@interface TouchStick : TouchPiece
- (instancetype)initWithName:(NSString*)name right:(BOOL)right;
- (void)push:(CGPoint)push;
@end
@implementation TouchStick {
  __weak UITouch* _finger;
  UIView* _knob;
  CGPoint _push;
  BOOL _right;
}
- (instancetype)initWithName:(NSString*)name right:(BOOL)right {
  if ((self = [super initWithFrame:CGRectZero])) {
    self.name = name;
    _right = right;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = right ? @"Look stick" : @"Move stick";
    self.accessibilityTraits = UIAccessibilityTraitAllowsDirectInteraction;
    _knob = [UIView new];
    _knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.30];
    _knob.userInteractionEnabled = NO;
    [self addSubview:_knob];
  }
  return self;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  const CGFloat size = CGRectGetWidth(self.bounds);
  _knob.bounds = CGRectMake(0, 0, size * 0.40, size * 0.40);
  _knob.layer.cornerRadius = size * 0.20;
  _knob.center = CGPointMake(size / 2 + _push.x * size * 0.30, size / 2 + _push.y * size * 0.30);
}
- (void)push:(CGPoint)push {
  _push = push;
  PortTouchStick(_right, float(push.x), float(push.y));
  [self setNeedsLayout];
}
- (void)follow {
  const CGFloat size = CGRectGetWidth(self.bounds);
  [self push:Push(CGPointMake(size / 2, size / 2), [_finger locationInView:self], std::max<CGFloat>(1, size * 0.35))];
}
- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_finger) {
    _finger = touches.anyObject;
    [self noteTouch];
    [self follow];
  }
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_finger && [touches containsObject:_finger]) [self follow];
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_finger || ![touches containsObject:_finger]) return;
  [self letGo];
  [self noteTouch];
}
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  [self touchesEnded:touches withEvent:event];
}
- (BOOL)busy { return _finger != nil; }
- (void)letGo {
  _finger = nil;
  [self push:CGPointZero];
}
@end

@interface TouchKey : TouchPiece
@property(nonatomic, weak) TouchStick* look;  // R2 only: sliding on it also looks around
- (instancetype)initWithKey:(const Key&)key;
@end
@implementation TouchKey {
  __weak UITouch* _finger;
  uint32_t _button;
  CGPoint _start;
  BOOL _down;
  BOOL _looking;
}
- (instancetype)initWithKey:(const Key&)key {
  if ((self = [super initWithFrame:CGRectZero])) {
    self.name = key.name;
    _button = key.button;
    self.isAccessibilityElement = YES;
    self.accessibilityLabel = key.spoken;
    self.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitAllowsDirectInteraction;
    UIView* face;
    if (key.symbol) {
      UIImage* image = [UIImage systemImageNamed:key.symbol
          withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightBold]];
      UIImageView* picture = [[UIImageView alloc] initWithImage:image];
      picture.contentMode = UIViewContentModeCenter;
      picture.tintColor = Color(key.color);
      face = picture;
    } else {
      UILabel* text = [UILabel new];
      text.text = key.name;
      text.textColor = Color(key.color);
      text.textAlignment = NSTextAlignmentCenter;
      text.font = [UIFont systemFontOfSize:key.name.length > 2 ? 13 : 15 weight:UIFontWeightSemibold];
      face = text;
    }
    face.frame = self.bounds;
    face.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self addSubview:face];
  }
  return self;
}
- (void)setDown:(BOOL)down {
  if (down == _down) return;
  _down = down;
  self.backgroundColor = down ? [UIColor colorWithWhite:0.55 alpha:0.75] : Rest();
  if (down) PortTouchPress(_button, Now());
  else PortTouchRelease(_button, Now());
}
- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (_finger) return;
  _finger = touches.anyObject;
  [self noteTouch];
  _start = [_finger locationInView:self.superview];
  [self setDown:_button == PORT_PAD_L2 && port_settings::TapToAim() ? !_down : YES];
}
- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!self.look || !_finger || ![touches containsObject:_finger]) return;
  const CGPoint now = [_finger locationInView:self.superview];
  // The thumb on the stick decides; and a finger that only rests on R2 must not turn the view.
  if ([self.look busy]) {
    _looking = NO;
  } else if (_looking || std::hypot(now.x - _start.x, now.y - _start.y) > 10) {
    _looking = YES;
    [self.look push:Push(_start, now, 60)];
  }
}
- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_finger || ![touches containsObject:_finger]) return;
  _finger = nil;
  if (_button != PORT_PAD_L2 || !port_settings::TapToAim()) [self setDown:NO];
  [self stopLooking];
  [self noteTouch];
}
- (BOOL)busy { return _finger != nil; }
- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_finger || ![touches containsObject:_finger]) return;
  [self letGo];
  [self noteTouch];
}
- (void)stopLooking {
  if (_looking && ![self.look busy]) [self.look push:CGPointZero];
  _looking = NO;
}
- (void)letGo {
  _finger = nil;
  [self setDown:NO];
  [self stopLooking];
}
@end

// MARK: - All controls

@implementation TouchControls {
  NSMutableDictionary<NSString*, TouchPiece*>* _pieces;
  NSMutableDictionary<NSString*, NSArray<NSNumber*>*>* _saved;
  __weak UITouch* _finger;
  TouchPiece* _dragged;
  CGPoint _grip;  // from the finger to the middle of the dragged control
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.multipleTouchEnabled = YES;
    _idleTime = 5;
    _pieces = [NSMutableDictionary dictionary];
    _saved = [[NSUserDefaults.standardUserDefaults dictionaryForKey:kLayout] mutableCopy]
        ?: [NSMutableDictionary dictionary];
    TouchStick* look = [[TouchStick alloc] initWithName:@"Look" right:YES];
    [self add:[[TouchStick alloc] initWithName:@"Move" right:NO]];
    [self add:look];
    for (const Key& key : kKeys) {
      TouchKey* piece = [[TouchKey alloc] initWithKey:key];
      if (key.button == PORT_PAD_R2) piece.look = look;
      [self add:piece];
    }
    self.alpha = port_settings::TouchOpacity();
    NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(releaseAll)
                   name:UIApplicationWillResignActiveNotification object:nil];
    [center addObserver:self selector:@selector(settingsChanged)
                   name:port_settings::kTouchChanged object:nil];
  }
  return self;
}

- (void)add:(TouchPiece*)piece {
  piece.backgroundColor = Rest();
  piece.layer.borderColor = Edge().CGColor;
  piece.layer.borderWidth = 1;
  _pieces[piece.name] = piece;
  [self addSubview:piece];
}

- (void)settingsChanged {
  [self touched];
  [self releaseAll];
  [self setNeedsLayout];
}

- (void)releaseAll {
  for (TouchPiece* piece in _pieces.allValues) [piece letGo];
  PortTouchReset();
  [self touched];
}

- (void)willMoveToWindow:(UIWindow*)window {
  [super willMoveToWindow:window];
  if (!window) [self releaseAll];
}

- (void)didMoveToWindow {
  [super didMoveToWindow];
  [self touched];
}

// MARK: Fading out

- (void)setHidden:(BOOL)hidden {
  [super setHidden:hidden];
  [self touched];
}
- (void)setHidesWhenIdle:(BOOL)hides {
  _hidesWhenIdle = hides;
  [self touched];
}

// Shows the controls and counts from the start.
- (void)touched {
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(fade) object:nil];
  _faded = NO;
  const CGFloat alpha = port_settings::TouchOpacity();
  if (self.alpha != alpha) {
    [UIView animateWithDuration:self.window ? 0.12 : 0 delay:0
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{ self.alpha = alpha; } completion:nil];
  }
  if (_hidesWhenIdle && !_arranging && self.window && !self.hidden && port_settings::HideTouchWhenIdle()) {
    [self performSelector:@selector(fade) withObject:nil afterDelay:_idleTime inModes:@[ NSRunLoopCommonModes ]];
  }
}

- (void)fade {
  if (UIAccessibilityIsVoiceOverRunning()) return;
  for (TouchPiece* piece in _pieces.allValues) {
    if (piece.busy) return;  // counts again when the finger leaves
  }
  _faded = YES;
  [UIView animateWithDuration:0.4 delay:0
                      options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                   animations:^{ self.alpha = 0; } completion:nil];
}

- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event {
  if (_faded) {  // UIKit finds nothing in a view without alpha
    if (self.hidden || !self.userInteractionEnabled || ![self pointInside:point withEvent:event]) return nil;
    for (NSString* name in @[ @"Move", @"Look" ]) {
      if (CGRectContainsPoint(_pieces[name].frame, point)) return _pieces[name];
    }
    return self;
  }
  UIView* hit = [super hitTest:point withEvent:event];
  if (_arranging) return hit;
  return hit == self ? nil : hit;  // the rest of the screen belongs to what is below
}

- (CGRect)area {
  const UIEdgeInsets safe = self.safeAreaInsets;
  return UIEdgeInsetsInsetRect(self.bounds, UIEdgeInsetsMake(safe.top + 56, safe.left + 8, safe.bottom + 8, safe.right + 8));
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGRect safe = UIEdgeInsetsInsetRect(self.bounds, self.safeAreaInsets);
  if (CGRectIsEmpty(safe) || CGRectIsEmpty([self area])) return;
  const CGFloat edge = std::clamp(CGRectGetWidth(safe) * 0.03, 12.0, 42.0);
  const CGFloat left = CGRectGetMinX(safe) + edge, right = CGRectGetMaxX(safe) - edge;
  const CGFloat bottom = CGRectGetMaxY(safe) - std::clamp(CGRectGetHeight(safe) * 0.05, 14.0, 35.0);
  const CGFloat fit = std::clamp(CGRectGetHeight(safe) / 380.0, 0.82, 1.2);
  const CGFloat scale = fit * port_settings::TouchSize();
  const CGFloat stick = 112 * scale, key = 46 * scale, step = key + 5, gap = 12 * scale;
  auto place = [&](NSString* name, CGFloat x, CGFloat y, CGFloat w, CGFloat h) {
    TouchPiece* piece = self->_pieces[name];
    piece.bounds = CGRectMake(0, 0, w, h);
    piece.center = CGPointMake(x, y);
  };
  place(@"Move", left + stick / 2, bottom - stick / 2, stick, stick);
  place(@"Look", right - stick / 2, bottom - stick / 2, stick, stick);
  const CGFloat row = bottom - stick - step - key / 2 - gap;
  const CGFloat pad = left + step + key / 2, face = right - step - key / 2;
  place(@"Up", pad, row - step, key, key);
  place(@"Down", pad, row + step, key, key);
  place(@"Left", pad - step, row, key, key);
  place(@"Right", pad + step, row, key, key);
  place(@"Triangle", face, row - step, key, key);
  place(@"Cross", face, row + step, key, key);
  place(@"Square", face - step, row, key, key);
  place(@"Circle", face + step, row, key, key);
  const CGFloat wide = 58 * scale, away = step + key / 2 + gap + wide / 2, half = step / 2;
  place(@"L2", pad + away, row - half, wide, key);
  place(@"L1", pad + away, row + half, wide, key);
  place(@"R2", face - away, row - half, wide, key);
  place(@"R1", face - away, row + half, wide, key);
  place(@"L3", left + stick + gap + key / 2, bottom - key / 2, key, key);
  place(@"R3", right - stick - gap - key / 2, bottom - key / 2, key, key);
  const CGFloat middle = CGRectGetMidX(safe);
  // Three in the room between L3 and R3.
  const CGFloat room = (middle - (left + stick + gap + key) - 12) * 2 / 3;
  const CGFloat small = std::min(80 * std::min<CGFloat>(scale, 1), room);
  place(@"Touch pad", middle - small - 6, bottom - 20, small, 40);
  place(@"Shake", middle, bottom - 20, small, 40);
  place(@"Options", middle + small + 6, bottom - 20, small, 40);

  const CGRect area = [self area];
  for (NSString* name in _pieces) {
    TouchPiece* piece = _pieces[name];
    NSArray<NSNumber*>* at = _saved[name];
    CGPoint center = piece.center;
    if ([at isKindOfClass:NSArray.class] && at.count == 2) {
      const double x = at[0].doubleValue, y = at[1].doubleValue;
      if (std::isfinite(x) && std::isfinite(y)) {
        center = CGPointMake(CGRectGetMinX(area) + x * CGRectGetWidth(area),
                             CGRectGetMinY(area) + y * CGRectGetHeight(area));
      }
    }
    if (piece != _dragged) piece.center = KeepInside(center, piece.bounds.size, area);
  }
}

// MARK: Arranging

- (void)setArranging:(BOOL)arranging {
  [self releaseAll];
  _arranging = arranging;
  [self touched];
  _dragged = nil;
  _finger = nil;
  for (TouchPiece* piece in _pieces.allValues) {
    piece.userInteractionEnabled = !arranging;
    piece.layer.borderWidth = arranging ? 2 : 1;
    piece.layer.borderColor = arranging ? Color(0xB6F23E, 0.8).CGColor : Edge().CGColor;
  }
  [self setNeedsLayout];
}

- (void)resetLayout {
  [_saved removeAllObjects];
  [NSUserDefaults.standardUserDefaults removeObjectForKey:kLayout];
  [self setNeedsLayout];
}

// While arranging the controls take no touches themselves, so their touches arrive here.
- (void)touchesBegan:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_arranging) return [self touched];
  if (_finger) return;
  UITouch* touch = touches.anyObject;
  const CGPoint at = [touch locationInView:self];
  for (TouchPiece* piece in self.subviews.reverseObjectEnumerator) {
    if (CGRectContainsPoint(piece.frame, at)) {
      _finger = touch;
      _dragged = piece;
      _grip = CGPointMake(piece.center.x - at.x, piece.center.y - at.y);
      [self bringSubviewToFront:piece];
      return;
    }
  }
}

- (void)touchesMoved:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_dragged || !_finger || ![touches containsObject:_finger]) return;
  const CGPoint at = [_finger locationInView:self];
  _dragged.center = KeepInside(CGPointMake(at.x + _grip.x, at.y + _grip.y), _dragged.bounds.size, [self area]);
}

- (void)touchesEnded:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_dragged || !_finger || ![touches containsObject:_finger]) return;
  const CGRect area = [self area];
  _saved[_dragged.name] = @[ @((_dragged.center.x - CGRectGetMinX(area)) / CGRectGetWidth(area)),
                             @((_dragged.center.y - CGRectGetMinY(area)) / CGRectGetHeight(area)) ];
  [NSUserDefaults.standardUserDefaults setObject:_saved forKey:kLayout];
  _dragged = nil;
  _finger = nil;
}

- (void)touchesCancelled:(NSSet<UITouch*>*)touches withEvent:(UIEvent*)event {
  if (!_finger || ![touches containsObject:_finger]) return;
  _dragged = nil;
  _finger = nil;
  [self setNeedsLayout];
}
@end

// MARK: - Try the controls

@interface TouchTest : UIViewController
@end
@implementation TouchTest {
  TouchControls* _controls;
  UILabel* _pressed;
  UILabel* _sticks;
  UIButton* _arrange;
  UIButton* _reset;
  CADisplayLink* _clock;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskLandscape; }
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return UIRectEdgeAll; }

- (UIButton*)bar:(NSString*)title action:(SEL)action {
  UIButton* button = [UIButton buttonWithType:UIButtonTypeSystem];
  [button setTitle:title forState:UIControlStateNormal];
  button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
  [button addTarget:self action:action forControlEvents:UIControlEventPrimaryActionTriggered];
  [button.heightAnchor constraintEqualToConstant:44].active = YES;
  return button;
}

- (UILabel*)label:(UIFont*)font {
  UILabel* label = [UILabel new];
  label.font = font;
  label.textAlignment = NSTextAlignmentCenter;
  label.numberOfLines = 2;
  return label;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = Color(0x1B212B);
  self.view.tintColor = Color(0xB6F23E);
  _pressed = [self label:[UIFont systemFontOfSize:20 weight:UIFontWeightSemibold]];
  _pressed.textColor = Color(0xEEF1F7);
  _sticks = [self label:[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightRegular]];
  _sticks.textColor = Color(0x98A1B5);
  UIStackView* words = [[UIStackView alloc] initWithArrangedSubviews:@[ _pressed, _sticks ]];
  words.axis = UILayoutConstraintAxisVertical;
  words.spacing = 6;
  _controls = [TouchControls new];
  _reset = [self bar:@"Reset" action:@selector(reset)];
  _reset.hidden = YES;
  _arrange = [self bar:@"Arrange" action:@selector(arrange)];
  UIButton* done = [self bar:@"Done" action:@selector(close)];
  UIStackView* bar = [[UIStackView alloc] initWithArrangedSubviews:@[ _reset, _arrange, done ]];
  bar.spacing = 26;
  for (UIView* view in @[ words, _controls, bar ]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:view];
  }
  UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [_controls.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [_controls.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    [_controls.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [_controls.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    [bar.topAnchor constraintEqualToAnchor:safe.topAnchor constant:8],
    [bar.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-22],
    [words.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:22],
    [words.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
  ]];
  _pressed.textAlignment = _sticks.textAlignment = NSTextAlignmentLeft;
}

- (void)viewWillAppear:(BOOL)animated {
  [super viewWillAppear:animated];
  _clock = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
  [_clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)viewDidDisappear:(BOOL)animated {
  [super viewDidDisappear:animated];
  [_clock invalidate];
  _clock = nil;
}

// Reads the controls the way the game does.
- (void)tick {
  PortTouchState pad;
  PortTouchRead(Now(), &pad);
  NSMutableArray<NSString*>* names = [NSMutableArray array];
  const uint32_t down = pad.buttons | (pad.shake ? uint32_t(PORT_PAD_SHAKE) : 0);
  for (const Key& key : kKeys) {
    if (down & key.button) [names addObject:key.name];
  }
  NSString* pressed = _controls.arranging ? @"Drag a control to move it"
      : names.count ? [names componentsJoinedByString:@" + "] : @"Press any control";
  NSString* sticks = _controls.arranging ? @"Its place is saved when you let go"
      : [NSString stringWithFormat:@"Move %d, %d   Look %d, %d",
            pad.lx - 128, pad.ly - 128, pad.rx - 128, pad.ry - 128];
  if (![_pressed.text isEqualToString:pressed]) _pressed.text = pressed;
  if (![_sticks.text isEqualToString:sticks]) _sticks.text = sticks;
}

- (void)arrange {
  _controls.arranging = !_controls.arranging;
  _reset.hidden = !_controls.arranging;
  [_arrange setTitle:_controls.arranging ? @"Try" : @"Arrange" forState:UIControlStateNormal];
}
- (void)reset { [_controls resetLayout]; }
- (void)close { [self dismissViewControllerAnimated:YES completion:nil]; }
@end

UIViewController* MakeTouchTest() {
  TouchTest* test = [TouchTest new];
  test.modalPresentationStyle = UIModalPresentationFullScreen;
  return test;
}
