//
//  SensitiveHighlight.x
//  NeoFreeBird
//
//  Tints the background of tweets that carry X's "possibly sensitive" flag,
//  colored by the kind of sensitive media warning they carry, so they stand
//  out even when the sensitive content warnings are turned off.
//

#import <QuartzCore/QuartzCore.h>
#import "Hooks/HookHelpers.h"

static NSString* const kHighlightSensitiveTweetsKey = @"highlight_sensitive_tweets";
static NSString* const kHighlightSensitiveTweetsDebugKey = @"highlight_sensitive_tweets_debug";
static const void* SensitiveHighlightLayerKey = &SensitiveHighlightLayerKey;
static const void* SensitiveDebugMarkerKey = &SensitiveDebugMarkerKey;

typedef NS_OPTIONS(NSUInteger, BHTSensitiveFlags) {
    BHTSensitiveFlagged = 1 << 0,
    BHTSensitiveAdultContent = 1 << 1,
    BHTSensitiveGraphicViolence = 1 << 2,
    BHTSensitiveOther = 1 << 3,
};

typedef NS_ENUM(NSInteger, BHTSensitiveVerdict) {
    // The cell had no status view or view model to inspect.
    BHTSensitiveVerdictUnknown,
    BHTSensitiveVerdictNotSensitive,
    // Flagged, but no media warning says what kind of content it is.
    BHTSensitiveVerdictUnspecified,
    BHTSensitiveVerdictAdultContent,
    BHTSensitiveVerdictGraphicViolence,
    BHTSensitiveVerdictOther,
};

static BOOL VerdictIsSensitive(BHTSensitiveVerdict verdict) {
    return verdict >= BHTSensitiveVerdictUnspecified;
}

// Every status cell that has been laid out, so toggling a setting can restyle
// the cells on screen without walking the whole view tree.
static NSHashTable<T1StatusCell*>* TrackedStatusCells(void) {
    static NSHashTable* cells;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cells = [NSHashTable weakObjectsHashTable];
    });
    return cells;
}

// MARK: - Colors

static UIColor* TintRGBA(CGFloat red, CGFloat green, CGFloat blue, CGFloat alpha) {
    return [UIColor colorWithRed:red / 255.0 green:green / 255.0 blue:blue / 255.0 alpha:alpha];
}

static UIColor* DynamicTint(UIColor* dark, UIColor* light) {
    return [UIColor colorWithDynamicProvider:^UIColor*(UITraitCollection* traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
    }];
}

// Translucent so the theme's own background still reads through. The dark
// tints are 43% over the background: unspecified lands on the dark maroon of
// the reference design over Dim's navy, and the others on a magenta, a violet
// and a brown-orange of similar brightness. The light tints are the hue at low
// opacity over white.
static UIColor* HighlightColorForVerdict(BHTSensitiveVerdict verdict) {
    static NSDictionary<NSNumber*, UIColor*>* colors;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        colors = @{
            @(BHTSensitiveVerdictUnspecified): DynamicTint(TintRGBA(68, 17, 0, 0.43), TintRGBA(255, 59, 48, 0.10)),
            @(BHTSensitiveVerdictAdultContent): DynamicTint(TintRGBA(93, 14, 41, 0.43), TintRGBA(255, 45, 146, 0.12)),
            @(BHTSensitiveVerdictGraphicViolence): DynamicTint(TintRGBA(65, 19, 87, 0.43), TintRGBA(175, 82, 222, 0.12)),
            @(BHTSensitiveVerdictOther): DynamicTint(TintRGBA(88, 41, 0, 0.43), TintRGBA(255, 149, 0, 0.14)),
        };
    });
    return colors[@(verdict)];
}

// MARK: - Safe selector probing

// The return type of a real (not forwarded) zero-argument method, or 0. The
// detection probes selectors like -status across unrelated classes, and one
// returning a scalar must never be called as if it returned an object.
static char ReturnTypeForSelector(id object, SEL selector) {
    if (!object) {
        return 0;
    }

    Method method = class_getInstanceMethod(object_getClass(object), selector);
    const char* encoding = method ? method_getTypeEncoding(method) : NULL;
    return encoding ? encoding[0] : 0;
}

static BOOL ReturnTypeIsBool(char returnType) {
    return returnType == 'B' || returnType == 'c';
}

