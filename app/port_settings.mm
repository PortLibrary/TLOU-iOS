#import "port_settings.h"

#import <GameController/GameController.h>

#include <algorithm>
#include <cstdlib>
#include <span>
#include <string>

@implementation LauncherButton
- (BOOL)accessibilityActivate {
  if (!self.enabled) {
    return NO;
  }
  [self sendActionsForControlEvents:UIControlEventTouchUpInside];
  return YES;
}
@end

namespace port_settings {

NSString* const kTouchChanged = @"TouchChanged";

namespace {

NSString* const kTouchOpacity = @"TouchOpacity";
NSString* const kTouchSize = @"TouchSize";
NSString* const kTapToAim = @"TapToAim";
NSString* const kHideTouch = @"HideTouchWhenIdle";

struct Choice {
  const char* title;
  const char* value;
};
struct Option {
  const char* title;
  const char* detail;
  // The engine's environment variables, separated by spaces. A choice has one value for each;
  // "-" leaves that variable unset, which is the engine's own default.
  const char* variable;
  std::span<const Choice> choices;
  int initial;
};

constexpr Choice kMode[] = {{"PS4", "0"}, {"PS4 Pro", "1"}};
constexpr Choice kUpscaling[] = {{"Off", "off"}, {"MetalFX", "metalfx"}};
constexpr Choice kLanguage[] = {{"English", "1"}, {"Español", "20"}, {"Français", "22"}, {"Português", "17"}};
constexpr Choice kSwitch[] = {{"Off", "0"}, {"On", "1"}};
constexpr Choice kFrameRate[] = {{"30 FPS", "30"}, {"60 FPS", "60"}};
constexpr Choice kResolution[] = {{"540p", "1"}, {"1080p", "0"}};
constexpr Choice kFiltering[] = {{"Off", "1"}, {"4×", "4"}, {"Game", "-"}};
constexpr Choice kTextures[] = {{"Half", "1"}, {"Full", "0"}};
constexpr Choice kMemory[] = {{"Save", "320 2500"}, {"Normal", "- -"}};

constexpr const char* kFPS = "TLOU_FPS";  // drawn by the app
constexpr Option kGraphics[] = {
    {"Frame rate", "30 FPS halves the work each second and keeps the device cooler.", "PS4_FPS_LIMIT", kFrameRate, 1},
    {"Resolution", "540p draws a quarter of the pixels: much lighter, softer, and still experimental.",
     "PS4_GNM_HALF_TARGETS", kResolution, 1},
    {"Upscaling", "MetalFX makes the picture sharper on the display. Off is lighter.", "PS4_UPSCALE", kUpscaling, 1},
    {"Texture filtering", "Sharper floors and walls at an angle. Off is lighter.", "PS4_MAX_ANISO", kFiltering, 2},
    {"Texture size", "Half uses about a quarter of the memory for large textures and looks a little softer.",
     "PS4_GNM_TEX_DROP_MIPS", kTextures, 1},
    {"Graphics memory", "Save keeps fewer textures loaded, for devices with little RAM.",
     "PS4_GNM_TEX_CACHE_MB PS4_GNM_GPU_BUDGET_MB", kMemory, 1},
    {"Console mode", "PS4 Pro asks the game for a sharper picture and is much heavier.", "PS4_NEO_MODE", kMode, 0},
    {"FPS counter", "A small frame rate in the corner.", kFPS, kSwitch, 0},
    {"Game language", "Used when your copy includes that language.", "PS4_LANG", kLanguage, 0},
};
// The first options of kGraphics, in order: the choice each preset takes. All use PS4 mode.
constexpr int kPresetOptions = 7;
constexpr const char* kPresetNames[] = {"Low", "Balanced", "High"};
constexpr int kPresets[][kPresetOptions] = {{0, 0, 0, 0, 0, 0, 0}, {1, 1, 0, 1, 0, 0, 0}, {1, 1, 1, 2, 1, 1, 0}};
constexpr Option kVibration = {"Vibration", "", "PS4_VIBRATION", kSwitch, 1};

NSUserDefaults* Defaults() { return NSUserDefaults.standardUserDefaults; }
NSString* Key(const Option& option) { return [@"Port." stringByAppendingString:@(option.variable)]; }

int Selected(const Option& option) {
  if (NSString* stored = [Defaults() stringForKey:Key(option)]) {
    for (size_t i = 0; i < option.choices.size(); ++i) {
      if ([stored isEqualToString:@(option.choices[i].value)]) return int(i);
    }
  }
  // The large performance display of versions before 0.7.3.
  if (option.variable == kFPS) return [Defaults() boolForKey:@"Port.MTL_HUD_ENABLED"] ? 1 : 0;
  // Not chosen yet: the graphics options start at the preset for this device.
  for (int i = 0; i < kPresetOptions; ++i) {
    if (&option == &kGraphics[i]) return kPresets[RecommendedPreset()][i];
  }
  return option.initial;
}

void Store(const Option& option, size_t choice) {
  if (choice < option.choices.size()) [Defaults() setObject:@(option.choices[choice].value) forKey:Key(option)];
}

UIView* OptionRow(const Option& option, void (^changed)(void) = nil, UISegmentedControl** made = nullptr) {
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
    if (index >= 0) Store(*saved, size_t(index));
    if (changed) changed();
  }] forControlEvents:UIControlEventValueChanged];
  if (made) *made = control;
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

