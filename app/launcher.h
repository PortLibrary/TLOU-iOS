// The game runs from a local folder.
#pragma once
#import <UIKit/UIKit.h>

// Only a build that includes a compiled title and its memory image can offer Play.
UIViewController* MakeLauncher(NSURL* documents, void (^play)(NSURL* game));