static id ObjectForSelectorIfResponds(id object, SEL selector) {
    if (ReturnTypeForSelector(object, selector) != '@') {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static BOOL BoolForSelectorIfResponds(id object, SEL selector) {
    if (!ReturnTypeIsBool(ReturnTypeForSelector(object, selector))) {
        return NO;
    }
    return ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

// MARK: - Detection

// TFSTwitterSensitiveMediaWarning. Its only ObjC-visible member is
// -hasAnyWarning, and it can exist with every category off. The categories
// are plain Swift stored properties without ObjC getters, so they're read
// from the ivars; if a future X renames them the warning still counts, just
// without a category.
static BHTSensitiveFlags FlagsForMediaWarning(id warning) {
    if (!warning) {
        return 0;
    }

    if (ReturnTypeIsBool(ReturnTypeForSelector(warning, @selector(hasAnyWarning))) &&
        !BoolForSelectorIfResponds(warning, @selector(hasAnyWarning))) {
        return 0;
    }

    BHTSensitiveFlags flags = BHTSensitiveFlagged;
    if (boolIvar(warning, "adultContent", NO)) {
        flags |= BHTSensitiveAdultContent;
    }
    if (boolIvar(warning, "graphicViolence", NO)) {
        flags |= BHTSensitiveGraphicViolence;
    }
    if (boolIvar(warning, "other", NO)) {
        flags |= BHTSensitiveOther;
    }
    return flags;
}

// isPossiblySensitive is the raw server flag. The "no sensitive content
// warnings" option only overrides the warning-level checks
// (isPossiblySensitiveViewModelForAccount:, the image interstitials), so these
// keep reporting the server's verdict with warnings turned off.
static BHTSensitiveFlags FlagsForObject(id object) {
    BHTSensitiveFlags flags = 0;
    if (BoolForSelectorIfResponds(object, @selector(isPossiblySensitive)) ||
        BoolForSelectorIfResponds(object, @selector(hasSensitiveMediaWarningsFlaggedByAuthor))) {
        flags |= BHTSensitiveFlagged;
    }

    id entities = ObjectForSelectorIfResponds(object, @selector(entities));
    NSArray* media = ObjectForSelectorIfResponds(entities, @selector(media));
    if ([media isKindOfClass:NSArray.class]) {
        for (id item in media) {
            flags |= FlagsForMediaWarning(ObjectForSelectorIfResponds(item, @selector(sensitiveMediaWarning)));
        }
    }

    return flags;
}

// The view model and everything it links to: it may be a TFNTwitterStatus or
// a Swift adapter wrapping one (T1TwitterCoreStatusViewModelAdapter in
// 12.45), sometimes two deep. Quoted tweets are deliberately not followed.
static NSArray* ObjectsLinkedFrom(id root) {
    static NSArray<NSString*>* links;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        links = @[@"statusViewModel", @"tweet", @"status", @"representedStatus",
                  @"retweetedStatus", @"canonicalStatus"];
    });

    NSHashTable* seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMutableArray* queue = [NSMutableArray arrayWithObject:root];
    [seen addObject:root];

    for (NSUInteger i = 0; i < queue.count && i < 16; i++) {
        for (NSString* name in links) {
            id linked = ObjectForSelectorIfResponds(queue[i], NSSelectorFromString(name));
            if (linked && ![seen containsObject:linked]) {
                [seen addObject:linked];
                [queue addObject:linked];
            }
        }
    }
    return queue;
}

// For a retweet, the post that was retweeted: the retweet itself is a
// wrapper carrying the retweeter's own flag (set for their whole account when
// it's restricted, for instance), which says nothing about the post shown.
static id RetweetedOriginal(NSArray* objects) {
    BOOL isRetweet = NO;
    for (id object in objects) {
        id original = ObjectForSelectorIfResponds(object, @selector(retweetedStatus));
        if (original && original != object) {
            return original;
        }
        isRetweet = isRetweet || BoolForSelectorIfResponds(object, @selector(isRetweet));
    }
    if (!isRetweet) {
        return nil;
    }

    // Adapters answer representedStatus with the original's view model.
    for (id object in objects) {
        if (!BoolForSelectorIfResponds(object, @selector(isRetweet))) {
            continue;
        }
        id represented = ObjectForSelectorIfResponds(object, @selector(representedStatus));
        if (represented && represented != object) {
            return represented;
        }
    }
    return nil;
}

// X's own warning laid over a post's media: the interstitial the server
// sends with it ("Content warning: Adult content", "... labeled by X"),
// which can come without any of the flags above. It has no category of its
// own, so the kind is read from its title where it says one.
static BHTSensitiveFlags FlagsForInterstitialObject(id interstitial) {
    BHTSensitiveFlags flags = BHTSensitiveFlagged;
    id title = ObjectForSelectorIfResponds(interstitial, @selector(title));
    NSString* text = [title isKindOfClass:NSString.class] ? title : ObjectForSelectorIfResponds(title, @selector(text));
    if ([text isKindOfClass:NSString.class]) {
        NSString* lower = text.lowercaseString;
        if ([lower containsString:@"成人"] || [lower containsString:@"adult"] || [lower containsString:@"nudity"]) {
            flags |= BHTSensitiveAdultContent;
        }
        if ([lower containsString:@"暴力"] || [lower containsString:@"violen"] || [lower containsString:@"gore"]) {
            flags |= BHTSensitiveGraphicViolence;
        }
    }
    return flags;
}

// A warning that says something (its title or its text).
static BOOL InterstitialHasContent(id interstitial) {
    for (NSString* name in @[@"title", @"text"]) {
        id rich = ObjectForSelectorIfResponds(interstitial, NSSelectorFromString(name));
        id text = [rich isKindOfClass:NSString.class] ? rich : ObjectForSelectorIfResponds(rich, @selector(text));
        if ([text isKindOfClass:NSString.class] && [text length] > 0) {
            return YES;
        }
    }
    return NO;
}

// An interstitial object that says it's empty doesn't count, unless it
// still says what it warns about (X may send the warning of a post it
// labeled without asking to blur it, for an account set to display
// sensitive media).
static BOOL InterstitialIsPresent(id interstitial) {
    char returnType = ReturnTypeForSelector(interstitial, @selector(hasImageInterstitial));
    return interstitial && (!ReturnTypeIsBool(returnType) ||
                            BoolForSelectorIfResponds(interstitial, @selector(hasImageInterstitial)) ||
                            InterstitialHasContent(interstitial));
}

static BHTSensitiveFlags FlagsForInterstitial(id object) {
    id interstitial = ObjectForSelectorIfResponds(object, @selector(imageInterstitial));
    BOOL present = BoolForSelectorIfResponds(object, @selector(hasImageInterstitial)) || InterstitialIsPresent(interstitial);
    return present ? FlagsForInterstitialObject(interstitial) : 0;
}

// The post's own model (a TFNTwitterStatus), which holds the warning over
// its media. A view model around a retweet's original may answer with the
// warning laid over the retweet instead (the retweeter's), so for an
// original only its own model's warning is read, and only when it's its own.
static BOOL IsPostModel(id object) {
    static Class statusClass;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        statusClass = objc_getClass("TFNTwitterStatus");
    });
    return statusClass && [object isKindOfClass:statusClass];
}

