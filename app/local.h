#pragma once
#import <Foundation/Foundation.h>
// The launcher speaks English and Indonesian.
static inline NSString* Local(NSString* english, NSString* indonesian) {
  return [NSLocale.preferredLanguages.firstObject hasPrefix:@"id"] ? indonesian : english;
}
