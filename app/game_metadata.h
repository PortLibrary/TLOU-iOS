#pragma once
#import <Foundation/Foundation.h>

#include <string>

// Identity of the selected folder from sce_sys/param.sfo.
struct GameMetadata {
  std::string titleID, version;
};

GameMetadata ReadGameMetadata(NSData* sfo);