// That warning when it's about the post itself. X gives a retweet's
// original the retweet's warning: building the retweet
// (-[TFNTwitterStatus initWithStatusBundle:]), replaced only with a warning
// the original came with, and again when a timeline hands the posts their
// warnings, as a fresh object each time. Whether the original came with a
// warning of its own is recorded as X builds the retweet, from the
// original's own data (its bundle); without a record, an original holding
// its retweet's warning (the same object or an equal one) has it copied.
//
// A copied warning is still about the post when the retweet carries no mark
// of its retweeter: the server often sends a sensitive post's warning with
// the retweet only, not with the original inside it. Only a retweet from a
// marked account (its own flag, or the retweeter's sensitive account) puts
// a warning there that may be the account's rather than the post's, and
// then it doesn't count. Read from the ivars, past the warning hooks.
static const void* OwnInterstitialRecordKey = &OwnInterstitialRecordKey;

// The retweet carries its author's mark: its own flag, or the retweeter's
// sensitive account.
static BOOL RetweetCarriesRetweeterMark(id retweet) {
    BOOL wasReading = BHTReadingRawSensitivity;
    BHTReadingRawSensitivity = YES;
    id canonical = objectIvar(retweet, "_canonicalStatus");
    BOOL marked = BoolForSelectorIfResponds(canonical, @selector(isPossiblySensitive));
    id author = ObjectForSelectorIfResponds(retweet, @selector(fromUser));
    SEL typeSelector = @selector(profileInterstitialType);
    char returnType = ReturnTypeForSelector(author, typeSelector);
    if (!marked && (returnType == 'q' || returnType == 'l' || returnType == 'i')) {
        marked = BHTIsSensitiveMediaInterstitialType(((long long (*)(id, SEL))objc_msgSend)(author, typeSelector));
    }
    BHTReadingRawSensitivity = wasReading;
    return marked;
}

static id OwnInterstitial(id post) {
    if (!IsPostModel(post)) {
        return nil;
    }
    id interstitial = objectIvar(post, "_imageInterstitial");
    if (!InterstitialIsPresent(interstitial)) {
        return nil;
    }
    id retweet = ObjectForSelectorIfResponds(post, @selector(retweetingStatus));
    if (!retweet || retweet == post) {
        return interstitial;
    }
    NSNumber* record = objc_getAssociatedObject(post, OwnInterstitialRecordKey);
    id outer = objectIvar(retweet, "_imageInterstitial");
    BOOL copied = record ? !record.boolValue : (outer == interstitial || (outer && [outer isEqual:interstitial]));
    if (!copied) {
        return interstitial;
    }
    return RetweetCarriesRetweeterMark(retweet) ? nil : interstitial;
}

