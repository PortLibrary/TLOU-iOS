#import "port_settings.h"

#import <GameController/GameController.h>

#include <algorithm>
#include <cstdlib>
#include <span>
#include <string>

namespace port_settings {

NSString* const kTouchChanged = @"TouchChanged";

namespace {

NSString* const kTouchOpacity = @"TouchOpacity";
NSString* const kTouchSize = @"TouchSize";
NSString* const kTapToAim = @"TapToAim";

struct Choice {
  const char* title;
  const char* value;
};
struct Option {
  const char* title;
  const char* detail;
  const char* variable;  // the engine's environment variable
  std::span<const Choice> choices;
  int initial;
};

constexpr Choice kMode[] = {{"PS4", "0"}, {"PS4 Pro", "1"}};
constexpr Choice kUpscaling[] = {{"Off", "off"}, {"MetalFX", "metalfx"}};
constexpr Choice kLanguage[] = {{"English", "1"}, {"Español", "20"}, {"Français", "22"}, {"Português", "17"}};
constexpr Choice kSwitch[] = {{"Off", "0"}, {"On", "1"}};

constexpr Option kGraphics[] = {
    {"Console mode", "PS4 Pro asks the game for a sharper picture and is much heavier.", "PS4_NEO_MODE", kMode, 0},
    {"Upscaling", "MetalFX makes the picture sharper on the display.", "PS4_UPSCALE", kUpscaling, 1},
    {"Performance HUD", "Frame rate, GPU time and memory.", "MTL_HUD_ENABLED", kSwitch, 0},
    {"Game language", "Used when your copy includes that language.", "PS4_LANG", kLanguage, 0},
};
constexpr Option kVibration = {"Vibration", "", "PS4_VIBRATION", kSwitch, 1};

NSUserDefaults* Defaults() { return NSUserDefaults.standardUserDefaults; }
NSString* Key(const Option& option) { return [@"Port." stringByAppendingString:@(option.variable)]; }

int Selected(const Option& option) {
  if (NSString* stored = [Defaults() stringForKey:Key(option)]) {
    for (size_t i = 0; i < option.choices.size(); ++i) {
      if ([stored isEqualToString:@(option.choices[i].value)]) return int(i);
    }
  }
  return option.initial;
}

UIView* OptionRow(const Option& option) {
  const Option* saved = &option;
  if (option.choices.data() == kSwitch) {
    UISwitch* toggle = [UISwitch new];
    toggle.on = Selected(option) == 1;
    [toggle addAction:[UIAction actionWithHandler:^(UIAction* action) {
      [Defaults() setObject:((UISwitch*)action.sender).isOn ? @"1" : @"0" forKey:Key(*saved)];
    }] forControlEvents:UIControlEventValueChanged];
    return Row(@(option.title), @(option.detail), toggle);
  }
  NSMutableArray<NSString*>* titles = [NSMutableArray array];
  for (const Choice& choice : option.choices) [titles addObject:@(choice.title)];
  UISegmentedControl* control = [[UISegmentedControl alloc] initWithItems:titles];
  control.selectedSegmentIndex = Selected(option);
  [control addAction:[UIAction actionWithHandler:^(UIAction* action) {
    const NSInteger index = ((UISegmentedControl*)action.sender).selectedSegmentIndex;
    if (index >= 0 && size_t(index) < saved->choices.size()) {
      [Defaults() setObject:@(saved->choices[size_t(index)].value) forKey:Key(*saved)];
    }
  }] forControlEvents:UIControlEventValueChanged];
  return Row(@(option.title), @(option.detail), control);
}

double Saved(NSString* key, double initial, double low, double high) {
  return [Defaults() objectForKey:key] ? std::clamp([Defaults() doubleForKey:key], low, high) : initial;
}

void TouchChanged() { [NSNotificationCenter.defaultCenter postNotificationName:kTouchChanged object:nil]; }

UIView* SliderRow(NSString* title, NSString* key, double value, float low, float high) {
  UISlider* slider = [UISlider new];
  slider.minimumValue = low;
  slider.maximumValue = high;
  slider.value = float(value);
  [slider.widthAnchor constraintEqualToConstant:220].active = YES;
  [slider addAction:[UIAction actionWithHandler:^(UIAction* action) {
    [Defaults() setFloat:((UISlider*)action.sender).value forKey:key];
    TouchChanged();
  }] forControlEvents:UIControlEventValueChanged];
  return Row(title, nil, slider);
}

void Set(const Option& option) { setenv(option.variable, option.choices[size_t(Selected(option))].value, 1); }

}  // namespace

double TouchOpacity() { return Saved(kTouchOpacity, 0.9, 0.3, 1.0); }
double TouchSize() { return Saved(kTouchSize, 1.0, 0.8, 1.15); }
bool TapToAim() { return [Defaults() boolForKey:kTapToAim]; }

void Apply() {
  for (const Option& option : kGraphics) Set(option);
  Set(kVibration);
}

UIView* Row(NSString* title, NSString* detail, UIView* control) {
  UILabel* name = [UILabel new];
  name.text = title;
  name.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
  name.textColor = UIColor.labelColor;
  name.numberOfLines = 0;
  UIStackView* words = [[UIStackView alloc] initWithArrangedSubviews:@[ name ]];
  words.axis = UILayoutConstraintAxisVertical;
  words.spacing = 2;
  if (detail.length) {
    UILabel* more = [UILabel new];
    more.text = detail;
    more.font = [UIFont preferredFontForTextStyle:UIFontTextStyleCaption1];
    more.textColor = UIColor.secondaryLabelColor;
    more.numberOfLines = 0;
    [words addArrangedSubview:more];
  }
  UIStackView* row = [[UIStackView alloc] initWithArrangedSubviews:control ? @[ words, control ] : @[ words ]];
  row.spacing = 16;
  row.alignment = UIStackViewAlignmentCenter;
  [row.heightAnchor constraintGreaterThanOrEqualToConstant:52].active = YES;
  if (control) {
    [control setContentCompressionResistancePriority:UILayoutPriorityRequired
                                             forAxis:UILayoutConstraintAxisHorizontal];
    [control setContentHuggingPriority:UILayoutPriorityRequired
                               forAxis:UILayoutConstraintAxisHorizontal];
    control.accessibilityLabel = title;
  }
  return row;
}

UIView* Note(NSString* text) {
  UILabel* label = [UILabel new];
  label.text = text;
  label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleFootnote];
  label.textColor = UIColor.secondaryLabelColor;
  label.numberOfLines = 0;
  return label;
}

