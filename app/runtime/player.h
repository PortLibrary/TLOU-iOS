#pragma once
#import <UIKit/UIKit.h>

using GameRunner = void (^)(NSURL* game);
GameRunner MakeRuntimePlayer(UIWindow* window);