// Debug readout (SensitiveWarnings.x): what the original's warning is made of.
static NSString* ShortRichText(id richText) {
    id text = [richText isKindOfClass:NSString.class] ? richText : ObjectForSelectorIfResponds(richText, @selector(text));
    if (![text isKindOfClass:NSString.class] || [text length] == 0) {
        return @"-";
    }
    NSString* oneLine = [[text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]
        componentsJoinedByString:@" "];
    return oneLine.length > 28 ? [[oneLine substringToIndex:28] stringByAppendingString:@"…"] : oneLine;
}

NSString* BHTOwnInterstitialDebugDescription(id post) {
    id interstitial = objectIvar(post, "_imageInterstitial");
    id retweet = ObjectForSelectorIfResponds(post, @selector(retweetingStatus));
    id outer = retweet && retweet != post ? objectIvar(retweet, "_imageInterstitial") : nil;
    NSNumber* record = objc_getAssociatedObject(post, OwnInterstitialRecordKey);
    return [NSString stringWithFormat:@"int=%d rtint=%d rec=%@ same=%d eq=%d rtmark=%d own=%d\nt=%@\nrt=%@",
                                      InterstitialIsPresent(interstitial), InterstitialIsPresent(outer),
                                      record ? (record.boolValue ? @"Y" : @"N") : @"-",
                                      interstitial && outer == interstitial,
                                      interstitial && outer && [outer isEqual:interstitial],
                                      retweet && retweet != post && RetweetCarriesRetweeterMark(retweet),
                                      OwnInterstitial(post) != nil,
                                      ShortRichText(ObjectForSelectorIfResponds(interstitial, @selector(title))),
                                      ShortRichText(ObjectForSelectorIfResponds(outer, @selector(title)))];
}

BOOL BHTPostHasOwnInterstitial(id post) {
    return OwnInterstitial(post) != nil;
}

static BHTSensitiveFlags FlagsForOwnInterstitial(id post) {
    id interstitial = OwnInterstitial(post);
    return interstitial ? FlagsForInterstitialObject(interstitial) : 0;
}

// Flags of the post a cell shows: for a retweet only the retweeted original
// and what it links to, X's warning over its media included when it's the
// original's own; otherwise everything the view model links to, X's warning
// included. Read as X says it, with warnings hidden or not.
static BHTSensitiveFlags FlagsForViewModel(id viewModel) {
    BOOL wasReading = BHTReadingRawSensitivity;
    BHTReadingRawSensitivity = YES;
    NSArray* objects = ObjectsLinkedFrom(viewModel);
    id original = RetweetedOriginal(objects);
    if (original) {
        objects = ObjectsLinkedFrom(original);
    }

    // A post a retweet carries (X links it back to the retweet) is an
    // original too.
    BOOL throughRetweet = original != nil;
    for (id object in objects) {
        if (throughRetweet) {
            break;
        }
        throughRetweet = IsPostModel(object) && ObjectForSelectorIfResponds(object, @selector(retweetingStatus));
    }

    BHTSensitiveFlags flags = 0;
    for (id object in objects) {
        flags |= FlagsForObject(object);
        flags |= throughRetweet ? FlagsForOwnInterstitial(object) : FlagsForInterstitial(object);
    }
    BHTReadingRawSensitivity = wasReading;
    return flags;
}

// The author of any of `objects` with X's sensitive-media profile warning.
static BOOL AuthorIsMarked(NSArray* objects) {
    SEL typeSelector = @selector(profileInterstitialType);
    for (id object in objects) {
        id author = ObjectForSelectorIfResponds(object, @selector(fromUser));
        char returnType = ReturnTypeForSelector(author, typeSelector);
        if (returnType == 'q' || returnType == 'l' || returnType == 'i') {
            if (BHTIsSensitiveMediaInterstitialType(((long long (*)(id, SEL))objc_msgSend)(author, typeSelector))) {
                return YES;
            }
        }
    }
    return NO;
}

// The post a view model shows (for a retweet, its original) is by an account
// X marks as sensitive. Read as X says it.
static BOOL ViewModelAuthorIsMarked(id viewModel) {
    BOOL wasReading = BHTReadingRawSensitivity;
    BHTReadingRawSensitivity = YES;
    NSArray* objects = ObjectsLinkedFrom(viewModel);
    id original = RetweetedOriginal(objects);
    BOOL marked = AuthorIsMarked(original ? ObjectsLinkedFrom(original) : objects);
    BHTReadingRawSensitivity = wasReading;
    return marked;
}

// The model of the post a view model shows (for a retweet, its original).
static id ShownPostModel(id viewModel) {
    NSArray* objects = ObjectsLinkedFrom(viewModel);
    id original = RetweetedOriginal(objects);
    for (id object in original ? ObjectsLinkedFrom(original) : objects) {
        if (IsPostModel(object)) {
            return object;
        }
    }
    return nil;
}

