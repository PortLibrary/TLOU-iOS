// Validate the game identity and the external files needed by the compiled title.
#pragma once
#import <Foundation/Foundation.h>

enum class GameState { kMissing, kProblem, kReady };
struct GameCheck {
  GameState state = GameState::kMissing;
  NSURL* url = nil;
  NSString* message = nil;
  NSURL* folder = nil;  // the folder this is about, also when something is wrong with it
};

// Finds the game from any folder: the game folder itself, one that holds it somewhere inside, or
// one of the game's own subfolders.
GameCheck CheckGame(NSURL* folder);
// The game in the chosen folder, or else in the app's own folder.
GameCheck FindGame(NSURL* documents);
// The chosen folder is used where it is, also outside the app, and found again at the next start.
void RememberFolder(NSURL* picked);
NSURL* RememberedFolder();
// The releases of the full game: {title ID, region}.
NSArray<NSArray<NSString*>*>* GameReleases();
// Every file the game needs, in order: path, size in bytes (NSNumber; 0 = missing or empty).
NSArray<NSArray*>* GameFiles(NSURL* folder);
// Where the folder is, as the Files app shows it: "The Last of Us › MyGame".
NSString* FolderPlace(NSURL* folder, NSURL* documents);
