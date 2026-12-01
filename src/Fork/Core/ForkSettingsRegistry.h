//
//  ForkSettingsRegistry.h
//  NeoFreeBird (fork)
//
//  The fork's settings, added to upstream's registry (BHTSettingsPages in
//  Core/BHTSettings.m) when it's built, so upstream's registry stays as
//  upstream writes it apart from the one call.
//

#import <Foundation/Foundation.h>

// Upstream's pages with the fork's entries placed among them, and the
// fork's own pages added.
NSDictionary<NSString*, NSDictionary*>* BHTForkSettingsPages(NSDictionary<NSString*, NSDictionary*>* pages);