static BOOL PostHasMedia(id post) {
    NSArray* media = ObjectForSelectorIfResponds(post, @selector(representedMediaEntities));
    if ([media isKindOfClass:NSArray.class] && media.count > 0) {
        return YES;
    }
    id entities = ObjectForSelectorIfResponds(post, @selector(entities));
    NSArray* entityMedia = ObjectForSelectorIfResponds(entities, @selector(media));
    return [entityMedia isKindOfClass:NSArray.class] && entityMedia.count > 0;
}

// What X shows people who aren't logged in of the post a view model shows
// (BHTLoggedOutCheck), for a post with photos or videos by an account that
// isn't protected (whose posts no logged-out viewer sees anyway). Unknown
// for any other post.
static BHTLoggedOutVerdict LoggedOutVerdictForViewModel(id viewModel, BOOL startLookup) {
    if (!viewModel) {
        return BHTLoggedOutVerdictUnknown;
    }
    BOOL wasReading = BHTReadingRawSensitivity;
    BHTReadingRawSensitivity = YES;
    id post = ShownPostModel(viewModel);
    long long statusID = BHTSafeLongLong(post, @selector(statusID));
    id author = ObjectForSelectorIfResponds(post, @selector(fromUser));
    BOOL eligible = statusID > 0 && PostHasMedia(post) && !BoolForSelectorIfResponds(author, @selector(protectedUser));
    BHTReadingRawSensitivity = wasReading;
    return eligible ? [BHTLoggedOutCheck verdictForStatusID:statusID startLookup:startLookup]
                    : BHTLoggedOutVerdictUnknown;
}

// Flags of the post a view model shows, with two marks X doesn't put on
// the post itself for a viewer who displays sensitive media:
// - its author's sensitive account: an account X marks as sensitive has its
//   media warned about as a whole (on the web, and in the app for viewers
//   who don't display sensitive media), while its posts may come with no
//   mark of their own;
// - X hiding the post from logged-out viewers: posts X labels itself (adult
//   content, for instance) come with no mark at all, looked up once each
//   (BHTLoggedOutCheck, only for posts with photos or videos and nothing
//   else to go on).
static BHTSensitiveFlags FlagsWithAuthorForViewModel(id viewModel) {
    BHTSensitiveFlags flags = FlagsForViewModel(viewModel);
    if (!(flags & BHTSensitiveFlagged) &&
        (ViewModelAuthorIsMarked(viewModel) ||
         LoggedOutVerdictForViewModel(viewModel, YES) == BHTLoggedOutVerdictHidden)) {
        flags |= BHTSensitiveFlagged;
    }
    return flags;
}

// Any mark the post a view model shows carries (for a retweet, its
// original), its author's sensitive account included, as the highlight sees
// it. For the registered places (SensitiveWarnings.x), where every such post
// gets X's warning. Read as X says it.
BOOL BHTViewModelCarriesSensitiveMark(id viewModel) {
    return viewModel && (FlagsWithAuthorForViewModel(viewModel) & BHTSensitiveFlagged);
}

// The kinds of sensitive content the post a view model shows carries, as
// the highlight colors them, for the warnings made in registered places
// (SensitiveWarnings.x).
void BHTViewModelSensitiveKinds(id viewModel, BOOL* adult, BOOL* violence) {
    BHTSensitiveFlags flags = viewModel ? FlagsForViewModel(viewModel) : 0;
    if (adult) {
        *adult = (flags & BHTSensitiveAdultContent) != 0;
    }
    if (violence) {
        *violence = (flags & BHTSensitiveGraphicViolence) != 0;
    }
}

// For "Judge retweets by the original post" (SensitiveWarnings.x): the post
// a view model shows is a retweet, found the way the highlight finds it, and
// the retweeted original carries no mark of its own (its flags, its media's
// labels, a warning over its media that's its own, its author's account, X
// hiding it from logged-out viewers when that's already known). Read as X
// says it.
BOOL BHTViewModelShowsRetweetOfUnflaggedPost(id viewModel) {
    if (!viewModel) {
        return NO;
    }
    BOOL wasReading = BHTReadingRawSensitivity;
    BHTReadingRawSensitivity = YES;
    BOOL clean = NO;
    id original = RetweetedOriginal(ObjectsLinkedFrom(viewModel));
    if (original) {
        NSArray* objects = ObjectsLinkedFrom(original);
        clean = !AuthorIsMarked(objects);
        for (id object in objects) {
            if (!clean) {
                break;
            }
            if (FlagsForObject(object) || FlagsForOwnInterstitial(object)) {
                clean = NO;
            }
        }
    }
    BHTReadingRawSensitivity = wasReading;
    // Only an answer already there: this runs for retweets whatever the
    // highlight and the places do, so it never starts a lookup itself.
    if (clean && LoggedOutVerdictForViewModel(viewModel, NO) == BHTLoggedOutVerdictHidden) {
        clean = NO;
    }
    return clean;
}

