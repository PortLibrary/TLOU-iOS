#import "game_folder.h"

#import "game_metadata.h"

#include <cstring>
#include <string>

namespace {
#if defined(TLOU_GAME_ID)
constexpr const char* expectedID = TLOU_GAME_ID;
#else
constexpr const char* expectedID = "CUSA00552";
#endif

NSString* FolderText(NSString* english, NSString* indonesian) {
  return [NSLocale.preferredLanguages.firstObject hasPrefix:@"id"] ? indonesian : english;
}

GameCheck Problem(NSString* message) { return {GameState::kProblem, nil, message}; }

uint32_t U32(const uint8_t* p) { return p[0] | p[1] << 8 | p[2] << 16 | uint32_t(p[3]) << 24; }
uint16_t U16(const uint8_t* p) { return uint16_t(p[0] | p[1] << 8); }

enum class Eboot { kMissing, kReadable, kEncrypted, kUnknown };

Eboot ReadEboot(NSURL* file) {
  NSFileHandle* handle = [NSFileHandle fileHandleForReadingFromURL:file error:nil];
  if (!handle) return Eboot::kMissing;
  NSData* head = [handle readDataUpToLength:4096 error:nil];
  [handle closeFile];
  const auto* d = static_cast<const uint8_t*>(head.bytes);
  if (head.length < 32) return Eboot::kUnknown;
  if (!memcmp(d, "\x7f" "ELF", 4)) return head.length >= 64 ? Eboot::kReadable : Eboot::kUnknown;
  if (memcmp(d, "\x4f\x15\x3d\x1d", 4) != 0) return Eboot::kUnknown;
  const uint64_t segments = U16(d + 0x18);
  if (segments == 0 || 32 + segments * 32 > head.length) return Eboot::kUnknown;
  for (uint64_t i = 0; i < segments; ++i) {
    if (U32(d + 32 + i * 32) & 2) return Eboot::kEncrypted;
  }
  return Eboot::kReadable;
}

GameCheck CheckExact(NSURL* folder) {
  const Eboot eboot = ReadEboot([folder URLByAppendingPathComponent:@"eboot.bin"]);
  if (eboot == Eboot::kMissing) return {GameState::kMissing, nil, nil};
  NSData* sfo = [NSData dataWithContentsOfURL:[folder URLByAppendingPathComponent:@"sce_sys/param.sfo"]
                                      options:NSDataReadingMappedIfSafe error:nil];
  if (!sfo) return Problem(FolderText(@"Missing sce_sys/param.sfo. Select the entire game folder.",
                                      @"File sce_sys/param.sfo tidak ada. Pilih folder game lengkap."));
  const GameMetadata values = ReadGameMetadata(sfo);
  const auto& title = values.titleID;
  const auto& version = values.version;
  if (title.empty()) return Problem(FolderText(@"Could not read sce_sys/param.sfo.", @"File sce_sys/param.sfo tidak terbaca."));
  if (title != expectedID) {
    return Problem([NSString stringWithFormat:FolderText(@"Selected %s. Choose the %s game folder.",
                                                            @"Folder terpilih berisi %s. Pilih folder game %s."), title.c_str(), expectedID]);
  }
  if (version != "01.00") {
    return Problem(FolderText(@"This launcher requires the base game, version 1.00.",
                              @"Launcher ini memerlukan game versi dasar 1.00."));
  }
  if (eboot == Eboot::kEncrypted) return Problem(FolderText(@"This eboot.bin is encrypted. Choose a folder with a readable eboot.bin.",
                                                        @"File eboot.bin ini terenkripsi. Pilih folder dengan eboot.bin yang bisa dibaca."));
  if (eboot == Eboot::kUnknown) return Problem(FolderText(@"eboot.bin is damaged or incomplete.", @"File eboot.bin rusak atau belum lengkap."));
  // Do not enable Play on a folder containing only the two metadata probes.
  for (NSString* path in @[ @"data.psarc", @"sce_module/libc.prx", @"sce_module/libSceFios2.prx",
                           @"build/ps4/main/bin.psarc", @"build/ps4/main/core.psarc",
                           @"build/ps4/main/common.psarc", @"build/ps4/main/sp-common.psarc",
                           @"build/ps4/main/paks.txt", @"build/ps4/main/world-home.psarc",
                           @"build/ps4/main/world-home-textures.psarc" ]) {
    NSURL* file = [folder URLByAppendingPathComponent:path];
    NSDictionary* info = [NSFileManager.defaultManager attributesOfItemAtPath:file.path error:nil];
    if (![info.fileType isEqual:NSFileTypeRegular] || !info.fileSize ||
        ![NSFileManager.defaultManager isReadableFileAtPath:file.path]) {
      return Problem([NSString stringWithFormat:FolderText(@"Missing or empty file %@. Choose the complete game folder.", @"File %@ tidak ada atau kosong. Pilih folder game lengkap."), path]);
    }
  }
  return {GameState::kReady, folder, [NSString stringWithFormat:@"%s  ·  v1.00", title.c_str()]};
}

NSArray<NSURL*>* Folders(NSURL* parent) {
  NSMutableArray<NSURL*>* folders = [NSMutableArray array];
  for (NSURL* url in [NSFileManager.defaultManager contentsOfDirectoryAtURL:parent
                                                 includingPropertiesForKeys:@[ NSURLIsDirectoryKey ]
                                                                    options:NSDirectoryEnumerationSkipsHiddenFiles
                                                                      error:nil]) {
    NSNumber* directory = nil;
    if ([url getResourceValue:&directory forKey:NSURLIsDirectoryKey error:nil] && directory.boolValue) {
      [folders addObject:url];
    }
  }
  return folders;
}

}  // namespace

