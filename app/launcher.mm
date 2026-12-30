#import "launcher.h"

#import <GameController/GameController.h>
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#include <array>
#include <initializer_list>

#import "checks.h"
#import "game_folder.h"
#import "jit.h"
#import "jit_screen.h"
#import "local.h"
#import "port_settings.h"
#import "touch_controls.h"

namespace {

NSString* LoadHint() {
  return Local(@"Load your extracted game and select the game folder", @"Muat game yang sudah diekstrak dan pilih folder gamenya");
}

NSString* const kSite = @"https://portlibrary.com";
NSString* const kGameName = @"The Last of Us";

UIColor* Hex(uint32_t rgb, CGFloat alpha = 1) {
  return [UIColor colorWithRed:(rgb >> 16 & 255) / 255.0 green:(rgb >> 8 & 255) / 255.0
                          blue:(rgb & 255) / 255.0 alpha:alpha];
}
UIColor* Ink() { return Hex(0x0B0D12); }
UIColor* Text() { return Hex(0xEEF1F7); }
UIColor* Muted() { return Hex(0x98A1B5); }
UIColor* Lime() { return Hex(0xB6F23E); }

UIFont* Wide(CGFloat size, UIFontWeight weight) {
  return [UIFont systemFontOfSize:size weight:weight width:UIFontWidthExpanded];
}

void OpenSite() {
  [UIApplication.sharedApplication openURL:[NSURL URLWithString:kSite] options:@{}
                         completionHandler:nil];
}

}  // namespace

// MARK: - PortLibrary mark

// The site's logo, a console on a shelf, as layers so that the intro can draw it.
@interface PortMarkView : UIView
- (void)animateIn;
@end

@implementation PortMarkView {
  CALayer* _art;
  CAShapeLayer* _screen;
  CAShapeLayer* _pad;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.isAccessibilityElement = NO;
    _art = [CALayer layer];
    _art.bounds = CGRectMake(0, 0, 256, 256);
    [self.layer addSublayer:_art];
    [self add:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 256, 256) cornerRadius:58]
         fill:Lime()];
    [self add:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(97, 34, 62, 16) cornerRadius:4]
         fill:Hex(0x0B0D12, 0.5)];
    [self add:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(76, 58, 104, 30) cornerRadius:7]
         fill:Hex(0x0B0D12, 0.72)];
    [self add:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(67, 115, 123, 78) cornerRadius:3]
         fill:Ink()];
    _screen = [self add:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(52, 101, 152, 97)
                                                   cornerRadius:9]
                   fill:nil];
    _screen.strokeColor = Ink().CGColor;
    _screen.lineWidth = 8;
    [self add:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(29, 201, 198, 13) cornerRadius:5]
         fill:Ink()];

    UIBezierPath* pad = [UIBezierPath bezierPath];
    [pad moveToPoint:CGPointMake(98, 131)];
    [pad addCurveToPoint:CGPointMake(158, 131) controlPoint1:CGPointMake(108, 127)
           controlPoint2:CGPointMake(148, 127)];
    [pad addCurveToPoint:CGPointMake(170, 174) controlPoint1:CGPointMake(165, 137)
           controlPoint2:CGPointMake(170, 160)];
    [pad addCurveToPoint:CGPointMake(156, 180) controlPoint1:CGPointMake(170, 183)
           controlPoint2:CGPointMake(162, 186)];
    [pad addLineToPoint:CGPointMake(147, 171)];
    [pad addCurveToPoint:CGPointMake(109, 171) controlPoint1:CGPointMake(142, 166)
           controlPoint2:CGPointMake(114, 166)];
    [pad addLineToPoint:CGPointMake(100, 180)];
    [pad addCurveToPoint:CGPointMake(86, 174) controlPoint1:CGPointMake(94, 186)
           controlPoint2:CGPointMake(86, 183)];
    [pad addCurveToPoint:CGPointMake(98, 131) controlPoint1:CGPointMake(86, 160)
           controlPoint2:CGPointMake(91, 137)];
    [pad closePath];
    _pad = [CAShapeLayer layer];
    _pad.frame = _art.bounds;
    _pad.path = pad.CGPath;
    _pad.fillColor = Lime().CGColor;
    UIBezierPath* keys = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(108, 138, 6, 20) cornerRadius:2];
    [keys appendPath:[UIBezierPath bezierPathWithRoundedRect:CGRectMake(101, 145, 20, 6) cornerRadius:2]];
    [keys appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(134, 149, 11, 11)]];
    [keys appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(144, 138, 11, 11)]];
    CAShapeLayer* ink = [CAShapeLayer layer];
    ink.path = keys.CGPath;
    ink.fillColor = Ink().CGColor;
    [_pad addSublayer:ink];
    [_art addSublayer:_pad];
  }
  return self;
}

- (CAShapeLayer*)add:(UIBezierPath*)path fill:(UIColor*)fill {
  CAShapeLayer* layer = [CAShapeLayer layer];
  layer.path = path.CGPath;
  layer.fillColor = fill.CGColor;
  [_art addSublayer:layer];
  return layer;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGFloat scale = CGRectGetWidth(self.bounds) / 256;
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  _art.position = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
  _art.transform = CATransform3DMakeScale(scale, scale, 1);
  [CATransaction commit];
}

// The screen's frame draws itself, then the controller drops in.
- (void)animateIn {
  CABasicAnimation* draw = [CABasicAnimation animationWithKeyPath:@"strokeEnd"];
  draw.fromValue = @0;
  draw.toValue = @1;
  draw.duration = 0.6;
  draw.beginTime = CACurrentMediaTime() + 0.2;
  draw.fillMode = kCAFillModeBackwards;
  draw.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
  [_screen addAnimation:draw forKey:@"draw"];
  CASpringAnimation* drop = [CASpringAnimation animationWithKeyPath:@"transform.scale"];
  drop.fromValue = @0;
  drop.toValue = @1;
  drop.damping = 11;
  drop.stiffness = 190;
  drop.beginTime = CACurrentMediaTime() + 0.6;
  drop.duration = drop.settlingDuration;
  drop.fillMode = kCAFillModeBackwards;
  [_pad addAnimation:drop forKey:@"drop"];
}
@end

// MARK: - City

