//
//  BHTLoggedOutCheck.h
//  NeoFreeBird (fork)
//
//  Whether X shows a post to people who aren't logged in. Posts X labels
//  itself (adult content, for instance) come to an account that displays
//  sensitive media with no mark at all, yet X hides them from logged-out
//  viewers. The sensitive highlight and the registered places
//  (SensitiveHighlight.x, SensitiveWarnings.x) ask here about posts with
//  photos or videos that carry no mark of their own.
//
//  Each post is looked up once through X's own embed endpoint
//  (cdn.syndication.twimg.com), without the account's cookies or sign-in,
//  and the answer is kept on the device for a while.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, BHTLoggedOutVerdict) {
    // Not looked up yet, or the lookup gave no answer.
    BHTLoggedOutVerdictUnknown,
    // Being looked up.
    BHTLoggedOutVerdictPending,
    // Shown to logged-out viewers, not marked sensitive for them.
    BHTLoggedOutVerdictShown,
    // Hidden from logged-out viewers, or marked sensitive for them.
    BHTLoggedOutVerdictHidden,
};

// Posted on the main queue when a lookup finishes with an answer; the
// object is the post's ID (NSNumber).
extern NSNotificationName const BHTLoggedOutCheckDidFinishNotification;

// Settings key; on by default.
extern NSString* const BHTLoggedOutCheckEnabledKey;

@interface BHTLoggedOutCheck : NSObject

+ (BOOL)isEnabled;

// What is known about a post, starting a lookup when nothing is (and
// `startLookup`, and the setting is on).
+ (BHTLoggedOutVerdict)verdictForStatusID:(long long)statusID startLookup:(BOOL)startLookup;

@end

NS_ASSUME_NONNULL_END