// Several categories can apply at once; the most severe one picks the color.
static BHTSensitiveVerdict VerdictForFlags(BHTSensitiveFlags flags) {
    if (!(flags & BHTSensitiveFlagged)) {
        return BHTSensitiveVerdictNotSensitive;
    }
    if (flags & BHTSensitiveGraphicViolence) {
        return BHTSensitiveVerdictGraphicViolence;
    }
    if (flags & BHTSensitiveAdultContent) {
        return BHTSensitiveVerdictAdultContent;
    }
    if (flags & BHTSensitiveOther) {
        return BHTSensitiveVerdictOther;
    }
    return BHTSensitiveVerdictUnspecified;
}

static UIView* StatusViewForCell(T1StatusCell* cell) {
    return [cell respondsToSelector:@selector(statusView)] ? cell.statusView : nil;
}

static BHTSensitiveVerdict VerdictForStatusView(UIView* statusView) {
    id viewModel = ObjectForSelectorIfResponds(statusView, @selector(viewModel));
    if (!viewModel) {
        return BHTSensitiveVerdictUnknown;
    }
    return VerdictForFlags(FlagsWithAuthorForViewModel(viewModel));
}

// MARK: - Drawing

static BOOL ViewPaintsOwnBackground(UIView* view) {
    UIColor* color = view.backgroundColor;
    if (color && CGColorGetAlpha(color.CGColor) > 0.01) {
        return YES;
    }

    CGColorRef layerColor = view.layer.backgroundColor;
    if (layerColor && CGColorGetAlpha(layerColor) > 0.01) {
        return YES;
    }

    // Custom drawing can fill the whole view without any background color.
    return [view.class instanceMethodForSelector:@selector(drawRect:)] !=
           [UIView instanceMethodForSelector:@selector(drawRect:)];
}