// A dead city at dusk with plants on its towers and drifting spores. Drawn here, no game artwork.
@interface CityView : UIView
- (void)leave;
@end

@implementation CityView {
  CAGradientLayer* _sky;
  CAGradientLayer* _sun;
  NSArray<CAShapeLayer*>* _rows;
  CAShapeLayer* _vines;
  CAEmitterLayer* _spores;
  CAGradientLayer* _fade;
}

- (instancetype)initWithFrame:(CGRect)frame {
  if ((self = [super initWithFrame:frame])) {
    self.userInteractionEnabled = NO;
    self.clipsToBounds = YES;
    _sky = [CAGradientLayer layer];
    _sky.colors = @[ (id)Hex(0x0B0D12).CGColor, (id)Hex(0x1B2422).CGColor, (id)Hex(0x4A4632).CGColor ];
    _sky.locations = @[ @0, @0.5, @0.95 ];
    [self.layer addSublayer:_sky];
    _sun = [CAGradientLayer layer];
    _sun.type = kCAGradientLayerRadial;
    _sun.colors = @[ (id)Hex(0xF0C27A, 0.75).CGColor, (id)Hex(0xD98F4E, 0.22).CGColor, (id)Hex(0xD98F4E, 0).CGColor ];
    _sun.locations = @[ @0, @0.35, @1 ];
    _sun.startPoint = CGPointMake(0.5, 0.5);
    _sun.endPoint = CGPointMake(1, 1);
    [self.layer addSublayer:_sun];
    NSMutableArray* rows = [NSMutableArray array];
    for (const uint32_t color : {0x323A33u, 0x1D2522u, 0x0E1312u}) {
      CAShapeLayer* row = [CAShapeLayer layer];
      row.fillColor = Hex(color).CGColor;
      [self.layer addSublayer:row];
      [rows addObject:row];
    }
    _rows = rows;
    _vines = [CAShapeLayer layer];
    _vines.fillColor = nil;
    _vines.strokeColor = Hex(0x5E7A3A).CGColor;
    _vines.lineWidth = 3;
    _vines.lineCap = kCALineCapRound;
    [self.layer insertSublayer:_vines above:_rows[1]];
    if (!UIAccessibilityIsReduceMotionEnabled()) {
      UIGraphicsImageRenderer* draw = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(8, 8)];
      UIImage* dot = [draw imageWithActions:^(UIGraphicsImageRendererContext*) {
        [UIColor.whiteColor setFill];
        [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(1, 1, 6, 6)] fill];
      }];
      CAEmitterCell* spore = [CAEmitterCell emitterCell];
      spore.contents = (id)dot.CGImage;
      spore.color = Hex(0xF3DDAE, 0.7).CGColor;
      spore.birthRate = 5;
      spore.lifetime = 11;
      spore.velocity = 14;
      spore.velocityRange = 10;
      spore.emissionLongitude = -M_PI_2;
      spore.emissionRange = M_PI / 2;
      spore.xAcceleration = -1.5;
      spore.scale = 0.32;
      spore.scaleRange = 0.22;
      spore.alphaSpeed = -0.06;
      _spores = [CAEmitterLayer layer];
      _spores.emitterShape = kCAEmitterLayerRectangle;
      _spores.emitterCells = @[ spore ];
      [self.layer addSublayer:_spores];
    }
    // The words stand on the left, so the picture fades out there.
    _fade = [CAGradientLayer layer];
    _fade.colors = @[ (id)Hex(0, 0).CGColor, (id)UIColor.blackColor.CGColor ];
    _fade.locations = @[ @0.58, @0.84 ];
    _fade.startPoint = CGPointMake(0, 0.5);
    _fade.endPoint = CGPointMake(1, 0.5);
    self.layer.mask = _fade;
  }
  return self;
}

// One row of buildings: x, width and height in hundredths of the view, then the lean of its roof.
- (CGPathRef)towers:(std::initializer_list<std::array<CGFloat, 4>>)list CF_RETURNS_NOT_RETAINED {
  const CGSize size = self.bounds.size;
  UIBezierPath* path = [UIBezierPath bezierPath];
  for (const auto& t : list) {
    const CGFloat x = size.width * t[0] / 100, w = size.width * t[1] / 100, top = size.height * (1 - t[2] / 100);
    const CGFloat lean = size.width * t[3] / 100;
    [path moveToPoint:CGPointMake(x, size.height + 30)];
    [path addLineToPoint:CGPointMake(x + lean, top)];
    // A broken roof line instead of a flat one.
    [path addLineToPoint:CGPointMake(x + lean + w * 0.32, top - w * 0.10)];
    [path addLineToPoint:CGPointMake(x + lean + w * 0.45, top + w * 0.16)];
    [path addLineToPoint:CGPointMake(x + lean + w * 0.70, top + w * 0.05)];
    [path addLineToPoint:CGPointMake(x + lean + w, top + w * 0.22)];
    [path addLineToPoint:CGPointMake(x + w, size.height + 30)];
    [path closePath];
  }
  return path.CGPath;
}

- (void)layoutSubviews {
  [super layoutSubviews];
  const CGSize size = self.bounds.size;
  [CATransaction begin];
  [CATransaction setDisableActions:YES];
  _sky.frame = _fade.frame = self.bounds;
  const CGFloat glow = size.height * 1.25;
  _sun.frame = CGRectMake(size.width * 0.80 - glow / 2, size.height * 0.62 - glow / 2, glow, glow);
  _rows[0].path = [self towers:{{46, 6, 44, 0}, {54, 7, 58, 0}, {63, 5, 50, 0}, {70, 8, 66, 0}, {81, 6, 54, 0}, {88, 9, 62, 0}}];
  _rows[1].path = [self towers:{{50, 8, 36, 0}, {61, 8, 72, 4}, {73, 9, 42, 0}, {85, 8, 78, -3}, {94, 9, 48, 0}}];
  _rows[2].path = [self towers:{{40, 13, 14, 0}, {55, 11, 24, 0}, {68, 12, 17, 0}, {79, 9, 30, 1}, {90, 14, 20, 0}}];
  UIBezierPath* vines = [UIBezierPath bezierPath];
  const CGFloat hang[][3] = {{65.6, 29, 30}, {67.2, 30, 18}, {69.0, 31, 40}, {71.4, 31, 24}, {82.8, 24, 22}, {84.6, 23, 42}, {87.0, 26, 28}, {75, 59, 16}, {79, 60, 22}};
  for (const auto& v : hang) {
    const CGFloat x = size.width * v[0] / 100, y = size.height * v[1] / 100, drop = size.height * v[2] / 100;
    [vines moveToPoint:CGPointMake(x, y)];
    [vines addCurveToPoint:CGPointMake(x + 3, y + drop) controlPoint1:CGPointMake(x - 9, y + drop * 0.35)
             controlPoint2:CGPointMake(x + 12, y + drop * 0.65)];
  }
  _vines.path = vines.CGPath;
  _spores.frame = self.bounds;
  _spores.emitterPosition = CGPointMake(size.width * 0.75, size.height * 0.6);
  _spores.emitterSize = CGSizeMake(size.width * 0.5, size.height * 0.8);
  [CATransaction commit];
}

