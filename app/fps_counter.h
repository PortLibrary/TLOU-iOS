// The small frame rate in the corner of the game.
#pragma once
#import <UIKit/UIKit.h>

@interface FPSCounter : UIView
// `target` is the frame rate the game should reach. `frames` returns how many frames were shown so far.
- (instancetype)initWithTarget:(int)target frames:(uint64_t (^)(void))frames;
// Adds it to the top left corner of `view` and starts counting.
- (void)showIn:(UIView*)view;
- (void)stop;
// One reading; the rate is that of about the last second.
- (void)read:(uint64_t)frames at:(CFTimeInterval)time;
@end
