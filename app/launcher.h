// The game runs from a local folder.
#pragma once
#import <UIKit/UIKit.h>

// play is nil in a build without the game engine: then PLAY stays off.
UIViewController* MakeLauncher(NSURL* documents, void (^play)(NSURL* game));