// The nearer towers pass faster, as if walking into the city.
- (void)leave {
  const CGFloat grow[] = {1.04, 1.12, 1.30};
  CGFloat scale = 0;
  for (size_t i = 0; i < 3; ++i) {
    scale = grow[i];
    for (CALayer* layer in i == 1 ? @[ _rows[i], _vines ] : @[ _rows[i] ]) {
      const CGPoint c = CGPointMake(self.bounds.size.width * 0.8, self.bounds.size.height * 0.7);
      CATransform3D t = CATransform3DMakeTranslation(c.x * (1 - scale), c.y * (1 - scale), 0);
      CABasicAnimation* move = [CABasicAnimation animationWithKeyPath:@"transform"];
      move.toValue = [NSValue valueWithCATransform3D:CATransform3DScale(t, scale, scale, 1)];
      move.duration = 0.8;
      move.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseIn];
      move.fillMode = kCAFillModeForwards;
      move.removedOnCompletion = NO;
      [layer addAnimation:move forKey:@"leave"];
    }
  }
}
@end

// MARK: - Settings

enum SettingsTab : NSInteger { kGraphicsTab, kFolderTab, kJITTab, kControllerTab, kCheckTab, kAboutTab };

@interface LauncherSettings : UIViewController
@property(nonatomic) NSURL* folder;     // the game folder that was found, also one with a problem
@property(nonatomic) NSURL* documents;
@property(nonatomic) NSString* message;
@property(nonatomic) BOOL folderReady;
@property(nonatomic) BOOL hasEngine;  // this build can run games
@property(nonatomic) NSInteger firstTab;
@end

