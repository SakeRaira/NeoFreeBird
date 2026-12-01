//
//  BHTLoggedOutCheck.m
//  NeoFreeBird (fork)
//

#import "Fork/Core/BHTLoggedOutCheck.h"
#import <math.h>
#import "Core/BHTSettings.h"

NSNotificationName const BHTLoggedOutCheckDidFinishNotification = @"BHTLoggedOutCheckDidFinishNotification";
NSString* const BHTLoggedOutCheckEnabledKey = @"sensitive_logged_out_check";

// Kept on the device: {post ID: [verdict, when]}.
static NSString* const kStoreKey = @"BHTLoggedOutVerdicts";
static const NSUInteger kStoreLimit = 5000;
// A post X hides may stop being hidden, and one it shows may be labeled
// later; the answers are asked again after these.
static const NSTimeInterval kHiddenLifetime = 30 * 24 * 60 * 60;
static const NSTimeInterval kShownLifetime = 7 * 24 * 60 * 60;
// A post whose lookup gave no answer isn't asked about again before this.
static const NSTimeInterval kRetryDelay = 10 * 60;
// Paused this long after X refuses (too many requests) or can't be reached.
static const NSTimeInterval kPauseAfterRefusal = 5 * 60;
static const NSUInteger kMaxInFlight = 4;
// Posts waiting for a free lookup; the oldest (scrolled away) are dropped.
static const NSUInteger kMaxWaiting = 40;

// MARK: - The embed endpoint's token

// X's embed page sends ((id / 1e15) * π) in base 36 without its zeros and
// dot. The endpoint wants one; written the way JavaScript's
// Number.prototype.toString(36) writes it (V8's DoubleToRadixCString).
static NSString* EmbedToken(long long statusID) {
    static const char digitsChars[] = "0123456789abcdefghijklmnopqrstuvwxyz";
    const int radix = 36;
    double value = ((double)statusID / 1e15) * M_PI;
    double integer = floor(value);
    double fraction = value - integer;
    double delta = fmax(nextafter(0.0, 1.0), 0.5 * (nextafter(value, INFINITY) - value));

    int fractionDigits[1100];
    int count = 0;
    if (fraction >= delta) {
        do {
            fraction *= radix;
            delta *= radix;
            int digit = (int)fraction;
            fractionDigits[count++] = digit;
            fraction -= digit;
            if (fraction > 0.5 || (fraction == 0.5 && (digit & 1))) {
                if (fraction + delta > 1) {
                    // Rounds up, carrying into the integer part if needed.
                    while (YES) {
                        if (count == 0) {
                            integer += 1;
                            break;
                        }
                        int last = fractionDigits[--count] + 1;
                        if (last < radix) {
                            fractionDigits[count++] = last;
                            break;
                        }
                    }
                    break;
                }
            }
        } while (fraction >= delta && count < 1099);
    }

    NSMutableString* token = [NSMutableString string];
    unsigned long long whole = (unsigned long long)integer;
    do {
        [token insertString:[NSString stringWithFormat:@"%c", digitsChars[whole % radix]] atIndex:0];
        whole /= radix;
    } while (whole > 0);
    for (int i = 0; i < count; i++) {
        [token appendFormat:@"%c", digitsChars[fractionDigits[i]]];
    }
    // The page drops every zero (and the dot, never written here).
    return [token stringByReplacingOccurrencesOfString:@"0" withString:@""];
}

// MARK: - State

static dispatch_queue_t StateQueue(void) {
    static dispatch_queue_t queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.neofreebird.loggedoutcheck", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

// All of these only on StateQueue().
static NSMutableDictionary<NSString*, NSArray*>* Verdicts;
static NSMutableSet<NSString*>* InFlight;
static NSMutableArray<NSString*>* Waiting;
static NSMutableDictionary<NSString*, NSDate*>* RetryAfter;
static NSDate* PausedUntil;
static BOOL SaveScheduled;

static void LoadState(void) {
    if (Verdicts) {
        return;
    }
    Verdicts = [NSMutableDictionary dictionary];
    InFlight = [NSMutableSet set];
    Waiting = [NSMutableArray array];
    RetryAfter = [NSMutableDictionary dictionary];

    NSDictionary* stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:kStoreKey];
    NSTimeInterval now = NSDate.date.timeIntervalSince1970;
    [stored enumerateKeysAndObjectsUsingBlock:^(id key, id value, BOOL* stop) {
        if (![key isKindOfClass:NSString.class] || ![value isKindOfClass:NSArray.class] || [value count] != 2) {
            return;
        }
        NSInteger verdict = [value[0] integerValue];
        NSTimeInterval when = [value[1] doubleValue];
        NSTimeInterval lifetime = verdict == BHTLoggedOutVerdictHidden ? kHiddenLifetime : kShownLifetime;
        if ((verdict == BHTLoggedOutVerdictHidden || verdict == BHTLoggedOutVerdictShown) && now - when < lifetime) {
            Verdicts[key] = value;
        }
    }];
}

// Written a moment after the last answer, the newest kStoreLimit kept.
static void ScheduleSave(void) {
    if (SaveScheduled) {
        return;
    }
    SaveScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)), StateQueue(), ^{
        SaveScheduled = NO;
        NSDictionary* toStore = Verdicts;
        if (Verdicts.count > kStoreLimit) {
            NSArray* newestFirst = [Verdicts keysSortedByValueUsingComparator:^NSComparisonResult(NSArray* a, NSArray* b) {
                return [b[1] compare:a[1]];
            }];
            NSArray* kept = [newestFirst subarrayWithRange:NSMakeRange(0, kStoreLimit)];
            Verdicts = [[Verdicts dictionaryWithValuesForKeys:kept] mutableCopy];
            toStore = Verdicts;
        }
        [NSUserDefaults.standardUserDefaults setObject:[toStore copy] forKey:kStoreKey];
    });
}

