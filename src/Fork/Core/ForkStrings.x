//
//  ForkStrings.x
//  NeoFreeBird (fork)
//
//  The fork's strings live in a table of their own, Fork.strings, next to
//  upstream's Localizable.strings in each .lproj, so upstream's string files
//  stay exactly as upstream ships them. A key is looked up in upstream's
//  table first, then in the fork's, then in the fork's English (languages
//  the fork has no table for).
//

#import "Core/BHTBundle.h"

static NSString* const kForkStringsTable = @"Fork";

static NSBundle* ForkEnglishBundle(NSBundle* resources) {
    static NSBundle* english;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString* path = [resources pathForResource:@"en" ofType:@"lproj"];
        english = path ? [NSBundle bundleWithPath:path] : nil;
    });
    return english;
}

%hook BHTBundle

- (NSString*)localizedStringForKey:(NSString*)key {
    NSString* value = %orig;
    if (![key isKindOfClass:NSString.class] || ![value isEqualToString:key]) {
        return value;
    }
    NSBundle* resources = self.mainBundle;
    NSString* forkValue = [resources localizedStringForKey:key value:key table:kForkStringsTable];
    if (![forkValue isEqualToString:key]) {
        return forkValue;
    }
    NSBundle* english = ForkEnglishBundle(resources);
    forkValue = [english localizedStringForKey:key value:key table:kForkStringsTable];
    if (![forkValue isEqualToString:key]) {
        return forkValue;
    }
    return [english localizedStringForKey:key value:key table:nil];
}

%end
