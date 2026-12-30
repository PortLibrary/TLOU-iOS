#import "../game_folder.h"
int main(int, char** v) { @autoreleasepool {
  NSURL* root = [NSURL fileURLWithPath:@(v[1]) isDirectory:YES]; int bad = 0;
  if (v[2]) {  // the next start of the app
    const GameCheck c = FindGame([root URLByAppendingPathComponent:@"empty"]);
    const bool ok = c.state == GameState::kReady && [c.url.path containsString:@"/renamed/"];
    [NSUserDefaults.standardUserDefaults removeObjectForKey:@"Port.GameFolder"];
    const bool none = FindGame([root URLByAppendingPathComponent:@"nested"]).state == GameState::kReady;
    printf("%s remembered folder after a restart\n", ok && none ? "ok  " : "FAIL");
    return !(ok && none);
  }
  NSDictionary* want = @{@"good":@2,@"good-557-signed":@1,@"usa-552":@2,@"japan-554":@2,@"europe-556":@2,@"europe-557":@2,@"asia-559":@2,@"left-behind":@1,@"nested":@2,@"mixed":@2,@"packed":@1,@"good/build":@2,@"good/build/ps4/main":@2,@"good/sce_sys":@2,@"empty-archive":@1,@"headers-only":@1,@"updated":@1,@"other":@1,@"encrypted":@1,@"damaged":@1,@"broken-sfo":@1,@"no-sfo":@1,@"empty":@1};
  for (NSString* n in [want.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
    GameCheck c = CheckGame([root URLByAppendingPathComponent:n isDirectory:YES]); bool ok = int(c.state) == [want[n] intValue]; bad += !ok;
    printf("%s %-16s %s\n", ok ? "ok  " : "FAIL", n.UTF8String, c.message.UTF8String); }
  auto empty = FindGame([root URLByAppendingPathComponent:@"empty"]);
  bool clear = empty.state == GameState::kMissing && !empty.folder && [empty.message containsString:@"CUSA00552"] &&
               [empty.message containsString:@"1.00"];
  auto inside = FindGame([root URLByAppendingPathComponent:@"nested"]);
  clear = clear && inside.state == GameState::kReady && [inside.folder.lastPathComponent isEqual:@"CUSA00552"] &&
          [FolderPlace(inside.folder, [root URLByAppendingPathComponent:@"nested"]) isEqual:@"The Last of Us › PS4 › Games › CUSA00552"];
  auto packed = CheckGame([root URLByAppendingPathComponent:@"packed"]);
  clear = clear && [packed.message containsString:@"game.pkg"] && [packed.folder.lastPathComponent isEqual:@"packed"];
  auto broken = CheckGame([root URLByAppendingPathComponent:@"empty-archive"]);
  clear = clear && broken.folder && !broken.url;
  int missing = 0; for (NSArray* f in GameFiles(broken.folder)) missing += ![f[1] unsignedLongLongValue];
  clear = clear && missing == 1 && GameFiles(broken.folder).count == 12;
  printf("%s folder guidance and search\n", clear ? "ok  " : "FAIL");
  bad += !clear;
  // A folder outside the app is used where it is; its name may change before the next start.
  NSURL* docs = [root URLByAppendingPathComponent:@"empty"];
  NSURL* outside = [root URLByAppendingPathComponent:@"outside"];
  NSFileManager* fm = NSFileManager.defaultManager;
  [fm removeItemAtURL:outside error:nil];
  [fm removeItemAtURL:[root URLByAppendingPathComponent:@"renamed"] error:nil];
  [fm copyItemAtURL:[root URLByAppendingPathComponent:@"nested"] toURL:outside error:nil];
  RememberFolder(outside);
  auto used = FindGame(docs);
  bool direct = used.state == GameState::kReady && [used.url.path hasPrefix:outside.path] &&
                [fm contentsOfDirectoryAtPath:docs.path error:nil].count == 0;
  RememberFolder([root URLByAppendingPathComponent:@"good"]);
  direct = direct && [FindGame(docs).url.lastPathComponent isEqual:@"good"];
  RememberFolder(outside);
  [fm moveItemAtURL:outside toURL:[root URLByAppendingPathComponent:@"renamed"] error:nil];
  NSURL* files = [NSURL fileURLWithPath:@"/x/File Provider Storage/Games/TLOU"];
  direct = direct && [FolderPlace(files, docs) hasSuffix:@" › Games › TLOU"];
  bad += !direct; printf("%s chosen folder is used without a copy\n", direct ? "ok  " : "FAIL");
  return bad; } }