@implementation LauncherSettings {
  UIStackView* _rows;
  UIScrollView* _scroll;
  UISegmentedControl* _tabs;
  NSMutableArray<NSArray*>* _results;
  BOOL _checking;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = Hex(0x11141B);
  self.view.tintColor = Lime();
  _tabs = [[UISegmentedControl alloc] initWithItems:@[ @"Graphics", Local(@"Game folder", @"Folder game"), @"JIT", @"Controller", @"iPhone check", @"About" ]];
  _tabs.selectedSegmentIndex = _firstTab;
  _tabs.apportionsSegmentWidthsByContent = YES;
  [_tabs addTarget:self action:@selector(show) forControlEvents:UIControlEventValueChanged];
  UIButton* done = [LauncherButton buttonWithType:UIButtonTypeSystem];
  [done setTitle:@"Done" forState:UIControlStateNormal];
  done.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
  done.accessibilityIdentifier = @"settings.done";
  [done addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
  // The tabs give way on a small iPhone, not this button.
  [done setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
  [_tabs setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
  _scroll = [UIScrollView new];
  _scroll.alwaysBounceVertical = YES;
  _rows = [UIStackView new];
  _rows.axis = UILayoutConstraintAxisVertical;
  _rows.spacing = 6;
  [_scroll addSubview:_rows];
  for (UIView* view in @[ _tabs, done, _scroll, _rows ]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    if (view != _rows) {
      [self.view addSubview:view];
    }
  }
  UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [_tabs.topAnchor constraintEqualToAnchor:safe.topAnchor constant:14],
    [_tabs.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:22],
    [_tabs.widthAnchor constraintLessThanOrEqualToConstant:600],
    [done.leadingAnchor constraintGreaterThanOrEqualToAnchor:_tabs.trailingAnchor constant:16],
    [done.centerYAnchor constraintEqualToAnchor:_tabs.centerYAnchor],
    [done.heightAnchor constraintGreaterThanOrEqualToConstant:44],
    [done.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-22],
    [_scroll.topAnchor constraintEqualToAnchor:_tabs.bottomAnchor constant:10],
    [_scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:22],
    [_scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-22],
    [_scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    [_rows.topAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.topAnchor],
    [_rows.bottomAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.bottomAnchor constant:-22],
    [_rows.leadingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.leadingAnchor],
    // Room for the switches' own shadow, which the scroll view would cut off.
    [_rows.trailingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.trailingAnchor constant:-8],
    [_rows.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-8],
  ]];
  for (NSNotificationName name in @[ GCControllerDidConnectNotification,
                                     GCControllerDidDisconnectNotification ]) {
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(show) name:name object:nil];
  }
  [self show];
}

// MARK: Game folder

- (UIView*)valueRow:(NSString*)name detail:(NSString*)detail value:(NSString*)text good:(BOOL)good {
  UILabel* value = [UILabel new];
  value.text = text;
  value.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
  value.textColor = good ? Lime() : UIColor.systemOrangeColor;
  UIView* row = port_settings::Row(name, detail, value);
  value.accessibilityLabel = text;
  return row;
}

// The game codes this launcher takes.
- (UIView*)releasesRow {
  NSMutableArray<NSString*>* lines = [NSMutableArray array];
  for (NSArray<NSString*>* release in GameReleases()) [lines addObject:[release componentsJoinedByString:@"  ·  "]];
  UIView* row = port_settings::Row(Local(@"Supported game codes (version 1.00)", @"Kode game yang didukung (versi 1.00)"),
                                   [lines componentsJoinedByString:@"\n"], nil);
  row.accessibilityIdentifier = @"game.codes";
  return row;
}

// Which folder is loaded, what it holds, and what PLAY is waiting for.
- (NSArray<UIView*>*)folderRows {
  if (!_folder) {
    return @[ port_settings::Row(Local(@"No game folder loaded", @"Belum ada folder game"),
        Local(@"Tap Select Folder on the first screen. Any folder that holds the game will do.",
              @"Ketuk Pilih Folder di layar awal. Folder mana saja yang berisi game bisa dipilih."), nil), [self releasesRow] ];
  }
  NSArray<NSArray*>* files = GameFiles(_folder);
  NSUInteger found = 0;
  for (NSArray* file in files) found += [file[1] unsignedLongLongValue] > 0;
  NSMutableArray<UIView*>* rows = [NSMutableArray array];
  [rows addObject:[self valueRow:_folder.lastPathComponent detail:FolderPlace(_folder, _documents)
      value:_folderReady ? Local(@"Loaded", @"Dimuat") : Local(@"Not loaded", @"Belum dimuat") good:_folderReady]];
  [rows addObject:port_settings::Row(Local(@"Result", @"Hasil"), _message, nil)];
  [rows addObject:[self releasesRow]];
  [rows addObject:[self valueRow:@"PLAY"
      detail:!_hasEngine ? Local(@"This build has no game engine: it is for the simulator. A different folder does not change this.",
                                 @"Versi ini tidak berisi mesin game: hanya untuk simulator. Mengganti folder tidak mengubah hal ini.")
          : _folderReady ? nil : Local(@"Waiting for a complete game folder.", @"Menunggu folder game yang lengkap.")
      value:_hasEngine && _folderReady ? Local(@"On", @"Aktif") : Local(@"Off", @"Tidak aktif") good:_hasEngine && _folderReady]];
  [rows addObject:[self valueRow:Local(@"Files the game needs", @"File yang dibutuhkan game") detail:nil
      value:[NSString stringWithFormat:Local(@"%lu of %lu found", @"%lu dari %lu ada"), (unsigned long)found, (unsigned long)files.count]
      good:found == files.count]];
  for (NSArray* file in files) {
    const unsigned long long size = [file[1] unsignedLongLongValue];
    [rows addObject:[self valueRow:file[0] detail:nil
        value:size ? [NSByteCountFormatter stringFromByteCount:(long long)size countStyle:NSByteCountFormatterCountStyleFile]
                   : Local(@"Missing", @"Tidak ada") good:size > 0]];
  }
  return rows;
}

// MARK: iPhone check

- (NSArray<UIView*>*)checkRows {
  UIButton* run = [LauncherButton buttonWithType:UIButtonTypeSystem];
  [run setTitle:_checking ? @"Checking" : @"Run" forState:UIControlStateNormal];
  run.enabled = !_checking;
  [run addTarget:self action:@selector(runCheck) forControlEvents:UIControlEventTouchUpInside];
  NSMutableArray<UIView*>* rows = [NSMutableArray arrayWithObject:
      port_settings::Row(@"Can this iPhone hold the game?", @"Measures memory and graphics support. Close other apps first.", run)];
  run.accessibilityLabel = _checking ? @"Checking" : @"Run check";
  NSString* before = PreviousRunNote();
  if (before && !_checking) {
    [rows addObject:port_settings::Row(@"Previous run", before, nil)];
  }
  for (NSArray* result in _results) {
    [rows addObject:[self resultRow:result]];
  }
  if (_results.count && !_checking) {
    UIButton* share = [LauncherButton buttonWithType:UIButtonTypeSystem];
    [share setTitle:@"Share" forState:UIControlStateNormal];
    [share addTarget:self action:@selector(shareCheck:) forControlEvents:UIControlEventTouchUpInside];
    [rows addObject:port_settings::Row(@"Report", @"Sends the results above as text.", share)];
    share.accessibilityLabel = @"Share report";
  }
  return rows;
}

- (UIView*)resultRow:(NSArray*)result {
  UILabel* value = [UILabel new];
  value.text = result[1];
  value.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
  const int state = [result[2] intValue];
  value.textColor = state > 0 ? Lime() : state < 0 ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
  UIView* row = port_settings::Row(result[0], nil, value);
  value.accessibilityLabel = result[1];  // the row's name is read before it
  return row;
}

- (void)runCheck {
  _results = [NSMutableArray array];
  _checking = YES;
  [self show];
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    RunChecks(^(NSString* name, NSString* value, int state) {
      dispatch_sync(dispatch_get_main_queue(), ^{
        NSArray* result = @[ name, value, @(state) ];
        [self->_results addObject:result];
        if (self->_tabs.selectedSegmentIndex == kCheckTab) {
          [self->_rows addArrangedSubview:[self resultRow:result]];
        }
      });
    });
    dispatch_async(dispatch_get_main_queue(), ^{
      self->_checking = NO;
      if (self->_tabs.selectedSegmentIndex == kCheckTab) {
        [self show];
      }
    });
  });
}

- (void)shareCheck:(UIButton*)sender {
  NSMutableString* text = [NSMutableString stringWithString:@"The Last of Us iPhone check\n"];
  for (NSArray* result in _results) {
    [text appendFormat:@"%@: %@\n", result[0], result[1]];
  }
  UIActivityViewController* sheet = [[UIActivityViewController alloc] initWithActivityItems:@[ text ]
                                                                      applicationActivities:nil];
  sheet.popoverPresentationController.sourceView = sender;
  [self presentViewController:sheet animated:YES completion:nil];
}

- (void)tryTouch {
  [self presentViewController:MakeTouchTest() animated:YES completion:nil];
}