void Set(const Option& option) {
  NSArray<NSString*>* names = [@(option.variable) componentsSeparatedByString:@" "];
  NSArray<NSString*>* values = [@(option.choices[size_t(Selected(option))].value) componentsSeparatedByString:@" "];
  for (NSUInteger i = 0; i < names.count && i < values.count; ++i) {
    if ([values[i] isEqual:@"-"]) {
      unsetenv(names[i].UTF8String);
    } else {
      setenv(names[i].UTF8String, values[i].UTF8String, 1);
    }
  }
}

int Env(const char* name, int initial) {
  const char* value = getenv(name);
  return value ? atoi(value) : initial;
}

}  // namespace

double TouchOpacity() { return Saved(kTouchOpacity, 0.9, 0.3, 1.0); }
double TouchSize() { return Saved(kTouchSize, 1.0, 0.8, 1.15); }
bool HideTouchWhenIdle() { return ![Defaults() objectForKey:kHideTouch] || [Defaults() boolForKey:kHideTouch]; }
bool TapToAim() { return [Defaults() boolForKey:kTapToAim]; }

int RecommendedPreset() {
  // iOS reports a little less than the installed memory: up to 8 GB (iPhone 15 Pro), 12 GB (iPhone 17 Pro),
  // more (iPad Pro, Mac).
  const double gb = double(NSProcessInfo.processInfo.physicalMemory) / double(1ull << 30);
  return gb < 10 ? 0 : gb < 14 ? 1 : 2;
}

int GraphicsPreset() {
  for (int preset = 0; preset < 3; ++preset) {
    int same = 0;
    while (same < kPresetOptions && Selected(kGraphics[same]) == kPresets[preset][same]) ++same;
    if (same == kPresetOptions) return preset;
  }
  return -1;
}

void SetGraphicsPreset(int preset) {
  if (preset < 0 || preset > 2) return;
  for (int i = 0; i < kPresetOptions; ++i) Store(kGraphics[i], size_t(kPresets[preset][i]));
}

bool ShowFPS() { return Env(kFPS, 0) != 0; }
int FrameRate() { return Env("PS4_FPS_LIMIT", 60); }

void Apply() {
  for (const Option& option : kGraphics) Set(option);
  Set(kVibration);
  setenv("MTL_HUD_ENABLED", "0", 1);  // the large display of Metal and of the engine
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
  UISegmentedControl* preset = [[UISegmentedControl alloc]
      initWithItems:@[ @(kPresetNames[0]), @(kPresetNames[1]), @(kPresetNames[2]) ]];
  preset.accessibilityIdentifier = @"graphics.preset";
  preset.selectedSegmentIndex = GraphicsPreset();  // none is selected for a mix of your own
  // Weak, as every control holds the block that updates the others.
  NSPointerArray* controls = [NSPointerArray weakObjectsPointerArray];
  __weak UISegmentedControl* weakPreset = preset;
  [preset addAction:[UIAction actionWithHandler:^(UIAction* action) {
    SetGraphicsPreset(int(((UISegmentedControl*)action.sender).selectedSegmentIndex));
    for (NSUInteger i = 0; i < controls.count; ++i) {
      ((__bridge UISegmentedControl*)[controls pointerAtIndex:i]).selectedSegmentIndex = Selected(kGraphics[i]);
    }
  }] forControlEvents:UIControlEventValueChanged];
  [rows addObject:Row(@"Quality", [NSString stringWithFormat:@"Low is for older or hot devices. Suggested for this one: %s.",
                                   kPresetNames[RecommendedPreset()]], preset)];
  for (int i = 0; i < int(std::size(kGraphics)); ++i) {
    UISegmentedControl* made = nil;
    [rows addObject:OptionRow(kGraphics[i], ^{ weakPreset.selectedSegmentIndex = GraphicsPreset(); }, &made)];
    if (i < kPresetOptions) [controls addPointer:(__bridge void*)made];
  }
  [rows addObject:Note(@"If the picture looks wrong at 540p, choose 1080p. Changes apply the next time you press PLAY.")];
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
  UISwitch* hide = [UISwitch new];
  hide.on = HideTouchWhenIdle();
  hide.accessibilityIdentifier = @"touch.hide";
  [hide addAction:[UIAction actionWithHandler:^(UIAction* action) {
    [Defaults() setBool:((UISwitch*)action.sender).isOn forKey:kHideTouch];
    TouchChanged();
  }] forControlEvents:UIControlEventValueChanged];
  return @[ Row(pad ? (pad.vendorName ?: @"Controller") : @"Controller",
                pad ? nil : @"Pair a PlayStation, Xbox or MFi controller in iPhone Settings, Bluetooth.", state),
            OptionRow(kVibration), Row(@"Aim button (L2)", @"Tap keeps aiming until you tap L2 again.", aim),
            Row(@"Hide touch buttons", @"After 5 seconds without a touch. Touch the screen to bring them back.", hide),
            SliderRow(@"Touch button size", kTouchSize, TouchSize(), 0.8f, 1.15f),
            SliderRow(@"Touch button opacity", kTouchOpacity, TouchOpacity(), 0.3f, 1.0f) ];
}

}  // namespace port_settings
