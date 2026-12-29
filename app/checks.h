#pragma once
#import <Foundation/Foundation.h>
// Runs every check in order on the calling (background) thread; line is called for each result.
void RunChecks(void (^line)(NSString *name, NSString *value, int state)); // state: 1 good, 0 info, -1 bad
NSString *PreviousRunNote(void); // non-nil when the last RAM check was cut off by iOS