- (void)close {
  [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)show {
  for (UIView* row in _rows.arrangedSubviews) {
    [row removeFromSuperview];
  }
  NSArray<UIView*>* rows = nil;
  if (_tabs.selectedSegmentIndex == kGraphicsTab) {
    rows = port_settings::GraphicsRows();
  } else if (_tabs.selectedSegmentIndex == kFolderTab) {
    rows = [self folderRows];
  } else if (_tabs.selectedSegmentIndex == kJITTab) {
    rows = @[ [JITPanel new] ];
  } else if (_tabs.selectedSegmentIndex == kControllerTab) {
    UIButton* open = [LauncherButton buttonWithType:UIButtonTypeSystem];
    [open setTitle:@"Open" forState:UIControlStateNormal];
    [open addTarget:self action:@selector(tryTouch) forControlEvents:UIControlEventTouchUpInside];
    rows = [@[ port_settings::Row(@"Touch controls", @"Try the buttons on the screen and move them where you like.", open) ]
        arrayByAddingObjectsFromArray:port_settings::ControllerRows()];
  } else if (_tabs.selectedSegmentIndex == kCheckTab) {
    rows = [self checkRows];
  } else {
    UIButton* visit = [LauncherButton buttonWithType:UIButtonTypeSystem];
    [visit setTitle:@"Open" forState:UIControlStateNormal];
    [visit addAction:[UIAction actionWithHandler:^(UIAction*) { OpenSite(); }]
        forControlEvents:UIControlEventTouchUpInside];
    rows = @[
      port_settings::Row(@"PortLibrary.com", @"Download more iPhone and iPad ports.", visit),
      port_settings::Note(Local(@"Choose any folder that holds the game. The launcher finds eboot.bin, data.psarc and the build, sce_module and sce_sys folders by itself, uses them where they are without copying, and remembers the folder.",
                                @"Pilih folder mana saja yang berisi game. Launcher mencari sendiri eboot.bin, data.psarc serta folder build, sce_module dan sce_sys, memakainya langsung tanpa menyalin, lalu mengingat foldernya.")),
      port_settings::Note(@"Work in progress. Built on PS4Recomp and its TLOU-Remastered-Mac fork, with code from shadPS4 (GPL-2.0). Automatic JIT uses StikJIT (MPL-2.0) and idevice (MIT)."),
      port_settings::Note(@"Not affiliated with or endorsed by Sony Interactive Entertainment or Naughty Dog. All names belong to their owners."),
    ];
  }
  for (UIView* row in rows) {
    [_rows addArrangedSubview:row];
  }
  _scroll.contentOffset = CGPointZero;
}
@end

// MARK: - Launcher

@interface LauncherController : UIViewController <UIDocumentPickerDelegate>
@property(nonatomic) NSURL* documents;
@property(nonatomic) NSURL* chosen;
@property(nonatomic, copy) void (^onPlay)(NSURL* game);
@end

@implementation LauncherController {
  CityView* _city;
  PortMarkView* _mark;
  UIStackView* _column;
  UIView* _footer;
  UILabel* _fileName;
  UILabel* _status;
  UIButton* _details;
  GameCheck _check;
  UIView* _dot;
  UIButton* _play;
  UIStackView* _actions;
  UIButton* _load;
  UIButton* _settings;
  NSURL* _game;
  BOOL _busy;
  BOOL _introDone;
  BOOL _ownJIT;  // the user turns JIT on with another app
  UIView* _intro;
  PortMarkView* _introMark;
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
  return UIInterfaceOrientationMaskLandscape;
}
- (BOOL)prefersStatusBarHidden { return YES; }
- (BOOL)prefersHomeIndicatorAutoHidden { return YES; }

- (UIButton*)button:(NSString*)title icon:(NSString*)icon action:(SEL)action {
  UIButton* button = [LauncherButton buttonWithConfiguration:UIButtonConfiguration.filledButtonConfiguration
                                         primaryAction:nil];
  [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [button.heightAnchor constraintEqualToConstant:52].active = YES;
  [button setContentCompressionResistancePriority:UILayoutPriorityRequired - 1
                                          forAxis:UILayoutConstraintAxisHorizontal];
  [self style:button title:title icon:icon primary:NO];
  return button;
}

- (void)style:(UIButton*)button title:(NSString*)title icon:(NSString*)icon primary:(BOOL)primary {
  UIButtonConfiguration* look = UIButtonConfiguration.filledButtonConfiguration;
  look.attributedTitle = [[NSAttributedString alloc]
      initWithString:title
          attributes:@{NSFontAttributeName : [UIFont systemFontOfSize:16 weight:UIFontWeightBold]}];
  look.image = [UIImage systemImageNamed:icon
                       withConfiguration:[UIImageSymbolConfiguration
                                             configurationWithPointSize:15 weight:UIImageSymbolWeightBold]];
  look.imagePadding = 8;
  look.titleLineBreakMode = NSLineBreakByTruncatingTail;
  look.baseBackgroundColor = primary ? Lime() : Hex(0x1C2230);
  look.baseForegroundColor = primary ? Ink() : Text();
  look.background.cornerRadius = 14;
  look.contentInsets = NSDirectionalEdgeInsetsMake(0, primary ? 20 : 15, 0, primary ? 20 : 15);
  button.configuration = look;
  button.accessibilityLabel = title;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  self.view.backgroundColor = Ink();
  self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;

  _city = [CityView new];
  _mark = [PortMarkView new];
  UILabel* by = [UILabel new];
  by.text = @"Exclusive by PortLibrary.com";
  by.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
  by.textColor = Lime();
  UIStackView* brand = [[UIStackView alloc] initWithArrangedSubviews:@[ _mark, by ]];
  brand.spacing = 10;
  brand.alignment = UIStackViewAlignmentCenter;

  UILabel* title = [UILabel new];
  title.text = kGameName;
  title.font = Wide(56, UIFontWeightBlack);
  title.textColor = Text();
  title.adjustsFontSizeToFitWidth = YES;
  title.minimumScaleFactor = 0.6;
  title.accessibilityTraits |= UIAccessibilityTraitHeader;

  _dot = [UIView new];
  _dot.layer.cornerRadius = 4;
  _fileName = [UILabel new];
  _fileName.accessibilityIdentifier = @"game.heading";
  _fileName.textColor = Text();
  _fileName.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
  _fileName.lineBreakMode = NSLineBreakByTruncatingMiddle;
  _fileName.hidden = YES;
  _status = [UILabel new];
  _status.accessibilityIdentifier = @"game.detail";
  _status.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
  _status.textColor = Muted();
  _status.numberOfLines = 3;
  _details = [LauncherButton buttonWithType:UIButtonTypeSystem];
  _details.accessibilityIdentifier = @"game.details";
  [_details setTitle:Local(@"Folder details", @"Rincian folder") forState:UIControlStateNormal];
  _details.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
  _details.tintColor = Lime();
  _details.hidden = YES;
  [_details addTarget:self action:@selector(openFolderDetails) forControlEvents:UIControlEventTouchUpInside];
  UIStackView* description = [[UIStackView alloc] initWithArrangedSubviews:@[ _fileName, _status, _details ]];
  description.alignment = UIStackViewAlignmentLeading;
  description.axis = UILayoutConstraintAxisVertical;
  description.spacing = 3;
  UIStackView* status = [[UIStackView alloc] initWithArrangedSubviews:@[ _dot, description ]];
  status.spacing = 9;
  status.alignment = UIStackViewAlignmentCenter;

  _play = [self button:@"PLAY" icon:@"play.fill" action:@selector(play)];
  _play.accessibilityIdentifier = @"game.play";
  _load = [self button:Local(@"Select Folder", @"Pilih Folder") icon:@"folder.fill" action:@selector(load)];
  _load.accessibilityIdentifier = @"game.folder";
  _load.accessibilityHint = Local(@"Any folder that holds the game will do.", @"Folder mana saja yang berisi game bisa dipilih.");
  _settings = [self button:Local(@"Settings", @"Pengaturan") icon:@"slider.horizontal.3" action:@selector(openSettings)];
  UIStackView* actions = [[UIStackView alloc] initWithArrangedSubviews:@[ _load, _play, _settings ]];
  _actions = actions;
  actions.spacing = 10;

  _column = [[UIStackView alloc] initWithArrangedSubviews:@[ brand, title, status, actions ]];
  _column.axis = UILayoutConstraintAxisVertical;
  _column.alignment = UIStackViewAlignmentLeading;
  _column.spacing = 10;
  [_column setCustomSpacing:4 afterView:title];
  [_column setCustomSpacing:22 afterView:status];

  UIButton* more = [UIButton buttonWithType:UIButtonTypeSystem];
  [more setTitle:@"Download more ports at PortLibrary.com" forState:UIControlStateNormal];
  more.tintColor = Text();
  more.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
  [more addAction:[UIAction actionWithHandler:^(UIAction*) { OpenSite(); }]
      forControlEvents:UIControlEventTouchUpInside];
  UILabel* version = [UILabel new];
  version.text = [NSString
      stringWithFormat:@"Version %@",
                       [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0.1"];
  version.font = [UIFont systemFontOfSize:12];
  version.textColor = Muted();
  UIStackView* footer = [[UIStackView alloc] initWithArrangedSubviews:@[ more, version ]];
  footer.spacing = 12;
  [more setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
  footer.distribution = UIStackViewDistributionEqualSpacing;
  footer.alignment = UIStackViewAlignmentCenter;
  _footer = footer;

  for (UIView* view in @[ _city, _column, _footer ]) {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:view];
  }
  UILayoutGuide* safe = self.view.safeAreaLayoutGuide;
  // A definite width: a window can start tiny (iPad, Mac), and text that may wrap would keep the
  // narrow size it was first measured at.
  NSLayoutConstraint* wide = [_column.widthAnchor constraintEqualToConstant:560];
  wide.priority = UILayoutPriorityDefaultHigh + 1;
  NSLayoutConstraint* inside = [_column.trailingAnchor constraintLessThanOrEqualToAnchor:safe.trailingAnchor constant:-28];
  inside.priority = UILayoutPriorityRequired - 1;
  [NSLayoutConstraint activateConstraints:@[
    wide, inside, [status.widthAnchor constraintEqualToAnchor:_column.widthAnchor],
    [actions.widthAnchor constraintLessThanOrEqualToAnchor:_column.widthAnchor],
    [_city.topAnchor constraintEqualToAnchor:self.view.topAnchor],
    [_city.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    [_city.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
    [_city.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
    [_mark.widthAnchor constraintEqualToConstant:26],
    [_mark.heightAnchor constraintEqualToConstant:26],
    [_dot.widthAnchor constraintEqualToConstant:8],
    [_dot.heightAnchor constraintEqualToConstant:8],
    [_column.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:28],
    [_column.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor constant:-14],
    [_footer.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:28],
    [_footer.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-28],
    [_footer.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-6],
    [_footer.heightAnchor constraintEqualToConstant:44],
  ]];

  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(listenToControllers)
                                             name:GCControllerDidConnectNotification object:nil];
  // Files or Finder may have added or removed a game folder while the app was inactive.
  [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(findGame)
                                             name:UIApplicationDidBecomeActiveNotification object:nil];
  [self listenToControllers];
  [self findGame];
  [self buildIntro];
}

// MARK: Intro

- (void)buildIntro {
  _intro = [[UIView alloc] initWithFrame:self.view.bounds];
  _intro.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  _intro.backgroundColor = Ink();
  _intro.isAccessibilityElement = YES;
  _intro.accessibilityLabel = @"PortLibrary.com";
  [_intro addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self
                                                                       action:@selector(endIntro)]];
  _introMark = [[PortMarkView alloc] initWithFrame:CGRectMake(0, 0, 92, 92)];
  [_intro addSubview:_introMark];
  [self.view addSubview:_intro];
  _mark.alpha = 0;
}

- (void)viewDidAppear:(BOOL)animated {
  [super viewDidAppear:animated];
  if (!_intro || _introMark.tag) {
    return;
  }
  _introMark.tag = 1;
  const CGPoint middle = CGPointMake(CGRectGetMidX(_intro.bounds), CGRectGetMidY(_intro.bounds));
  UILabel* word = [UILabel new];
  NSMutableAttributedString* name = [[NSMutableAttributedString alloc]
      initWithString:@"PortLibrary"
          attributes:@{NSFontAttributeName : Wide(34, UIFontWeightBlack),
                       NSForegroundColorAttributeName : Text()}];
  [name appendAttributedString:[[NSAttributedString alloc]
                                   initWithString:@".com"
                                       attributes:@{NSFontAttributeName : Wide(34, UIFontWeightBlack),
                                                    NSForegroundColorAttributeName : Lime()}]];
  word.attributedText = name;
  [word sizeToFit];
  const CGFloat gap = 20, width = CGRectGetWidth(word.bounds);
  const CGFloat start = middle.x - (92 + gap + width) / 2;
  // The word slides out from behind the mark.
  UIView* slot = [[UIView alloc]
      initWithFrame:CGRectMake(start + 92 + gap, middle.y - 30, width + 4, 60)];
  slot.clipsToBounds = YES;
  word.frame = CGRectMake(0, 0, width, 60);
  [slot addSubview:word];
  [_intro insertSubview:slot belowSubview:_introMark];

  if (UIAccessibilityIsReduceMotionEnabled()) {
    _introMark.center = CGPointMake(start + 46, middle.y);
    [self performSelector:@selector(endIntro) withObject:nil afterDelay:1.0];
    return;
  }
  _introMark.center = middle;
  _introMark.transform = CGAffineTransformMakeScale(0.4, 0.4);
  _introMark.alpha = 0;
  word.transform = CGAffineTransformMakeTranslation(-width - 10, 0);
  [_introMark animateIn];
  [UIView animateWithDuration:0.6 delay:0 usingSpringWithDamping:0.62 initialSpringVelocity:0
                      options:UIViewAnimationOptionAllowUserInteraction animations:^{
    self->_introMark.transform = CGAffineTransformIdentity;
    self->_introMark.alpha = 1;
  } completion:nil];
  [UIView animateWithDuration:0.6 delay:1.0 usingSpringWithDamping:0.86 initialSpringVelocity:0
                      options:UIViewAnimationOptionAllowUserInteraction animations:^{
    self->_introMark.center = CGPointMake(start + 46, middle.y);
    word.transform = CGAffineTransformIdentity;
  } completion:nil];
  [self performSelector:@selector(endIntro) withObject:nil afterDelay:2.5];
}

// The intro's mark flies to its place in the launcher.
- (void)endIntro {
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(endIntro) object:nil];
  if (_introDone) {
    return;
  }
  _introDone = YES;
  [self.view layoutIfNeeded];
  UIView* intro = _intro;
  PortMarkView* flying = _introMark;
  const CGRect target = [_mark convertRect:_mark.bounds toView:self.view];
  flying.center = flying.layer.presentationLayer ? flying.layer.presentationLayer.position : flying.center;
  [self.view addSubview:flying];
  NSArray<UIView*>* parts = [_column.arrangedSubviews arrayByAddingObject:_footer];
  for (UIView* part in parts) {
    part.alpha = 0;
    part.transform = CGAffineTransformMakeTranslation(0, 14);
  }
  [UIView animateWithDuration:0.55 delay:0 usingSpringWithDamping:0.9 initialSpringVelocity:0
                      options:0 animations:^{
    intro.alpha = 0;
    flying.transform = CGAffineTransformMakeScale(26.0 / 92, 26.0 / 92);
    flying.center = CGPointMake(CGRectGetMidX(target), CGRectGetMidY(target) - 0);
  } completion:^(BOOL) {
    self->_mark.alpha = 1;
    [flying removeFromSuperview];
    [intro removeFromSuperview];
    self->_intro = nil;
    UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,
                                    self->_play.enabled ? self->_play : self->_load);
  }];
  NSTimeInterval delay = 0.15;
  for (UIView* part in parts) {
    [UIView animateWithDuration:0.45 delay:delay options:UIViewAnimationOptionCurveEaseOut |
                                                         UIViewAnimationOptionAllowUserInteraction
                     animations:^{
      part.alpha = 1;
      part.transform = CGAffineTransformIdentity;
    } completion:nil];
    delay += 0.05;
  }
}

// MARK: Game

- (void)showStatus:(NSString*)text color:(UIColor*)color {
  _fileName.hidden = YES;
  _details.hidden = YES;
  _status.text = text;
  _dot.backgroundColor = color;
}

- (void)refreshButtons {
  const BOOL ready = _game && _onPlay;
  NSString* choose = Local(@"Select Folder", @"Pilih Folder");
  [self style:_play title:@"PLAY" icon:@"play.fill" primary:ready];
  [self style:_load title:choose icon:@"folder.fill" primary:!_game];
  UIButton* first = ready ? _play : _load;
  if (_actions.arrangedSubviews.firstObject != first) {
    [_actions removeArrangedSubview:first];
    [_actions insertArrangedSubview:first atIndex:0];
  }
  _play.enabled = ready && !_busy;
  _play.accessibilityHint = ready ? _game.lastPathComponent :
    Local(@"Select the complete game folder first.", @"Pilih folder game lengkap dahulu.");
  _settings.enabled = !_busy;
  _load.enabled = !_busy;
}

- (void)displayGame:(const GameCheck&)check {
  const BOOL found = check.state == GameState::kReady;
  _check = check;
  if (found && !_check.folder) _check.folder = check.url;
  NSString* name = _check.folder.lastPathComponent;
  _game = found ? check.url : nil;
  NSString* heading = nil;
  NSString* detail = check.message;
  UIColor* color = UIColor.systemOrangeColor;
  if (found && _onPlay) {
    heading = [NSString stringWithFormat:Local(@"Loaded: %@", @"Dimuat: %@"), name];
    detail = [NSString stringWithFormat:Local(@"%@  ·  All game files found. Press PLAY to start.", @"%@  ·  Semua file game ada. Tekan PLAY untuk mulai."), check.message];
    color = Lime();
  } else if (found) {
    heading = [NSString stringWithFormat:Local(@"Loaded: %@", @"Dimuat: %@"), name];
    detail = LoadHint();
  } else if (check.state == GameState::kProblem) {
    heading = name ? [NSString stringWithFormat:Local(@"Cannot load: %@", @"Tidak bisa dimuat: %@"), name]
                   : Local(@"Check the game folder", @"Periksa folder game");
  } else {
    heading = LoadHint();
    color = Muted();
  }
  [self showStatus:detail color:color];
  _fileName.text = heading;
  _fileName.hidden = NO;
  _details.hidden = !_check.folder;
  [self refreshButtons];
}

- (void)findGame {
  if (_busy || _chosen || self.presentedViewController) return;
  [self scanFolders];
}

- (void)scanFolders {
  _busy = YES;
  [self refreshButtons];
  [self showStatus:Local(@"Checking the game folder…", @"Memeriksa folder game…") color:Muted()];
  NSURL* documents = _documents;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    const GameCheck check = FindGame(documents);
    dispatch_async(dispatch_get_main_queue(), ^{
      self->_busy = NO;
      [self displayGame:check];
    });
  });
}

- (void)load {
  if (_busy || _chosen || self.presentedViewController) return;
  UIDocumentPickerViewController* picker =
      [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeFolder ] asCopy:NO];
  picker.shouldShowFileExtensions = YES;
  picker.allowsMultipleSelection = NO;
  picker.delegate = self;
  [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController*)controller
    didPickDocumentsAtURLs:(NSArray<NSURL*>*)urls {
  if (urls.firstObject && !_busy && !_chosen) [self useFolder:urls.firstObject];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController*)controller {
  if (!_busy && !_chosen) [self scanFolders];
}

- (void)showFolderProblem:(NSString*)message folder:(NSURL*)folder {
  if (_game) {
    // A rejected replacement must not silently start the previous game under a new label.
    [self scanFolders];
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:Local(@"Folder unchanged", @"Folder tidak berubah")
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
  } else {
    const GameCheck error{GameState::kProblem, nil, message, folder};
    [self displayGame:error];
  }
}

// Checks the folder and uses it where it is.
- (void)useFolder:(NSURL*)source {
  _busy = YES;
  [self refreshButtons];
  [self showStatus:Local(@"Checking the game folder…", @"Memeriksa folder game…") color:Muted()];
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    const BOOL scoped = [source startAccessingSecurityScopedResource];
    __block GameCheck check;
    NSError* failure = nil;
    [[NSFileCoordinator new] coordinateReadingItemAtURL:source options:0 error:&failure
                                             byAccessor:^(NSURL* folder) { check = CheckGame(folder); }];
    if (!failure && check.state == GameState::kReady) RememberFolder(source);
    if (scoped) [source stopAccessingSecurityScopedResource];
    dispatch_async(dispatch_get_main_queue(), ^{
      self->_busy = NO;
      if (failure) {
        [self showFolderProblem:[Local(@"Could not open the folder. ", @"Folder tidak bisa dibuka. ") stringByAppendingString:failure.localizedDescription] folder:source];
      } else if (check.state != GameState::kReady) {
        [self showFolderProblem:check.message folder:check.folder ?: source];
      } else {
        [self scanFolders];
      }
    });
  });
}

