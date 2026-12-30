#import "jit_screen.h"

#import "local.h"
#import "port_settings.h"

namespace loopback_app {
namespace {
NSString* const kWorked = @"Port.LoopbackWorked";
void OpenLink(NSString* link) {
  [UIApplication.sharedApplication openURL:[NSURL URLWithString:link] options:@{} completionHandler:nil];
}
void AddProfile() {
  // Clash Mi opens with the profile filled in; the user taps Add.
  OpenLink(@"clashmi://install-config?url=https%3A%2F%2Fapplejr.net%2Fsideload%2Fdownloads%2Floopback.yaml&name=AppleJr%20Loopback");
}
}  // namespace
bool Installed() { return [UIApplication.sharedApplication canOpenURL:[NSURL URLWithString:@"clashmi://connect"]]; }
bool Used() { return [NSUserDefaults.standardUserDefaults boolForKey:kWorked]; }
void NoteWorked() {
  if (!Used()) [NSUserDefaults.standardUserDefaults setBool:YES forKey:kWorked];
}
void Open() {
  if (!Installed()) OpenLink(@"https://apps.apple.com/app/id6744321968");
  else if (!Used()) AddProfile();
  else OpenLink(@"clashmi://connect");
}
NSString* OpenTitle(bool installed, bool used) {
  return !installed ? Local(@"Get Clash Mi", @"Unduh Clash Mi") : !used ? Local(@"Add Profile", @"Tambah Profil") : Local(@"Connect", @"Sambungkan");
}
}  // namespace loopback_app

@implementation JITPanel {
  NSTimer* _timer;
  NSString* _shown;
  jit::Loopback _loopback;
  BOOL _looking;
  BOOL _checking;
  NSString* _result;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.axis = UILayoutConstraintAxisVertical;
    self.spacing = 6;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh) name:kPairingChanged object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(look) name:UIApplicationDidBecomeActiveNotification object:nil];
  }
  return self;
}

- (void)didMoveToWindow {
  [super didMoveToWindow];
  [_timer invalidate];
  _timer = nil;
  if (!self.window) return;
  [self refresh];
  [self look];
  __weak JITPanel* panel = self;
  _timer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer*) { [panel look]; }];
}

// Whether the loopback is connected, without holding up the screen.
- (void)look {
  if (_looking || !self.window || jit::GetSupport() != jit::Support::kBuiltIn) return;
  _looking = YES;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    const jit::Loopback found = jit::CheckLoopback();
    dispatch_async(dispatch_get_main_queue(), ^{
      self->_looking = NO;
      self->_loopback = found;
      if (found == jit::Loopback::kConnected) loopback_app::NoteWorked();
      [self refresh];
    });
  });
}

- (void)refresh {
  DevicePairing* pairing = DevicePairing.shared;
  [self show:JITState{
    .support = jit::GetSupport(), .paired = jit::Pairing() != nil, .phase = pairing.phase, .code = pairing.code,
    .message = pairing.message, .hurry = bool(pairing.hurry), .loopback = _loopback, .clash = loopback_app::Installed(),
    .profile = loopback_app::Used(), .checking = bool(_checking), .result = _result,
  }];
}

- (void)check {
  _checking = YES;
  _result = nil;
  [self refresh];
  jit::AskHelper(false, ^(NSString* problem) {
    self->_checking = NO;
    self->_result = problem ?: @"";
    [self refresh];
  });
}

- (UIButton*)button:(NSString*)title enabled:(BOOL)enabled action:(void (^)(void))action {
  UIButton* button = [LauncherButton buttonWithType:UIButtonTypeSystem];
  [button setTitle:title forState:UIControlStateNormal];
  button.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
  button.enabled = enabled;
  [button.heightAnchor constraintGreaterThanOrEqualToConstant:44].active = YES;
  [button addAction:[UIAction actionWithHandler:^(UIAction*) { action(); }] forControlEvents:UIControlEventTouchUpInside];
  return button;
}

// A row whose button keeps its own name for VoiceOver, with its place in the panel for the tests.
- (void)add:(NSString*)title detail:(NSString*)detail button:(UIButton*)button name:(NSString*)name {
  [self addArrangedSubview:port_settings::Row(title, detail, button)];
  button.accessibilityLabel = button.currentTitle;
  button.accessibilityIdentifier = name;
}

