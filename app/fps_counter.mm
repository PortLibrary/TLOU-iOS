#import "fps_counter.h"

#import <QuartzCore/QuartzCore.h>

#include <deque>
#include <utility>

namespace {
UIColor* Color(uint32_t rgb) {
  return [UIColor colorWithRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0 blue:(rgb & 255) / 255.0 alpha:1];
}
UIFont* Rounded(CGFloat size, UIFontWeight weight) {
  UIFont* font = [UIFont monospacedDigitSystemFontOfSize:size weight:weight];
  UIFontDescriptor* round = [font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
  return round ? [UIFont fontWithDescriptor:round size:size] : font;
}
}  // namespace

@implementation FPSCounter {
  int _target;
  uint64_t (^_frames)(void);
  std::deque<std::pair<CFTimeInterval, uint64_t>> _readings;
  UIView* _dot;
  UILabel* _number;
  NSTimer* _timer;
}

- (instancetype)initWithTarget:(int)target frames:(uint64_t (^)(void))frames {
  if ((self = [super initWithFrame:CGRectZero])) {
    _target = target > 0 ? target : 60;
    _frames = [frames copy];
    self.accessibilityIdentifier = @"game.fps";
    self.userInteractionEnabled = NO;  // touches go to the game
    self.hidden = YES;                 // until the game draws
    self.backgroundColor = [UIColor colorWithWhite:0.03 alpha:0.5];
    self.layer.cornerRadius = 10;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;

    _dot = [UIView new];
    _dot.layer.cornerRadius = 2.5;
    _dot.layer.shadowOpacity = 0.9;
    _dot.layer.shadowRadius = 3;
    _dot.layer.shadowOffset = CGSizeZero;
    _number = [UILabel new];
    _number.font = Rounded(12, UIFontWeightBold);
    _number.textColor = UIColor.whiteColor;
    _number.textAlignment = NSTextAlignmentRight;
    _number.accessibilityIdentifier = @"game.fps.number";
    UILabel* unit = [UILabel new];
    unit.attributedText = [[NSAttributedString alloc] initWithString:@"FPS" attributes:@{
      NSFontAttributeName : Rounded(8, UIFontWeightSemibold),
      NSForegroundColorAttributeName : [UIColor colorWithWhite:1 alpha:0.55],
      NSKernAttributeName : @0.6,
    }];
    UIStackView* row = [[UIStackView alloc] initWithArrangedSubviews:@[ _dot, _number, unit ]];
    row.alignment = UIStackViewAlignmentCenter;
    row.spacing = 3;
    [row setCustomSpacing:4 afterView:_dot];
    row.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:row];
    [NSLayoutConstraint activateConstraints:@[
      [_dot.widthAnchor constraintEqualToConstant:5],
      [_dot.heightAnchor constraintEqualToConstant:5],
      [_number.widthAnchor constraintGreaterThanOrEqualToConstant:16],  // keeps its size from 9 to 10
      [self.heightAnchor constraintEqualToConstant:20],
      [row.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
      [row.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:8],
      [row.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-7],
    ]];
  }
  return self;
}

- (void)showIn:(UIView*)view {
  self.translatesAutoresizingMaskIntoConstraints = NO;
  [view addSubview:self];
  [NSLayoutConstraint activateConstraints:@[
    [self.leadingAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.leadingAnchor constant:10],
    [self.topAnchor constraintEqualToAnchor:view.safeAreaLayoutGuide.topAnchor constant:8],
  ]];
  [self stop];
  __weak FPSCounter* weak = self;
  _timer = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer* timer) {
    FPSCounter* counter = weak;
    if (!counter) return [timer invalidate];
    [counter read:counter->_frames() at:CACurrentMediaTime()];
  }];
}

- (void)stop {
  [_timer invalidate];
  _timer = nil;
}

- (void)read:(uint64_t)frames at:(CFTimeInterval)time {
  // Nothing to say before the first frame, nor after a pause of the app.
  if (!frames || (!_readings.empty() && time - _readings.back().first > 3)) _readings.clear();
  if (!frames) return;
  _readings.emplace_back(time, frames);
  while (_readings.size() > 3) _readings.pop_front();
  const auto& [start, first] = _readings.front();
  if (time <= start) return;
  const int rate = int(double(frames - first) / (time - start) + 0.5);
  _number.text = [NSString stringWithFormat:@"%d", rate];
  UIColor* color = Color(rate >= _target * 0.92 ? 0xB6F23E : rate >= _target * 0.6 ? 0xFFC247 : 0xFF5A4F);
  _dot.backgroundColor = color;
  _dot.layer.shadowColor = color.CGColor;
  self.hidden = NO;
}
@end