// MARK: Actions

- (void)openSettings { [self openSettingsAt:kGraphicsTab]; }
- (void)openFolderDetails { [self openSettingsAt:kFolderTab]; }

- (void)openSettingsAt:(NSInteger)tab {
  if (_busy || _chosen || self.presentedViewController) return;
  LauncherSettings* settings = [LauncherSettings new];
  settings.firstTab = tab;
  settings.folder = _check.folder;
  settings.documents = _documents;
  settings.message = _check.message;
  settings.folderReady = _game != nil;
  settings.hasEngine = _onPlay != nil;
  settings.modalPresentationStyle = UIModalPresentationPageSheet;
  settings.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  [self presentViewController:settings animated:YES completion:nil];
}

- (void)listenToControllers {
  __weak LauncherController* weakSelf = self;
  for (GCController* pad in GCController.controllers) {
    pad.extendedGamepad.buttonA.pressedChangedHandler = ^(GCControllerButtonInput*, float, BOOL pressed) {
      if (pressed) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf controllerPlay]; });
      }
    };
  }
}

- (void)controllerPlay {
  if (!_introDone) {
    [self endIntro];
  } else if (!self.presentedViewController && _play.enabled) {
    [self play];
  }
}

// The first PLAY on iOS 27: without a pairing the launcher cannot turn JIT on.
- (void)askToPair {
  UIAlertController* ask = [UIAlertController alertControllerWithTitle:Local(@"The game needs JIT", @"Game ini perlu JIT")
      message:Local(@"Pair the launcher with this device once, and PLAY turns JIT on by itself.",
                    @"Pasangkan launcher dengan perangkat ini sekali saja, lalu PLAY menyalakan JIT sendiri.")
      preferredStyle:UIAlertControllerStyleAlert];
  UIAlertAction* pair = [UIAlertAction actionWithTitle:Local(@"Pair with this device", @"Pasangkan dengan perangkat ini")
      style:UIAlertActionStyleDefault handler:^(UIAlertAction*) { [self presentViewController:MakeJITScreen() animated:YES completion:nil]; }];
  [ask addAction:pair];
  [ask addAction:[UIAlertAction actionWithTitle:Local(@"Use StikDebug instead", @"Pakai StikDebug saja") style:UIAlertActionStyleDefault
      handler:^(UIAlertAction*) {
    self->_ownJIT = YES;
    [self play];
  }]];
  [ask addAction:[UIAlertAction actionWithTitle:Local(@"Cancel", @"Batal") style:UIAlertActionStyleCancel handler:nil]];
  ask.preferredAction = pair;
  [self presentViewController:ask animated:YES completion:nil];
}