- (void)show:(const JITState&)s {
  // Rebuilding under a finger or under VoiceOver would lose the button.
  NSString* now = [NSString stringWithFormat:@"%d %d %d %@ %@ %d %d %d %d %d %@", int(s.support), s.paired, int(s.phase), s.code,
      s.message, s.hurry, int(s.loopback), s.clash, s.profile, s.checking, s.result];
  if ([now isEqual:_shown]) return;
  _shown = now;
  for (UIView* view in self.arrangedSubviews) [view removeFromSuperview];

  if (s.support != jit::Support::kBuiltIn) {
    NSString* why = nil;
    switch (s.support) {
      case jit::Support::kMac: why = Local(@"Not needed on a Mac. PLAY works right away.", @"Tidak diperlukan di Mac. PLAY langsung bisa dipakai."); break;
      case jit::Support::kNoHelper:
        why = Local(@"Your sideloading tool removed the app extension that turns JIT on. Install the app again and keep its extensions. Until then, turn JIT on with StikDebug when the game asks.",
                    @"Aplikasi sideload Anda menghapus ekstensi yang menyalakan JIT. Pasang ulang dan pertahankan ekstensinya. Sementara itu, nyalakan JIT dengan StikDebug saat game memintanya."); break;
      case jit::Support::kSimulator: why = Local(@"Works only on a real iPhone or iPad.", @"Hanya bisa di iPhone atau iPad asli."); break;
      default: why = Local(@"The launcher can turn JIT on by itself from iOS 27. On this version, use StikDebug when the game asks.",
                           @"Launcher bisa menyalakan JIT sendiri mulai iOS 27. Di versi ini, pakai StikDebug saat game memintanya."); break;
    }
    [self addArrangedSubview:port_settings::Row(@"JIT", why, nil)];
    return;
  }

  // 1: pair, once.
  NSString* pair = Local(@"1. Pair with this device", @"1. Pasangkan dengan perangkat ini");
  NSString* where = [NSString stringWithFormat:Local(
      @"Open Settings › Privacy & Security › Developer Mode, scroll down and tap “Pair with %@”. Keep Wi-Fi on.",
      @"Buka Settings › Privacy & Security › Developer Mode, gulir ke bawah, lalu ketuk “Pair with %@”. Biarkan Wi-Fi menyala."), DevicePairing.name];
  UIButton* start = [self button:s.phase == PairingPhase::kFailed ? Local(@"Try Again", @"Coba Lagi") : s.paired ? Local(@"Pair Again", @"Pasangkan Lagi") : Local(@"Pair", @"Pasangkan")
      enabled:YES action:^{ self->_result = nil; [DevicePairing.shared start]; }];
  UIButton* cancel = [self button:Local(@"Cancel", @"Batal") enabled:YES action:^{ [DevicePairing.shared cancel]; }];
  switch (s.phase) {
    case PairingPhase::kWaiting: {
      NSMutableString* text = [NSMutableString stringWithString:where];
      if (s.hurry) [text appendString:Local(@" iOS lets the app wait only about 30 seconds there, so go straight away.", @" iOS hanya memberi waktu sekitar 30 detik di sana, jadi langsung saja.")];
      if (s.message) [text insertString:[s.message stringByAppendingString:@"\n"] atIndex:0];
      [self add:pair detail:text button:cancel name:@"jit.cancel"];
      break;
    }
    case PairingPhase::kCode: {
      [self add:pair detail:Local(@"Type this code in Settings. It is also in the notification.", @"Ketik kode ini di Settings. Kodenya juga ada di notifikasi.") button:cancel name:@"jit.cancel"];
      UILabel* code = [UILabel new];
      code.text = s.code;
      code.font = [UIFont monospacedSystemFontOfSize:44 weight:UIFontWeightBold];
      code.textAlignment = NSTextAlignmentCenter;
      code.textColor = self.tintColor;
      code.accessibilityIdentifier = @"jit.code";
      NSMutableArray* digits = [NSMutableArray array];  // read one by one
      for (NSUInteger i = 0; i < s.code.length; ++i) [digits addObject:[s.code substringWithRange:NSMakeRange(i, 1)]];
      code.accessibilityLabel = [digits componentsJoinedByString:@" "];
      [self addArrangedSubview:code];
      break;
    }
    case PairingPhase::kFailed: [self add:pair detail:s.message button:start name:@"jit.pair"]; break;
    default:
      [self add:pair detail:s.paired ? Local(@"✓ Paired. This is needed only once.", @"✓ Sudah dipasangkan. Cukup sekali saja.")
                                     : Local(@"Done once, without a computer. You get a code to type in Settings.", @"Cukup sekali, tanpa komputer. Anda akan mendapat kode untuk diketik di Settings.")
         button:start name:@"jit.pair"];
  }

  // 2: the loopback.
  const bool connected = s.loopback == jit::Loopback::kConnected;
  NSString* detail = nil;
  if (connected) detail = Local(@"✓ Connected. It is needed only while JIT turns on.", @"✓ Tersambung. Hanya diperlukan saat JIT dinyalakan.");
  else if (s.loopback == jit::Loopback::kOtherVPN) detail = Local(@"Another VPN is on. Turn it off and connect AppleJr Loopback in Clash Mi.", @"VPN lain sedang aktif. Matikan, lalu sambungkan AppleJr Loopback di Clash Mi.");
  else if (s.loopback == jit::Loopback::kNoAnswer) detail = Local(@"The VPN does not lead back to this device. Choose AppleJr Loopback in Clash Mi and turn on Wi-Fi.", @"VPN tidak mengarah kembali ke perangkat ini. Pilih AppleJr Loopback di Clash Mi dan nyalakan Wi-Fi.");
  else if (!s.clash) detail = Local(@"A free VPN app. iOS lets the launcher reach this device's own JIT service only through it.", @"Aplikasi VPN gratis. Hanya lewat itu iOS mengizinkan launcher menjangkau layanan JIT di perangkat ini.");
  else if (!s.profile) detail = Local(@"Add the AppleJr Loopback profile, then connect it in Clash Mi.", @"Tambahkan profil AppleJr Loopback, lalu sambungkan di Clash Mi.");
  else detail = Local(@"Connect AppleJr Loopback, then come back here.", @"Sambungkan AppleJr Loopback, lalu kembali ke sini.");
  NSString* open = loopback_app::OpenTitle(s.clash, s.profile);
  [self add:@"2. Clash Mi" detail:detail button:connected ? nil : [self button:open enabled:YES action:^{ loopback_app::Open(); }] name:@"jit.loopback"];

  // 3: try it.
  NSString* result = s.checking ? Local(@"Checking. The first time takes longer, because Apple's developer files are downloaded.", @"Memeriksa. Pertama kali lebih lama karena file developer Apple diunduh dulu.")
      : !s.result ? Local(@"Optional: checks both steps before you play.", @"Opsional: memeriksa kedua langkah sebelum bermain.")
      : s.result.length ? s.result : Local(@"✓ Ready. PLAY turns JIT on by itself.", @"✓ Siap. PLAY menyalakan JIT sendiri.");
  const bool busy = s.phase == PairingPhase::kWaiting || s.phase == PairingPhase::kCode;
  [self add:Local(@"3. Check", @"3. Periksa") detail:result
     button:[self button:Local(@"Check", @"Periksa") enabled:s.paired && connected && !s.checking && !busy action:^{ [self check]; }] name:@"jit.check"];
}
@end

