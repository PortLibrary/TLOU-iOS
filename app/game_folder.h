// Validate the game identity and the external files needed by the compiled title.
#pragma once
#import <Foundation/Foundation.h>

enum class GameState { kMissing, kProblem, kReady };
struct GameCheck {
  GameState state = GameState::kMissing;
  NSURL* url = nil;
  NSString* message = nil;
};

GameCheck CheckGame(NSURL* folder);     // the folder itself, or one level below it
GameCheck FindGame(NSURL* documents);   // looks through the app's folder
// Copies into `target`. On the same storage the copy shares the original's blocks.
NSError* CopyGame(NSURL* source, NSURL* target, void (^progress)(uint64_t done, uint64_t total));