- (void)play {
  if (_busy || !_game || !_onPlay || _chosen) {
    return;
  }
  if (jit::GetSupport() == jit::Support::kBuiltIn && !jit::Pairing() && !_ownJIT) {
    [self askToPair];
    return;
  }
  _chosen = _game;
  for (GCController* pad in GCController.controllers) {
    pad.extendedGamepad.buttonA.pressedChangedHandler = nil;
  }
  [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleHeavy] impactOccurred];
  self.view.userInteractionEnabled = NO;
  const BOOL still = UIAccessibilityIsReduceMotionEnabled();
  if (!still) {
    [_city leave];
  }
  UIView* black = [[UIView alloc] initWithFrame:self.view.bounds];
  black.backgroundColor = UIColor.blackColor;
  black.alpha = 0;
  [self.view addSubview:black];
  [UIView animateWithDuration:0.35 delay:still ? 0 : 0.45 options:0
                   animations:^{ black.alpha = 1; }
                   completion:^(BOOL) {
    port_settings::Apply();
    self.onPlay(self.chosen);
  }];
}
@end

UIViewController* MakeLauncher(NSURL* documents, void (^play)(NSURL* game)) {
  LauncherController* launcher = [LauncherController new];
  launcher.documents = documents;
  launcher.onPlay = play;
  return launcher;
}