@interface JITScreen : UIViewController
@end

@implementation JITScreen
- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = [UIColor colorWithRed:0x11 / 255.0 green:0x14 / 255.0 blue:0x1B / 255.0 alpha:1];
  self.view.tintColor = [UIColor colorWithRed:0xB6 / 255.0 green:0xF2 / 255.0 blue:0x3E / 255.0 alpha:1];
  self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  UILabel* title = [UILabel new];
  title.text = Local(@"Automatic JIT", @"JIT Otomatis");
  title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
  title.accessibilityTraits |= UIAccessibilityTraitHeader;
  UIButton* done = [LauncherButton buttonWithType:UIButtonTypeSystem];
  [done setTitle:Local(@"Done", @"Selesai") forState:UIControlStateNormal];
  done.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
  __weak UIViewController* screen = self;
  [done addAction:[UIAction actionWithHandler:^(UIAction*) { [screen dismissViewControllerAnimated:YES completion:nil]; }]
      forControlEvents:UIControlEventTouchUpInside];
  UIScrollView* scroll = [UIScrollView new];
  scroll.alwaysBounceVertical = YES;
  JITPanel* panel = [JITPanel new];
  [scroll addSubview:panel];
  for (UIView* view in @[ title, done, scroll, panel ]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    if (view != panel) [self.view addSubview:view];
  }
  UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [title.topAnchor constraintEqualToAnchor:safe.topAnchor constant:14],
    [title.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:22],
    [done.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
    [done.heightAnchor constraintGreaterThanOrEqualToConstant:44],
    [done.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-22],
    [scroll.topAnchor constraintEqualToAnchor:done.bottomAnchor constant:4],
    [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:22],
    [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-22],
    [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    [panel.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
    [panel.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-22],
    [panel.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor],
    [panel.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor],
    [panel.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor],
  ]];
}
@end

UIViewController* MakeJITScreen() {
  JITScreen* screen = [JITScreen new];
  screen.modalPresentationStyle = UIModalPresentationPageSheet;
  return screen;
}