GameCheck CheckGame(NSURL* folder) {
  GameCheck best = CheckExact(folder);
  if (best.state != GameState::kMissing) return best;
  for (NSURL* inner in Folders(folder)) {
    const GameCheck check = CheckExact(inner);
    if (check.state == GameState::kReady) return check;
    if (check.state == GameState::kProblem) best = check;
  }
  if (best.state == GameState::kMissing) best = Problem(FolderText(@"Missing eboot.bin. Select the folder that contains it.", @"File eboot.bin tidak ditemukan. Pilih folder yang berisi file itu."));
  return best;
}

GameCheck FindGame(NSURL* documents) {
  GameCheck best;
  best.message = [NSString stringWithFormat:FolderText(
      @"%s v1.00  ·  Choose the game folder containing eboot.bin, data.psarc, build, sce_module and sce_sys.",
      @"%s v1.00  ·  Pilih folder game yang berisi eboot.bin, data.psarc, build, sce_module dan sce_sys."), expectedID];
  NSMutableArray<NSURL*>* candidates = [NSMutableArray arrayWithObject:documents];
  [candidates addObjectsFromArray:Folders(documents)];
  NSString* preferred = [NSUserDefaults.standardUserDefaults stringForKey:@"Port.SelectedGameFolder"];
  for (NSUInteger i = 1; i < candidates.count; ++i) {
    if ([preferred isEqual:candidates[i].lastPathComponent]) {
      [candidates exchangeObjectAtIndex:0 withObjectAtIndex:i];
      break;
    }
  }
  for (NSURL* folder in candidates) {
    const GameCheck check = CheckExact(folder);
    if (check.state == GameState::kReady) return check;
    if (check.state == GameState::kProblem) best = check;
  }
  return best;
}

NSError* CopyGame(NSURL* source, NSURL* target, void (^progress)(uint64_t, uint64_t)) {
  NSFileManager* files = [NSFileManager new];
  NSError* error = nil;
  NSString* root = source.URLByResolvingSymlinksInPath.path;
  NSMutableArray<NSArray*>* list = [NSMutableArray array];
  uint64_t total = 0;
  NSDirectoryEnumerator<NSString*>* walk = [files enumeratorAtPath:root];
  for (NSString* relative in walk) {
    if ([walk.fileAttributes.fileType isEqualToString:NSFileTypeRegular]) {
      total += walk.fileAttributes.fileSize;
      [list addObject:@[ relative, @(walk.fileAttributes.fileSize) ]];
    }
  }
  [files removeItemAtURL:target error:nil];
  uint64_t done = 0;
  progress(0, total);
  for (NSArray* item in list) {
    @autoreleasepool {
      NSURL* to = [target URLByAppendingPathComponent:item[0]];
      if (![files createDirectoryAtURL:to.URLByDeletingLastPathComponent withIntermediateDirectories:YES
                            attributes:nil error:&error]) break;
      // Large archives take minutes, so their growing size is reported while they copy.
      dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                                       dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
      dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 3), NSEC_PER_SEC / 3, NSEC_PER_SEC / 20);
      const uint64_t before = done;
      dispatch_source_set_event_handler(timer, ^{
        progress(before + [NSFileManager.defaultManager attributesOfItemAtPath:to.path error:nil].fileSize, total);
      });
      dispatch_resume(timer);
      const BOOL copied = [files copyItemAtURL:[source URLByAppendingPathComponent:item[0]] toURL:to error:&error];
      dispatch_source_cancel(timer);
      if (!copied) break;
      done += [item[1] unsignedLongLongValue];
      progress(done, total);
    }
  }
  if (error) [files removeItemAtURL:target error:nil];
  return error;
}
