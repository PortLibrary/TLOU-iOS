#import "game_folder.h"

#import "game_metadata.h"

#include <mach-o/loader.h>
#include <cstring>
#include <string>

extern "C" uint32_t dyld_get_active_platform(void);

namespace {
NSString* FolderText(NSString* english, NSString* indonesian) {
  return [NSLocale.preferredLanguages.firstObject hasPrefix:@"id"] ? indonesian : english;
}

// The region of a release, or nil if this launcher does not run it.
NSString* Region(const std::string& id) {
  for (NSArray<NSString*>* release in GameReleases()) {
    if (id == release[0].UTF8String) return release[1];
  }
  return nil;
}

NSString* ExpectedIDs() {
  NSMutableArray<NSString*>* ids = [NSMutableArray array];
  for (NSArray<NSString*>* release in GameReleases()) [ids addObject:release[0]];
  return [ids componentsJoinedByString:@", "];
}

// Left Behind was also sold on its own; it does not hold the main game.
bool LeftBehind(const std::string& id) {
  return id == "CUSA00553" || id == "CUSA00555" || id == "CUSA00558" || id == "CUSA00560";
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

GameCheck Inspect(NSURL* folder) {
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
  NSString* region = Region(title);
  if (!region && LeftBehind(title)) {
    return Problem([NSString stringWithFormat:FolderText(@"%s is Left Behind on its own. Choose the full game: %@.",
                                                            @"%s adalah Left Behind saja. Pilih game lengkapnya: %@."), title.c_str(), ExpectedIDs()]);
  }
  if (!region) {
    return Problem([NSString stringWithFormat:FolderText(@"Selected %s. Choose The Last of Us Remastered: %@.",
                                                            @"Folder terpilih berisi %s. Pilih The Last of Us Remastered: %@."), title.c_str(), ExpectedIDs()]);
  }
  if (version != "01.00") {
    return Problem(FolderText(@"This launcher requires the base game, version 1.00.",
                              @"Launcher ini memerlukan game versi dasar 1.00."));
  }
  if (eboot == Eboot::kEncrypted) return Problem(FolderText(@"This eboot.bin is encrypted. Choose a folder with a readable eboot.bin.",
                                                        @"File eboot.bin ini terenkripsi. Pilih folder dengan eboot.bin yang bisa dibaca."));
  if (eboot == Eboot::kUnknown) return Problem(FolderText(@"eboot.bin is damaged or incomplete.", @"File eboot.bin rusak atau belum lengkap."));
  // Do not enable Play on a folder containing only the two metadata probes.
  for (NSArray* file in GameFiles(folder)) {
    if (![file[1] unsignedLongLongValue]) {
      return Problem([NSString stringWithFormat:FolderText(@"Missing or empty file %@. Choose the complete game folder.", @"File %@ tidak ada atau kosong. Pilih folder game lengkap."), file[0]]);
    }
  }
  return {GameState::kReady, folder, [NSString stringWithFormat:@"%s  ·  %@  ·  v1.00", title.c_str(), region]};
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

GameCheck CheckExact(NSURL* folder) {
  GameCheck check = Inspect(folder);
  if (check.state != GameState::kMissing) check.folder = folder;
  return check;
}

// Looks at the folder and then level by level below it. The first complete game wins; otherwise the
// first folder with a problem is reported.
GameCheck Search(NSArray<NSURL*>* start, int levels) {
  GameCheck best;
  NSArray<NSURL*>* level = start;
  NSUInteger seen = 0;
  for (int depth = 0; depth <= levels && level.count && seen < 3000; ++depth) {
    NSMutableArray<NSURL*>* next = [NSMutableArray array];
    for (NSURL* folder in level) {
      if (++seen > 3000) break;
      const GameCheck check = CheckExact(folder);
      if (check.state == GameState::kReady) return check;
      if (check.state == GameState::kProblem) {
        if (best.state == GameState::kMissing) best = check;
      } else if (depth < levels) {
        [next addObjectsFromArray:Folders(folder)];
      }
    }
    level = next;
  }
  return best;
}

// A PKG or ISO in the folder: a common mix-up that deserves its own answer.
NSString* PackedGame(NSURL* folder) {
  for (NSString* name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil]) {
    if ([@[ @"pkg", @"iso" ] containsObject:name.pathExtension.lowercaseString]) return name;
  }
  return nil;
}

}  // namespace

NSArray<NSArray<NSString*>*>* GameReleases() {
  NSArray<NSArray<NSString*>*>* all = @[
    @[ @"CUSA00552", FolderText(@"USA", @"Amerika") ], @[ @"CUSA00556", FolderText(@"Europe", @"Eropa") ],
    @[ @"CUSA00557", FolderText(@"Europe", @"Eropa") ], @[ @"CUSA00559", FolderText(@"Asia", @"Asia") ],
    @[ @"CUSA00554", FolderText(@"Japan", @"Jepang") ],
  ];
#if defined(TLOU_GAME_ID)  // holds one compiled game
  for (NSArray<NSString*>* release in all) {
    if ([release[0] isEqual:@TLOU_GAME_ID]) return @[ release ];
  }
#endif
  return all;
}

NSArray<NSArray*>* GameFiles(NSURL* folder) {
  NSMutableArray<NSArray*>* files = [NSMutableArray array];
  for (NSString* path in @[ @"eboot.bin", @"data.psarc", @"sce_sys/param.sfo", @"sce_module/libc.prx",
                           @"sce_module/libSceFios2.prx", @"build/ps4/main/bin.psarc", @"build/ps4/main/core.psarc",
                           @"build/ps4/main/common.psarc", @"build/ps4/main/sp-common.psarc", @"build/ps4/main/paks.txt",
                           @"build/ps4/main/world-home.psarc", @"build/ps4/main/world-home-textures.psarc" ]) {
    NSString* full = [folder URLByAppendingPathComponent:path].path;
    NSDictionary* info = [NSFileManager.defaultManager attributesOfItemAtPath:full error:nil];
    const bool usable = [info.fileType isEqual:NSFileTypeRegular] && [NSFileManager.defaultManager isReadableFileAtPath:full];
    [files addObject:@[ path, @(usable ? info.fileSize : 0) ]];
  }
  return files;
}

// Access to a folder outside the app lasts until the app gives it back, and the game needs it as
// long as it runs. A new folder takes the place of the last one; nil only asks for the current one.
static NSURL* OpenFolder(NSURL* folder) {
  static NSURL* current;
  static BOOL scoped;
  @synchronized(NSUserDefaults.class) {
    if (folder && ![folder isEqual:current]) {
      const BOOL access = [folder startAccessingSecurityScopedResource];
      if (scoped) [current stopAccessingSecurityScopedResource];
      current = folder;
      scoped = access;
    }
    return current;
  }
}

static NSString* const kFolderKey = @"Port.GameFolder";

// On a Mac (PlayCover) a bookmark keeps the permission only when it asks for it. The iPhone SDK hides
// these options, because there every bookmark keeps it.
static const NSUInteger kKeepPermission = 1 << 11, kRestorePermission = 1 << 10;

void RememberFolder(NSURL* picked) {
  NSData* bookmark = nil;
  if (dyld_get_active_platform() != PLATFORM_IOS)
    bookmark = [picked bookmarkDataWithOptions:kKeepPermission includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
  if (!bookmark) bookmark = [picked bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:nil];
  // The folder still works until the app closes when there is no bookmark.
  OpenFolder(picked);
  if (bookmark) [NSUserDefaults.standardUserDefaults setObject:bookmark forKey:kFolderKey];
}

NSURL* RememberedFolder() {
  if (NSURL* open = OpenFolder(nil)) return open;
  NSData* bookmark = [NSUserDefaults.standardUserDefaults dataForKey:kFolderKey];
  if (!bookmark) return nil;
  BOOL stale = NO;
  NSURL* folder = nil;
  if (dyld_get_active_platform() != PLATFORM_IOS)
    folder = [NSURL URLByResolvingBookmarkData:bookmark options:kRestorePermission relativeToURL:nil bookmarkDataIsStale:&stale error:nil];
  if (!folder) folder = [NSURL URLByResolvingBookmarkData:bookmark options:0 relativeToURL:nil bookmarkDataIsStale:&stale error:nil];
  if (!folder) return nil;
  OpenFolder(folder);
  if (stale) RememberFolder(folder);
  return folder;
}

NSString* FolderPlace(NSURL* folder, NSURL* documents) {
  NSString* home = documents.URLByResolvingSymlinksInPath.path;
  NSString* path = folder.URLByResolvingSymlinksInPath.path;
  if ([path isEqual:home]) return @"The Last of Us";
  if (![path hasPrefix:[home stringByAppendingString:@"/"]]) {
    // The Files app calls this storage "On My iPhone".
    const NSRange local = [path rangeOfString:@"/File Provider Storage/"];
    if (local.location == NSNotFound) return path;
    NSString* inside = [path substringFromIndex:NSMaxRange(local)];
    return [[@[ FolderText(@"On this device", @"Di perangkat ini") ] arrayByAddingObjectsFromArray:inside.pathComponents] componentsJoinedByString:@" › "];
  }
  NSArray* parts = [@[ @"The Last of Us" ] arrayByAddingObjectsFromArray:[path substringFromIndex:home.length + 1].pathComponents];
  return [parts componentsJoinedByString:@" › "];
}

GameCheck CheckGame(NSURL* folder) {
  GameCheck check = Search(@[ folder ], 5);
  if (check.state != GameState::kMissing) return check;
  // Maybe a folder inside the game was chosen, such as build or sce_sys.
  NSURL* parent = folder;
  for (int i = 0; i < 3; ++i) {
    parent = parent.URLByDeletingLastPathComponent;
    check = CheckExact(parent);
    if (check.state != GameState::kMissing) return check;
  }
  if (NSString* packed = PackedGame(folder)) {
    check = Problem([NSString stringWithFormat:FolderText(@"%@ is a packed game. PKG and ISO files cannot be loaded. Choose a game folder that contains eboot.bin.",
        @"%@ adalah game yang masih dikemas. File PKG dan ISO tidak bisa dimuat. Pilih folder game yang berisi eboot.bin."), packed]);
  } else {
    check = Problem([NSString stringWithFormat:FolderText(@"No eboot.bin in \"%@\" or the folders inside it.",
        @"eboot.bin tidak ada di \"%@\" maupun di folder di dalamnya."), folder.lastPathComponent]);
  }
  check.folder = folder;
  return check;
}

GameCheck FindGame(NSURL* documents) {
  // Also with a problem: another game must not start in place of the chosen one.
  if (NSURL* folder = RememberedFolder()) {
    if ([NSFileManager.defaultManager contentsOfDirectoryAtPath:folder.path error:nil]) return CheckGame(folder);
    GameCheck lost = Problem(FolderText(@"This folder cannot be opened any more. Choose it again.", @"Folder ini tidak bisa dibuka lagi. Pilih sekali lagi."));
    lost.folder = folder;
    return lost;
  }
  // The choice of versions before 0.7.1, which copied the game into the app.
  if (NSString* preferred = [NSUserDefaults.standardUserDefaults stringForKey:@"Port.SelectedGameFolder"]) {
    const GameCheck check = CheckExact([documents URLByAppendingPathComponent:preferred isDirectory:YES]);
    if (check.state == GameState::kReady) return check;
  }
  GameCheck best = Search(@[ documents ], 5);
  if (best.state != GameState::kMissing) return best;
  best.message = [NSString stringWithFormat:FolderText(
      @"Pick any folder that holds the game (%@, version 1.00). The launcher finds and loads the rest.",
      @"Pilih folder mana saja yang berisi game (%@, versi 1.00). Launcher mencari dan memuat sisanya."), ExpectedIDs()];
  return best;
}
