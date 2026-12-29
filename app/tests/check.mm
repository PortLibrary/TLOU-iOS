#import "../game_folder.h"
int main(int, char** v) { @autoreleasepool {
  NSURL* root = [NSURL fileURLWithPath:@(v[1]) isDirectory:YES]; int bad = 0;
  NSDictionary* want = @{@"good":@2,@"good-557-signed":@1,@"empty-archive":@1,@"headers-only":@1,@"updated":@1,@"other":@1,@"encrypted":@1,@"damaged":@1,@"broken-sfo":@1,@"no-sfo":@1,@"empty":@1};
  for (NSString* n in [want.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
    GameCheck c = CheckGame([root URLByAppendingPathComponent:n isDirectory:YES]); bool ok = int(c.state) == [want[n] intValue]; bad += !ok;
    printf("%s %-16s %s\n", ok ? "ok  " : "FAIL", n.UTF8String, c.message.UTF8String); }
  auto empty = FindGame([root URLByAppendingPathComponent:@"empty"]);
  bool clear = empty.state == GameState::kMissing && [empty.message containsString:@"eboot.bin"] &&
               [empty.message containsString:@"data.psarc"] &&
               [empty.message containsString:@"sce_sys"] && [empty.message containsString:@"build"];
  printf("%s folder guidance\n", clear ? "ok  " : "FAIL");
  bad += !clear;
  __block uint64_t last = 0, all = 0; NSURL* to = [root URLByAppendingPathComponent:@"copied"];
  NSError* e = CopyGame([root URLByAppendingPathComponent:@"good"], to, ^(uint64_t d, uint64_t t) { last = d; all = t; });
  bool ok = !e && last == all && all > 64 && CheckGame(to).state == GameState::kReady; bad += !ok; printf("%s copy %llu/%llu\n", ok ? "ok  " : "FAIL", last, all);
  return bad; } }
