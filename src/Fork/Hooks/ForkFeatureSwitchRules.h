//
//  ForkFeatureSwitchRules.h
//  NeoFreeBird (fork)
//
//  The fork's feature switch overrides, appended to upstream's rules
//  (BHTFeatureSwitchRules in Hooks/FeatureSwitches/FeatureSwitchRules.m).
//

#import <Foundation/Foundation.h>

@class BHTFeatureSwitchRule;

NSArray<BHTFeatureSwitchRule*>* BHTForkFeatureSwitchRules(void);
