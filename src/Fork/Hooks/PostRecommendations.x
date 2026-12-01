//
//  PostRecommendations.x
//  NeoFreeBird (fork)
//
//  "Hide recommended posts under a post": below a post's replies, X lists
//  more posts like a timeline. Two ways:
//  - The post page's "infinite timeline": the app loads a For You feed
//    under its own "Recommended / More posts from X" header. That's a
//    feature switch, turned off with the setting (ForkFeatureSwitchRules.m).
//  - "Discover more": the server sends posts as a module of the post's
//    conversation timeline, entries with IDs starting
//    "tweetdetailrelatedtweets". Upstream drops those entries when the
//    conversation's sections are set (Timeline.m); they're also taken out of
//    X's response here, before the app reads it, the way upstream drops
//    "Videos for you" (Timeline.x), in case they come some other way.
//

#import "Hooks/HookHelpers.h"

static NSString* const kHidePostRecommendationsKey = @"hide_post_recommendations";
static NSString* const kRecommendationsEntryPrefix = @"tweetdetailrelatedtweets";

// An entry of the module, the module itself, or an instruction adding to it
// (when more of them load).
static BOOL IsRecommendationsNode(NSDictionary* node) {
    for (NSString* key in @[@"entry_id", @"entryId", @"module_entry_id", @"moduleEntryId"]) {
        id entryID = node[key];
        if ([entryID isKindOfClass:NSString.class] && [entryID hasPrefix:kRecommendationsEntryPrefix]) {
            return YES;
        }
    }
    return NO;
}

static id WithoutRecommendations(id node, BOOL* removed) {
    if ([node isKindOfClass:NSArray.class]) {
        NSMutableArray* kept = [NSMutableArray arrayWithCapacity:[node count]];
        for (id value in (NSArray*)node) {
            if ([value isKindOfClass:NSDictionary.class] && IsRecommendationsNode(value)) {
                *removed = YES;
                continue;
            }
            [kept addObject:WithoutRecommendations(value, removed)];
        }
        return kept;
    }

    if ([node isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary* copy = [node mutableCopy];
        for (NSString* key in (NSDictionary*)node) {
            copy[key] = WithoutRecommendations(node[key], removed);
        }
        return copy;
    }

    return node;
}

%hook TNLResponseInfo

- (instancetype)initWithFinalURLRequest:(NSURLRequest*)request
                            URLResponse:(NSURLResponse*)response
                                 source:(NSInteger)source
                                   data:(NSData*)data
                     temporarySavedFile:(id)temporarySavedFile {
    if (data.length > 0 && [request.URL.path.pathComponents containsObject:@"graphql"] &&
        [BHTSettings boolForKey:kHidePostRecommendationsKey]) {
        NSData* marker = [kRecommendationsEntryPrefix dataUsingEncoding:NSUTF8StringEncoding];
        if ([data rangeOfData:marker options:0 range:NSMakeRange(0, data.length)].location != NSNotFound) {
            id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            BOOL removed = NO;
            id filtered = json ? WithoutRecommendations(json, &removed) : nil;
            NSData* rewritten =
                removed ? [NSJSONSerialization dataWithJSONObject:filtered options:0 error:nil] : nil;
            if (rewritten) {
                data = rewritten;
            }
        }
    }

    return %orig(request, response, source, data, temporarySavedFile);
}

%end