// MARK: - Lookups

static NSURLSession* LookupSession(void) {
    static NSURLSession* session;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // Logged out: no cookies, no cache, nothing of the account's.
        NSURLSessionConfiguration* configuration = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        configuration.HTTPCookieStorage = nil;
        configuration.HTTPShouldSetCookies = NO;
        configuration.HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyNever;
        configuration.URLCache = nil;
        configuration.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        configuration.timeoutIntervalForRequest = 15;
        configuration.HTTPMaximumConnectionsPerHost = kMaxInFlight;
        configuration.HTTPAdditionalHeaders = @{@"User-Agent": @"Mozilla/5.0"};
        session = [NSURLSession sessionWithConfiguration:configuration];
    });
    return session;
}

// The answer in the endpoint's reply, or Unknown when it gives none.
static BHTLoggedOutVerdict VerdictFromReply(NSData* data) {
    id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![json isKindOfClass:NSDictionary.class]) {
        return BHTLoggedOutVerdictUnknown;
    }
    NSString* type = json[@"__typename"];
    if (![type isKindOfClass:NSString.class]) {
        return BHTLoggedOutVerdictUnknown;
    }
    if ([type isEqualToString:@"TweetTombstone"]) {
        return BHTLoggedOutVerdictHidden;
    }
    if ([type isEqualToString:@"Tweet"]) {
        id sensitive = json[@"possibly_sensitive"];
        return [sensitive respondsToSelector:@selector(boolValue)] && [sensitive boolValue] ? BHTLoggedOutVerdictHidden
                                                                                             : BHTLoggedOutVerdictShown;
    }
    return BHTLoggedOutVerdictUnknown;
}

static void StartWaitingLookups(void);

// On StateQueue().
static void StartLookup(NSString* key) {
    [InFlight addObject:key];
    long long statusID = key.longLongValue;
    NSURLComponents* components = [NSURLComponents componentsWithString:@"https://cdn.syndication.twimg.com/tweet-result"];
    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"id" value:key],
        [NSURLQueryItem queryItemWithName:@"token" value:EmbedToken(statusID)],
    ];
    NSURL* url = components.URL;
    if (!url) {
        [InFlight removeObject:key];
        return;
    }

    [[LookupSession() dataTaskWithURL:url
                    completionHandler:^(NSData* data, NSURLResponse* response, NSError* error) {
                        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class]
                                               ? ((NSHTTPURLResponse*)response).statusCode
                                               : 0;
                        BHTLoggedOutVerdict verdict =
                            (!error && status == 200) ? VerdictFromReply(data) : BHTLoggedOutVerdictUnknown;
                        dispatch_async(StateQueue(), ^{
                            [InFlight removeObject:key];
                            if (error || status == 429 || status >= 500) {
                                PausedUntil = [NSDate dateWithTimeIntervalSinceNow:kPauseAfterRefusal];
                            }
                            if (verdict == BHTLoggedOutVerdictUnknown) {
                                RetryAfter[key] = [NSDate dateWithTimeIntervalSinceNow:kRetryDelay];
                            } else {
                                Verdicts[key] = @[@(verdict), @(NSDate.date.timeIntervalSince1970)];
                                [RetryAfter removeObjectForKey:key];
                                ScheduleSave();
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    [NSNotificationCenter.defaultCenter
                                        postNotificationName:BHTLoggedOutCheckDidFinishNotification
                                                      object:@(statusID)];
                                });
                            }
                            StartWaitingLookups();
                        });
                    }] resume];
}

// On StateQueue(): the newest waiting posts first, the ones on screen now.
static void StartWaitingLookups(void) {
    while (InFlight.count < kMaxInFlight && Waiting.count > 0 &&
           !(PausedUntil && PausedUntil.timeIntervalSinceNow > 0)) {
        NSString* key = Waiting.lastObject;
        [Waiting removeLastObject];
        if (!Verdicts[key] && ![InFlight containsObject:key]) {
            StartLookup(key);
        }
    }
}

@implementation BHTLoggedOutCheck

+ (BOOL)isEnabled {
    return [BHTSettings boolForKey:BHTLoggedOutCheckEnabledKey];
}

+ (BHTLoggedOutVerdict)verdictForStatusID:(long long)statusID startLookup:(BOOL)startLookup {
    if (statusID <= 0) {
        return BHTLoggedOutVerdictUnknown;
    }
    BOOL lookUp = startLookup && [self isEnabled];
    NSString* key = [NSString stringWithFormat:@"%lld", statusID];
    __block BHTLoggedOutVerdict verdict = BHTLoggedOutVerdictUnknown;
    dispatch_sync(StateQueue(), ^{
        LoadState();
        NSArray* known = Verdicts[key];
        if (known) {
            verdict = [known[0] integerValue];
            return;
        }
        if ([InFlight containsObject:key] || [Waiting containsObject:key]) {
            verdict = BHTLoggedOutVerdictPending;
            return;
        }
        if (!lookUp || (PausedUntil && PausedUntil.timeIntervalSinceNow > 0)) {
            return;
        }
        NSDate* retry = RetryAfter[key];
        if (retry && retry.timeIntervalSinceNow > 0) {
            return;
        }
        [Waiting addObject:key];
        if (Waiting.count > kMaxWaiting) {
            [Waiting removeObjectAtIndex:0];
        }
        StartWaitingLookups();
        verdict = BHTLoggedOutVerdictPending;
    });
    return verdict;
}

@end