NSArray<UIView*>* GraphicsRows() {
  NSMutableArray<UIView*>* rows = [NSMutableArray array];
  for (const Option& option : kGraphics) [rows addObject:OptionRow(option)];
  return rows;
}

NSArray<UIView*>* ControllerRows() {
  GCController* pad = GCController.controllers.firstObject;
  UILabel* state = [UILabel new];
  state.text = pad ? @"Connected" : @"Not connected";
  state.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
  state.textColor = UIColor.secondaryLabelColor;
  UISegmentedControl* aim = [[UISegmentedControl alloc] initWithItems:@[ @"Hold", @"Tap" ]];
  aim.selectedSegmentIndex = TapToAim() ? 1 : 0;
  [aim addAction:[UIAction actionWithHandler:^(UIAction* action) {
    [Defaults() setBool:((UISegmentedControl*)action.sender).selectedSegmentIndex == 1 forKey:kTapToAim];
    TouchChanged();
  }] forControlEvents:UIControlEventValueChanged];
  return @[ Row(pad ? (pad.vendorName ?: @"Controller") : @"Controller",
                pad ? nil : @"Pair a PlayStation, Xbox or MFi controller in iPhone Settings, Bluetooth.", state),
            OptionRow(kVibration), Row(@"Aim button (L2)", @"Tap keeps aiming until you tap L2 again.", aim),
            SliderRow(@"Touch button size", kTouchSize, TouchSize(), 0.8f, 1.15f),
            SliderRow(@"Touch button opacity", kTouchOpacity, TouchOpacity(), 0.3f, 1.0f) ];
}

}  // namespace port_settings