static CALayer* SensitiveHighlightLayer(T1StatusCell* cell, BOOL createIfNeeded) {
    CALayer* layer = objc_getAssociatedObject(cell, SensitiveHighlightLayerKey);
    if (layer || !createIfNeeded) {
        return layer;
    }

    layer = [CALayer layer];
    layer.name = @"BHTSensitiveHighlight";
    // No implicit fades when cells are reused or resized while scrolling.
    layer.actions = @{
        @"bounds": NSNull.null,
        @"position": NSNull.null,
        @"backgroundColor": NSNull.null,
        @"hidden": NSNull.null,
        @"sublayers": NSNull.null,
        @"onOrderIn": NSNull.null,
        @"onOrderOut": NSNull.null,
    };
    layer.hidden = YES;
    objc_setAssociatedObject(cell, SensitiveHighlightLayerKey, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return layer;
}

// The tint has to sit above whatever paints the row's background and below
// the tweet's content. Backgrounds can be painted by the status view itself or
// by a view behind it (the cell, its content view, a solid color sibling), so:
// when the status view paints its own background the tint goes at the bottom
// of the status view's layer, otherwise directly beneath the status view.
static void PlaceHighlightLayer(CALayer* layer, T1StatusCell* cell, UIView* statusView) {
    CALayer* hostLayer;
    CALayer* referenceLayer = nil;
    CGRect frame;

    if (!statusView) {
        hostLayer = cell.contentView.layer;
        frame = cell.contentView.bounds;
    } else if (ViewPaintsOwnBackground(statusView) || !statusView.superview) {
        hostLayer = statusView.layer;
        frame = statusView.bounds;
    } else {
        hostLayer = statusView.superview.layer;
        referenceLayer = statusView.layer;
        frame = statusView.superview.bounds;
    }

    BOOL placed = NO;
    if (layer.superlayer == hostLayer) {
        NSArray<CALayer*>* siblings = hostLayer.sublayers;
        NSUInteger index = [siblings indexOfObjectIdenticalTo:layer];
        if (referenceLayer) {
            NSUInteger referenceIndex = [siblings indexOfObjectIdenticalTo:referenceLayer];
            placed = referenceIndex != NSNotFound && index + 1 == referenceIndex;
        } else {
            placed = index == 0;
        }
    }

    if (!placed) {
        [layer removeFromSuperlayer];
        if (referenceLayer) {
            [hostLayer insertSublayer:layer below:referenceLayer];
        } else {
            [hostLayer insertSublayer:layer atIndex:0];
        }
    }

    layer.frame = frame;
}

// A nil color hides the highlight.
static void UpdateHighlightLayer(T1StatusCell* cell, UIView* statusView, UIColor* color) {
    CALayer* layer = SensitiveHighlightLayer(cell, color != nil);
    if (!layer) {
        return;
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    layer.hidden = color == nil;
    if (color) {
        PlaceHighlightLayer(layer, cell, statusView);
        layer.backgroundColor = [color resolvedColorWithTraitCollection:cell.traitCollection].CGColor;
    }
    [CATransaction commit];
}

// Debug aid: a strip on the leading edge of every tweet showing what the
// detection decided. Red is sensitive (any kind), green is not, yellow means
// there was nothing to inspect. No strip at all means the cell never reached
// this file.
// The marks the post a cell shows carries (its original's for a retweet):
// RT for a retweet, ps its flag, fa its media's labels, int its warning
// object (present/exists), tomb a tombstone X sent, type its author's
// account, t the warning's title.
static NSString* CellDebugSummary(id viewModel) {
    if (!viewModel) {
        return @"vm=nil";
    }
    BOOL wasReading = BHTReadingRawSensitivity;
    BHTReadingRawSensitivity = YES;
    NSArray* objects = ObjectsLinkedFrom(viewModel);
    id original = RetweetedOriginal(objects);
    if (original) {
        objects = ObjectsLinkedFrom(original);
    }
    id post = nil;
    for (id object in objects) {
        if (IsPostModel(object)) {
            post = object;
            break;
        }
    }
    id interstitial = objectIvar(post, "_imageInterstitial");
    id author = ObjectForSelectorIfResponds(post, @selector(fromUser));
    SEL typeSelector = @selector(profileInterstitialType);
    char typeReturn = ReturnTypeForSelector(author, typeSelector);
    long long type = (typeReturn == 'q' || typeReturn == 'l' || typeReturn == 'i')
                         ? ((long long (*)(id, SEL))objc_msgSend)(author, typeSelector)
                         : -1;
    BOOL tombstone = ObjectForSelectorIfResponds(post, @selector(outerTombstoneRichText)) != nil ||
                     ObjectForSelectorIfResponds(post, @selector(innerTombstoneRichText)) != nil;
    // lo: what X shows logged-out viewers (H hidden, V shown, ? being
    // looked up, - not looked up or not a post that is).
    static NSString* const loggedOutMarks[] = {@"-", @"?", @"V", @"H"};
    BHTLoggedOutVerdict loggedOut = LoggedOutVerdictForViewModel(viewModel, NO);
    NSString* summary = [NSString
        stringWithFormat:@"%@ps=%d fa=%d int=%d/%d tomb=%d type=%lld lo=%@\nt=%@", original ? @"RT " : @"",
                         BoolForSelectorIfResponds(post, @selector(isPossiblySensitive)),
                         BoolForSelectorIfResponds(post, @selector(hasSensitiveMediaWarningsFlaggedByAuthor)),
                         InterstitialIsPresent(interstitial), interstitial != nil, tombstone, type,
                         loggedOut >= 0 && loggedOut <= BHTLoggedOutVerdictHidden ? loggedOutMarks[loggedOut] : @"-",
                         ShortRichText(ObjectForSelectorIfResponds(interstitial, @selector(title)))];
    BHTReadingRawSensitivity = wasReading;
    return post ? summary : [NSString stringWithFormat:@"no post (%@)", NSStringFromClass([viewModel class])];
}

static const void* SensitiveDebugLabelKey = &SensitiveDebugLabelKey;

static void UpdateDebugLabel(T1StatusCell* cell, BOOL show, id viewModel) {
    UILabel* label = objc_getAssociatedObject(cell, SensitiveDebugLabelKey);
    if (!show) {
        label.hidden = YES;
        return;
    }
    if (!label) {
        label = [[UILabel alloc] init];
        label.numberOfLines = 2;
        label.font = [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightRegular];
        label.textColor = UIColor.whiteColor;
        label.backgroundColor = [UIColor colorWithWhite:0 alpha:0.65];
        label.textAlignment = NSTextAlignmentRight;
        label.userInteractionEnabled = NO;
        objc_setAssociatedObject(cell, SensitiveDebugLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    UIView* container = cell.contentView;
    if (label.superview != container) {
        [container addSubview:label];
    } else if (container.subviews.lastObject != label) {
        [container bringSubviewToFront:label];
    }
    NSString* text = CellDebugSummary(viewModel);
    if (![label.text isEqualToString:text]) {
        label.text = text;
    }
    CGFloat width = MIN(260, MAX(0, CGRectGetWidth(container.bounds) - 12));
    CGSize size = [label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
    CGRect frame = CGRectMake(CGRectGetWidth(container.bounds) - MIN(width, size.width) - 4, 2,
                              MIN(width, size.width), size.height);
    if (!CGRectEqualToRect(label.frame, frame)) {
        label.frame = frame;
    }
    label.hidden = NO;
}

static void UpdateDebugMarker(T1StatusCell* cell, BOOL show, BHTSensitiveVerdict verdict) {
    UIView* marker = objc_getAssociatedObject(cell, SensitiveDebugMarkerKey);
    if (!show) {
        marker.hidden = YES;
        return;
    }

    if (!marker) {
        marker = [[UIView alloc] init];
        marker.userInteractionEnabled = NO;
        objc_setAssociatedObject(cell, SensitiveDebugMarkerKey, marker, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    UIView* container = cell.contentView;
    if (marker.superview != container) {
        [container addSubview:marker];
    } else if (container.subviews.lastObject != marker) {
        [container bringSubviewToFront:marker];
    }

    if (VerdictIsSensitive(verdict)) {
        marker.backgroundColor = UIColor.systemRedColor;
    } else if (verdict == BHTSensitiveVerdictNotSensitive) {
        marker.backgroundColor = UIColor.systemGreenColor;
    } else {
        marker.backgroundColor = UIColor.systemYellowColor;
    }
    marker.frame = CGRectMake(0, 0, 6, container.bounds.size.height);
    marker.hidden = NO;
}

static void UpdateSensitiveHighlight(T1StatusCell* cell) {
    if (!cell) {
        return;
    }

    [TrackedStatusCells() addObject:cell];

    BOOL enabled = [BHTSettings boolForKey:kHighlightSensitiveTweetsKey];
    BOOL debug = [BHTSettings boolForKey:kHighlightSensitiveTweetsDebugKey];
    UIView* statusView = StatusViewForCell(cell);
    BHTSensitiveVerdict verdict = (enabled || debug) ? VerdictForStatusView(statusView)
                                                     : BHTSensitiveVerdictUnknown;

    UpdateHighlightLayer(cell, statusView, enabled ? HighlightColorForVerdict(verdict) : nil);
    UpdateDebugMarker(cell, debug, verdict);
    UpdateDebugLabel(cell, debug, debug ? ObjectForSelectorIfResponds(statusView, @selector(viewModel)) : nil);
}

// Quoted tweets bring status views of their own inside the cell; only the
// cell's own status view decides how the cell looks.
static void UpdateSensitiveHighlightForStatusView(UIView* statusView) {
    Class cellClass = objc_getClass("T1StatusCell");
    for (UIView* view = statusView.superview; view; view = view.superview) {
        if (![view isKindOfClass:cellClass]) {
            continue;
        }

        T1StatusCell* cell = (T1StatusCell*)view;
        if (StatusViewForCell(cell) == statusView) {
            UpdateSensitiveHighlight(cell);
        }
        return;
    }
}

void applySensitiveHighlightSetting(void) {
    for (T1StatusCell* cell in TrackedStatusCells().allObjects) {
        UpdateSensitiveHighlight(cell);
    }
}

// Whether a retweet's original came with a warning over its media of its
// own (its bundle's), for OwnInterstitial.
%hook TFNTwitterStatus

- (id)initWithStatusBundle:(id)bundle {
    self = %orig;
    id original = self ? objectIvar(self, "_retweetedStatus") : nil;
    id originalBundle = ObjectForSelectorIfResponds(bundle, @selector(retweetedTweet));
    if (original && original != self && originalBundle) {
        BOOL own = InterstitialIsPresent(ObjectForSelectorIfResponds(originalBundle, @selector(imageInterstitial)));
        objc_setAssociatedObject(original, OwnInterstitialRecordKey, @(own), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return self;
}

%end

%hook T1StatusCell

- (void)prepareForReuse {
    %orig;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    SensitiveHighlightLayer(self, NO).hidden = YES;
    [CATransaction commit];
}

- (void)layoutSubviews {
    %orig;
    UpdateSensitiveHighlight(self);
}

%end

%hook T1StandardStatusView

- (void)setViewModel:(id)viewModel options:(unsigned long long)options account:(id)account {
    %orig;
    UpdateSensitiveHighlightForStatusView(self);
}

%end

%hook T1ConversationFocalStatusView

- (void)setViewModel:(id)viewModel options:(unsigned long long)options account:(id)account {
    %orig;
    UpdateSensitiveHighlightForStatusView(self);
}

%end

// Cells laid out before X's logged-out answer came are restyled once it
// does; answers arriving together restyle them once.
static BOOL HighlightRefreshScheduled;

%ctor {
    %init;

    [NSNotificationCenter.defaultCenter addObserverForName:BHTLoggedOutCheckDidFinishNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification* notification) {
                                                    if (HighlightRefreshScheduled) {
                                                        return;
                                                    }
                                                    HighlightRefreshScheduled = YES;
                                                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                                                                 (int64_t)(0.3 * NSEC_PER_SEC)),
                                                                   dispatch_get_main_queue(), ^{
                                                                       HighlightRefreshScheduled = NO;
                                                                       applySensitiveHighlightSetting();
                                                                   });
                                                }];
}
