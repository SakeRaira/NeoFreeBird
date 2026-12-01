//
//  SensitiveWarnings.x
//  NeoFreeBird (fork)
//
//  Sensitive warnings beyond upstream's "hide sensitive warnings" hooks
//  (Hooks/FeatureSwitches, left as upstream writes them): the other view
//  models a timeline shows a post through, a profile's notice, registered
//  places (BHTSensitiveZones) bringing the warnings back or taking them away
//  live, and retweets judged by their original post.
//
//  Upstream's hooks read the setting; inside a registered place, and while
//  the highlight reads what X itself says, that read answers "off" (the
//  BHTSettings hook below), so they follow places without changes of their
//  own. Pages showing the setting read what's stored.
//

#import "Hooks/FeatureSwitches/FeatureSwitches.h"

// Timelines in 12.45 show the post through other view models (a Swift
// adapter, URT timeline items, translated posts), each answering these
// checks itself, so with only TFNTwitterStatus covered a timeline still
// drew the "may contain sensitive content, change settings" tombstone where
// the opened post showed the media.

// MARK: - Retweets judged by the original post

// X gives a retweet the warning of the account that retweeted it (an account
// X considers sensitive has the mark on everything it posts, retweets
// included), even over a post that carries no mark of its own. The mark can
// sit on the retweet or reach the original it shows (X copies the retweet's
// warning over the media onto an original that came without one), and the
// media's overlay is decided from either. With "Judge retweets by the original post" on, a
// post shown through a retweet whose original has no sensitive mark (its own
// flag, its media's, or its author's flag or account) gets no warning: the
// checks below answer no, and an overlay drawn anyway is opened the way the
// Show button would (below), unless X asks for age verification to show it.
// A warning is never added.

BOOL BHTViewModelShowsRetweetOfUnflaggedPost(id viewModel);
BOOL BHTViewModelCarriesSensitiveMark(id viewModel);
void BHTViewModelSensitiveKinds(id viewModel, BOOL* adult, BOOL* violence);
BOOL BHTPostHasOwnInterstitial(id post);
NSString* BHTOwnInterstitialDebugDescription(id post);

static BOOL JudgeRetweetsByOriginal(void) {
    return [BHTSettings boolForKey:@"sensitive_by_original_post"];
}

// Set while an original's own marks are read: its checks go through the
// hooks below too, and then answer as X would.
static __thread BOOL ReadingOwnMarks;

static Class StatusClass(void) {
    static Class statusClass;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        statusClass = objc_getClass("TFNTwitterStatus");
    });
    return statusClass;
}

static id InnerModel(id model) {
    for (NSString* name in @[@"statusViewModel", @"tweet", @"status"]) {
        id inner = BHTSafeObject(model, NSSelectorFromString(name));
        if (inner && inner != model) {
            return inner;
        }
    }
    return nil;
}

// The post a model shows: the TFNTwitterStatus itself, or the one a view
// model wraps, up to three deep.
static id StatusBehind(id model) {
    Class statusClass = StatusClass();
    for (NSUInteger depth = 0; model && statusClass && depth < 4; depth++) {
        if ([model isKindOfClass:statusClass]) {
            return model;
        }
        model = InnerModel(model);
    }
    return nil;
}

// A moderation label on any of the post's media (adult content, violence...).
// The label object can exist with every category off.
static BOOL MediaHasWarning(id post) {
    NSArray* media = BHTSafeObject(BHTSafeObject(post, @selector(entities)), @selector(media));
    if (![media isKindOfClass:NSArray.class]) {
        return NO;
    }
    for (id item in media) {
        id warning = BHTSafeObject(item, @selector(sensitiveMediaWarning));
        if (!warning) {
            continue;
        }
        if (![warning respondsToSelector:@selector(hasAnyWarning)] || BHTSafeBool(warning, @selector(hasAnyWarning))) {
            return YES;
        }
    }
    return NO;
}

// The caller holds ReadingOwnMarks. A warning over its media counts when
// it's the post's own, not its retweet's that X copies onto it
// (SensitiveHighlight.x). Read as X says it.
static BOOL PostHasSensitiveMark(id post) {
    BOOL wasReading = BHTReadingRawSensitivity;
    BHTReadingRawSensitivity = YES;
    id author = BHTSafeObject(post, @selector(fromUser));
    BOOL marked = BHTSafeBool(post, @selector(isPossiblySensitive)) ||
                  BHTSafeBool(post, @selector(hasSensitiveMediaWarningsFlaggedByAuthor)) || MediaHasWarning(post) ||
                  BHTPostHasOwnInterstitial(post) ||
                  BHTIsSensitiveMediaInterstitialType(BHTSafeLongLong(author, @selector(profileInterstitialType)));
    BHTReadingRawSensitivity = wasReading;
    return marked;
}

// The original post a model shows through a retweet (a TFNTwitterStatus),
// else nil: a retweet's original, or a post a retweet carries (X links such
// a post back to the retweet).
static id OriginalShownThroughRetweet(id model) {
    Class statusClass = StatusClass();
    for (NSUInteger depth = 0; model && statusClass && depth < 4; depth++) {
        if ([model isKindOfClass:statusClass]) {
            if (BHTSafeBool(model, @selector(isRetweet))) {
                id original = BHTSafeObject(model, @selector(retweetedStatus));
                return [original isKindOfClass:statusClass] && original != model ? original : nil;
            }
            return BHTSafeObject(model, @selector(retweetingStatus)) ? model : nil;
        }
        // A view model saying it's a retweet points to the original.
        if (BHTSafeBool(model, @selector(isRetweet))) {
            id original = StatusBehind(BHTSafeObject(model, @selector(representedStatus)));
            if (original) {
                return original;
            }
        }
        model = InnerModel(model);
    }
    return nil;
}

// Only judged with the original post in hand: anything else keeps X's answer.
// The highlight's way of finding a retweet's original first (it walks any
// object the model links to, a TFNTwitterStatus or not), then a post a
// retweet carries.
static BOOL IsRetweetOfUnmarkedPost(id model) {
    if (ReadingOwnMarks || !model || !JudgeRetweetsByOriginal()) {
        return NO;
    }
    ReadingOwnMarks = YES;
    BOOL clean = BHTViewModelShowsRetweetOfUnflaggedPost(model);
    if (!clean) {
        id original = OriginalShownThroughRetweet(model);
        clean = original && !PostHasSensitiveMark(original);
    }
    ReadingOwnMarks = NO;
    return clean;
}

__thread BOOL BHTReadingRawSensitivity;

// Warnings off altogether (outside the places that bring them back), or
// `model` a retweet judged by its original post.
static BOOL BHTHidesSensitiveWarningFor(id model) {
    if (BHTReadingRawSensitivity) {
        return NO;
    }
    return BHTSensitiveWarningsSuppressed() || IsRetweetOfUnmarkedPost(model);
}

// The judgement alone, for the posts upstream's hooks already hide when
// warnings are off altogether.
static BOOL HiddenByOriginalJudgement(id model) {
    return !BHTReadingRawSensitivity && IsRetweetOfUnmarkedPost(model);
}

// MARK: - Every sensitive post warned about in a registered place

// With the account set to display sensitive media, X sends no warning over
// the media of posts it labeled itself, and its "possibly sensitive" check
// covers only what the post's author flagged. Inside a registered place
// (with the account's setting read as off, below), every post that carries
// any sensitive mark the app can see (see BHTViewModelCarriesSensitiveMark)
// gets X's possibly-sensitive warning. With the account's setting off, X's
// own warnings already cover those and nothing changes.
static BOOL AccountDisplaysSensitiveMedia;
// Bumped when the place changes, and when X's logged-out answer about a post
// comes (BHTLoggedOutCheck); a post's answer is kept until then.
static NSUInteger ZoneMarkGeneration = 1;
static const void* ZoneMarkKey = &ZoneMarkKey;

static BOOL ZoneForcesWarningFor(id model) {
    if (!model || BHTReadingRawSensitivity || ReadingOwnMarks || !AccountDisplaysSensitiveMedia ||
        !BHTSensitiveZones.shared.forcesWarnings) {
        return NO;
    }
    NSArray* cached = objc_getAssociatedObject(model, ZoneMarkKey);
    if ([cached isKindOfClass:NSArray.class] && cached.count == 2 &&
        [cached[0] unsignedIntegerValue] == ZoneMarkGeneration) {
        return [cached[1] boolValue];
    }
    ReadingOwnMarks = YES;
    BOOL marked = BHTViewModelCarriesSensitiveMark(model);
    ReadingOwnMarks = NO;
    objc_setAssociatedObject(model, ZoneMarkKey, @[@(ZoneMarkGeneration), @(marked)],
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return marked;
}

// Such a post with photos or videos gets X's blurred overlay with its Show
// button, not the "may contain sensitive content, change settings"
// tombstone that has no way to see the post: X builds that overlay from
// the labels on the media, so media without a label of its own is given
// one while the photo view is set up (as the highlight tells the kind:
// adult content, violence, or just sensitive), and X's line saying the
// author labeled it says why it's warned about instead. Posts without
// media keep the tombstone.
static __thread __unsafe_unretained id ZoneWarningInUse;
static __thread BOOL ZoneWarningUsed;
static const void* ZoneOverlayKey = &ZoneOverlayKey;
// On a photo view whose carousel last gave its items the place's label.
static const void* ZoneCarouselKey = &ZoneCarouselKey;

// X's own label, made here once for each kind (just sensitive, adult
// content, violence, both); nil when X's label no longer works this way.
static id ZoneWarning(BOOL adult, BOOL violence) {
    static NSArray* warnings;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class warningClass = objc_getClass("TFSTwitterSensitiveMediaWarning");
        if (!warningClass || !class_getInstanceVariable(warningClass, "adultContent") ||
            !class_getInstanceVariable(warningClass, "graphicViolence") ||
            !class_getInstanceVariable(warningClass, "other")) {
            return;
        }
        // Its -init is Swift's stand-in for an initializer it doesn't have,
        // which stops the app; the label is only its three flags, so it's
        // made without one (all off) and the flags are set directly.
        NSMutableArray* made = [NSMutableArray array];
        for (NSUInteger kinds = 0; kinds < 4; kinds++) {
            id warning = [warningClass alloc];
            BOOL madeAdult = (kinds & 1) != 0;
            BOOL madeViolence = (kinds & 2) != 0;
            setBoolIvar(warning, "adultContent", madeAdult);
            setBoolIvar(warning, "graphicViolence", madeViolence);
            setBoolIvar(warning, "other", !madeAdult && !madeViolence);
            if (!warning || !BHTSafeBool(warning, @selector(hasAnyWarning))) {
                return;
            }
            [made addObject:warning];
        }
        warnings = [made copy];
    });
    NSUInteger index = (adult ? 1 : 0) | (violence ? 2 : 0);
    return index < warnings.count ? warnings[index] : nil;
}

static id ZoneWarningFor(id viewModel) {
    BOOL adult = NO;
    BOOL violence = NO;
    BOOL wasOwn = ReadingOwnMarks;
    ReadingOwnMarks = YES;
    BHTViewModelSensitiveKinds(viewModel, &adult, &violence);
    ReadingOwnMarks = wasOwn;
    return ZoneWarning(adult, violence);
}

// The post has photos or videos (for a retweet, its original's).
static BOOL ModelShowsMedia(id model) {
    for (NSUInteger depth = 0; model && depth < 4; depth++) {
        id media = BHTSafeObject(model, @selector(representedMediaEntities));
        if ([media isKindOfClass:NSArray.class]) {
            return [media count] > 0;
        }
        model = InnerModel(model);
    }
    return NO;
}

// For a post X should warn about in a place: "possibly sensitive" (X's
// tombstone) only when it has no media to lay the overlay over.
static BOOL ZoneWarnsWithTombstone(id model) {
    return !ModelShowsMedia(model) || !ZoneWarning(NO, NO);
}

// MARK: - The warnings setting, as viewing reads it

static NSString* const kWarningsSettingKey = @"disable_sensitive_tweet_warnings";
static __thread BOOL ReadingStoredSettings;

BOOL BHTBeginStoredSettingReads(void) {
    BOOL wasReading = ReadingStoredSettings;
    ReadingStoredSettings = YES;
    return wasReading;
}

void BHTEndStoredSettingReads(BOOL wasReading) {
    ReadingStoredSettings = wasReading;
}

BOOL BHTStoredSettingBool(NSString* key) {
    BOOL wasReading = BHTBeginStoredSettingReads();
    BOOL value = [BHTSettings boolForKey:key];
    BHTEndStoredSettingReads(wasReading);
    return value;
}

// "Hide sensitive warnings" reads as off inside a registered place and while
// the highlight reads what X itself says.
%hook BHTSettings

+ (BOOL)boolForKey:(NSString*)key {
    BOOL value = %orig;
    if (!value || ReadingStoredSettings || ![key isEqualToString:kWarningsSettingKey]) {
        return value;
    }
    if (BHTReadingRawSensitivity) {
        return NO;
    }
    BOOL wasReading = BHTBeginStoredSettingReads();
    BOOL suppressed = !BHTSensitiveZones.shared.forcesWarnings;
    BHTEndStoredSettingReads(wasReading);
    return suppressed;
}

%end

// A media overlay's post: the view model of the status view it's in (a
// cell's own, found through the cell; a quoted post's status view inside it
// is its own post and keeps its warnings).
static id OverlayStatusViewModel(UIView* overlay) {
    UIView* view = overlay.superview;
    for (NSUInteger depth = 0; view && depth < 24; depth++, view = view.superview) {
        id statusView = BHTSafeObject(view, @selector(statusView));
        if ([statusView isKindOfClass:UIView.class] && [overlay isDescendantOfView:statusView]) {
            return BHTSafeObject(statusView, @selector(viewModel));
        }
        if ([NSStringFromClass(view.class) hasSuffix:@"StatusView"]) {
            id viewModel = BHTSafeObject(view, @selector(viewModel));
            if (viewModel) {
                return viewModel;
            }
        }
    }
    return nil;
}

static BOOL BHTOverlayShowsRetweetOfUnmarkedPost(UIView* overlay) {
    return JudgeRetweetsByOriginal() && IsRetweetOfUnmarkedPost(OverlayStatusViewModel(overlay));
}

// MARK: - Debug readout over blurred media

static const void* SensitiveOverlayDebugLabelKey = &SensitiveOverlayDebugLabelKey;

// vm: the post's view model. rt: found by the highlight's walk (hl) and the
// original found by this file's (orig). Then the original's marks (flag,
// author's flag, media label, author's account type), its warning
// (BHTOwnInterstitialDebugDescription), and the outcome: judgement on,
// warning hidden, blur showing, X asking for age verification to show it.
static NSString* SensitiveOverlayDebugText(HFSensitiveTweetBlurredInterstitialView* overlay) {
    id viewModel = OverlayStatusViewModel(overlay);
    NSMutableArray<NSString*>* lines = [NSMutableArray array];
    [lines addObject:[NSString stringWithFormat:@"vm=%@", viewModel ? NSStringFromClass([viewModel class]) : @"nil"]];

    BOOL wasOwn = ReadingOwnMarks;
    BOOL wasRaw = BHTReadingRawSensitivity;
    ReadingOwnMarks = YES;
    BHTReadingRawSensitivity = YES;
    BOOL cleanByHighlight = viewModel && BHTViewModelShowsRetweetOfUnflaggedPost(viewModel);
    id original = viewModel ? OriginalShownThroughRetweet(viewModel) : nil;
    [lines addObject:[NSString stringWithFormat:@"rt hl=%d orig=%@", cleanByHighlight,
                                                original ? NSStringFromClass([original class]) : @"nil"]];
    if (original) {
        id author = BHTSafeObject(original, @selector(fromUser));
        [lines addObject:[NSString stringWithFormat:@"ps=%d fa=%d mw=%d type=%lld mark=%d",
                                                    BHTSafeBool(original, @selector(isPossiblySensitive)),
                                                    BHTSafeBool(original, @selector(hasSensitiveMediaWarningsFlaggedByAuthor)),
                                                    MediaHasWarning(original),
                                                    BHTSafeLongLong(author, @selector(profileInterstitialType)),
                                                    PostHasSensitiveMark(original)]];
        [lines addObject:BHTOwnInterstitialDebugDescription(original)];
    }
    BHTReadingRawSensitivity = wasRaw;
    ReadingOwnMarks = wasOwn;

    BOOL age = NO;
    id delegate = [overlay respondsToSelector:@selector(delegate)] ? overlay.delegate : nil;
    SEL ageSelector = @selector(blurViewRequiresAgeVerificationToRevealWithBlurView:);
    if ([delegate respondsToSelector:ageSelector]) {
        age = ((BOOL (*)(id, SEL, id))objc_msgSend)(delegate, ageSelector, overlay);
    }
    BOOL blurred = [overlay respondsToSelector:@selector(blurViewIsHidden)] && !overlay.blurViewIsHidden;
    [lines addObject:[NSString stringWithFormat:@"judge=%d hide=%d blur=%d age=%d", JudgeRetweetsByOriginal(),
                                                BHTOverlayShowsRetweetOfUnmarkedPost(overlay), blurred, age]];
    return [lines componentsJoinedByString:@"\n"];
}

static void BHTUpdateSensitiveOverlayDebug(HFSensitiveTweetBlurredInterstitialView* overlay) {
    UILabel* label = objc_getAssociatedObject(overlay, SensitiveOverlayDebugLabelKey);
    if (![BHTSettings boolForKey:@"highlight_sensitive_tweets_debug"]) {
        [label removeFromSuperview];
        return;
    }
    if (!label) {
        label = [[UILabel alloc] init];
        label.numberOfLines = 0;
        label.font = [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightRegular];
        label.textColor = UIColor.whiteColor;
        label.backgroundColor = [UIColor colorWithWhite:0 alpha:0.7];
        label.userInteractionEnabled = NO;
        objc_setAssociatedObject(overlay, SensitiveOverlayDebugLabelKey, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (label.superview != overlay) {
        [overlay addSubview:label];
    } else if (overlay.subviews.lastObject != label) {
        [overlay bringSubviewToFront:label];
    }
    NSString* text = SensitiveOverlayDebugText(overlay);
    if (![label.text isEqualToString:text]) {
        label.text = text;
    }
    CGFloat width = MAX(0, CGRectGetWidth(overlay.bounds) - 8);
    CGSize size = [label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)];
    CGRect frame = CGRectMake(4, 4, width, MIN(size.height, MAX(0, CGRectGetHeight(overlay.bounds) - 8)));
    if (!CGRectEqualToRect(label.frame, frame)) {
        label.frame = frame;
    }
}

// MARK: - Overlays of retweets judged by their original

// Upstream opens overlays when warnings are off altogether
// (BHTScheduleSensitiveMediaReveal); these are the ones left: warnings on
// here, and the post a retweet judged clean by its original.
static char JudgedOverlayRevealPendingKey;
static char JudgedOverlayButtonHiddenKey;

// X's own Show/Hide button, or nil until the overlay has created and
// attached it (found as upstream finds it).
static UIButton* OverlayRevealButton(HFSensitiveTweetBlurredInterstitialView* overlay) {
    UIButton* button = objectIvar(overlay, "$__lazy_storage_$_showOrHideMediaButton");
    if (![button isKindOfClass:UIButton.class] || ![button isDescendantOfView:overlay]) {
        return nil;
    }
    return button;
}

static BOOL OverlayJudgedClean(HFSensitiveTweetBlurredInterstitialView* overlay) {
    return !BHTSensitiveWarningsSuppressed() && BHTOverlayShowsRetweetOfUnmarkedPost(overlay);
}

static void UpdateJudgedOverlayButton(HFSensitiveTweetBlurredInterstitialView* overlay) {
    UIButton* button = OverlayRevealButton(overlay);
    if (!button) {
        return;
    }
    BOOL shouldHide = OverlayJudgedClean(overlay) && [overlay respondsToSelector:@selector(blurViewIsHidden)] &&
                      overlay.blurViewIsHidden;
    if (shouldHide && !button.hidden) {
        objc_setAssociatedObject(button, &JudgedOverlayButtonHiddenKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        button.hidden = YES;
    } else if (!shouldHide && objc_getAssociatedObject(button, &JudgedOverlayButtonHiddenKey)) {
        objc_setAssociatedObject(button, &JudgedOverlayButtonHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        button.hidden = NO;
    }
}

// Through X's own Show action, and never past X asking for age verification.
static void RevealJudgedOverlay(HFSensitiveTweetBlurredInterstitialView* overlay) {
    if (!overlay.window || overlay.hidden || !OverlayJudgedClean(overlay) ||
        ![overlay respondsToSelector:@selector(blurViewIsHidden)] || overlay.blurViewIsHidden ||
        ![overlay respondsToSelector:@selector(delegate)] ||
        ![overlay respondsToSelector:@selector(showOrHideMediaButtonPressed:)]) {
        return;
    }
    id delegate = overlay.delegate;
    SEL ageSelector = @selector(blurViewRequiresAgeVerificationToRevealWithBlurView:);
    if (![delegate respondsToSelector:ageSelector] ||
        ((BOOL (*)(id, SEL, id))objc_msgSend)(delegate, ageSelector, overlay)) {
        return;
    }
    UIButton* button = OverlayRevealButton(overlay);
    if (!button) {
        return;
    }
    [overlay showOrHideMediaButtonPressed:button];
    UpdateJudgedOverlayButton(overlay);
}

// After X has finished configuring the overlay and its delegate.
static void ScheduleJudgedOverlayReveal(HFSensitiveTweetBlurredInterstitialView* overlay) {
    if (!overlay.window || !OverlayJudgedClean(overlay) ||
        objc_getAssociatedObject(overlay, &JudgedOverlayRevealPendingKey)) {
        return;
    }
    objc_setAssociatedObject(overlay, &JudgedOverlayRevealPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak HFSensitiveTweetBlurredInterstitialView* weakOverlay = overlay;
    dispatch_async(dispatch_get_main_queue(), ^{
        HFSensitiveTweetBlurredInterstitialView* attached = weakOverlay;
        if (attached) {
            RevealJudgedOverlay(attached);
            objc_setAssociatedObject(attached, &JudgedOverlayRevealPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    });
}

// MARK: - View models

// The post itself; upstream's hooks on it hide the warnings when they're
// off altogether.
%hook TFNTwitterStatus

- (BOOL)hasImageInterstitial {
    return HiddenByOriginalJudgement(self) ? NO : %orig;
}

- (id)imageInterstitial {
    return HiddenByOriginalJudgement(self) ? nil : %orig;
}

- (id)innerImageInterstitial {
    return HiddenByOriginalJudgement(self) ? nil : %orig;
}

- (BOOL)isPossiblySensitiveViewModelForAccount:(id)account {
    if (HiddenByOriginalJudgement(self)) {
        return NO;
    }
    return ZoneForcesWarningFor(self) ? ZoneWarnsWithTombstone(self) : %orig;
}

// The raw flag, for a retweet judged by its original only: with warnings
// simply off, what X flagged stays readable (the highlight uses it).
- (BOOL)isPossiblySensitive {
    return !BHTSensitiveWarningsSuppressed() && HiddenByOriginalJudgement(self) ? NO : %orig;
}

- (BOOL)displaySensitiveContentAppealForAccount:(id)account {
    return BHTSensitiveWarningsSuppressed() ? NO : %orig;
}

%end

%hook T1TwitterCoreStatusViewModelAdapter

- (BOOL)isPossiblySensitiveViewModelForAccount:(id)account {
    if (BHTHidesSensitiveWarningFor(self)) {
        return NO;
    }
    return ZoneForcesWarningFor(self) ? ZoneWarnsWithTombstone(self) : %orig;
}

- (BOOL)displaySensitiveContentAppealForAccount:(id)account {
    return BHTSensitiveWarningsSuppressed() ? NO : %orig;
}

- (BOOL)hasImageInterstitial {
    return BHTHidesSensitiveWarningFor(self) ? NO : %orig;
}

- (id)imageInterstitial {
    return BHTHidesSensitiveWarningFor(self) ? nil : %orig;
}

- (id)innerImageInterstitial {
    return BHTHidesSensitiveWarningFor(self) ? nil : %orig;
}

%end

%hook T1TranslatedStatusViewModel

- (BOOL)isPossiblySensitiveViewModelForAccount:(id)account {
    if (BHTHidesSensitiveWarningFor(self)) {
        return NO;
    }
    return ZoneForcesWarningFor(self) ? ZoneWarnsWithTombstone(self) : %orig;
}

- (BOOL)displaySensitiveContentAppealForAccount:(id)account {
    return BHTSensitiveWarningsSuppressed() ? NO : %orig;
}

- (BOOL)hasImageInterstitial {
    return BHTHidesSensitiveWarningFor(self) ? NO : %orig;
}

- (id)imageInterstitial {
    return BHTHidesSensitiveWarningFor(self) ? nil : %orig;
}

- (id)innerImageInterstitial {
    return BHTHidesSensitiveWarningFor(self) ? nil : %orig;
}

%end

// TwitterURT.URTTimelineStatusItemViewModel
%hook _TtC10TwitterURT30URTTimelineStatusItemViewModel

- (BOOL)isPossiblySensitiveViewModelForAccount:(id)account {
    if (BHTHidesSensitiveWarningFor(self)) {
        return NO;
    }
    return ZoneForcesWarningFor(self) ? ZoneWarnsWithTombstone(self) : %orig;
}

- (BOOL)displaySensitiveContentAppealForAccount:(id)account {
    return BHTSensitiveWarningsSuppressed() ? NO : %orig;
}

- (BOOL)hasImageInterstitial {
    return BHTHidesSensitiveWarningFor(self) ? NO : %orig;
}

%end

// What the status view itself reads when choosing between media and the
// tombstone.
%hook TTAStatusViewCombinedViewModel

- (BOOL)isPossiblySensitive {
    if (BHTHidesSensitiveWarningFor(self)) {
        return NO;
    }
    return ZoneForcesWarningFor(self) ? ZoneWarnsWithTombstone(self) : %orig;
}

%end

// Inside a registered place (or while the location isn't known yet), the
// account's "Display media that may contain sensitive content"
// (display_sensitive_media) reads as off. X decides from it in the app
// whether posts it flags show their media without a warning (status view
// options in timelines and quotes, posts shared in chats), so with it on,
// warnings never came back in a place. The account's setting itself isn't
// changed.
//
// X also decides from it whether a sensitive account's profile opens behind
// its full-screen "This account may contain sensitive content, change your
// settings" notice, which has no way past it but the setting. Places only
// bring back the warnings over posts, so that decision reads the account's
// own setting.
static __thread BOOL ReadingProfileNoticeSetting;

%hook TFSTwitterSettings

- (BOOL)showSensitiveMedia {
    BOOL stored = %orig;
    AccountDisplaysSensitiveMedia = stored;
    if (ReadingProfileNoticeSetting) {
        return stored;
    }
    return BHTSensitiveZones.shared.forcesWarnings ? NO : stored;
}

%end

// The full-screen "This account may contain sensitive content" notice on a
// profile is its own content provider, shown in place of the profile's
// timelines. X steps it aside ("supersedes" it) when the viewer allows
// sensitive media; with warnings off the sensitive-media kinds go that way
// too. Other kinds (suspended, withheld, ...) are untouched.
static BOOL ProfileInterstitialIsSuppressedSensitive(id provider) {
    if (!BHTSensitiveWarningsSuppressed()) {
        return NO;
    }

    id viewModel = BHTSafeObject(provider, @selector(viewModel));
    long long type = BHTSafeLongLong(viewModel, @selector(interstitialType));
    SEL isSensitiveType = @selector(private_isSensitiveMediaInterstitialType:);
    if (!viewModel || ![provider respondsToSelector:isSensitiveType]) {
        return NO;
    }
    return ((BOOL (*)(id, SEL, long long))objc_msgSend)(provider, isSensitiveType, type);
}

%hook T1ProfileDisplayInterstitialedUserContentProvider

- (BOOL)private_shouldInterstitialBeSuperceded {
    return ProfileInterstitialIsSuppressedSensitive(self) ? YES : %orig;
}

- (BOOL)canBecomeCurrent {
    return ProfileInterstitialIsSuppressedSensitive(self) ? NO : %orig;
}

// Where X decides it: a sensitive kind of notice, the viewer not following
// the account, and the account's setting off (see TFSTwitterSettings).
- (BOOL)private_canInterstitialViewAppear {
    BOOL wasReading = ReadingProfileNoticeSetting;
    ReadingProfileNoticeSetting = YES;
    BOOL appears = %orig;
    ReadingProfileNoticeSetting = wasReading;
    return appears;
}

%end

// Whether warnings were off at the last change of place; -1 until known.
static int SensitiveWarningsWereSuppressed = -1;

// Overlays that have been on screen, so a change of place (BHTSensitiveZones)
// can blur or reveal the ones still showing.
static NSHashTable<HFSensitiveTweetBlurredInterstitialView*>* SensitiveMediaOverlays(void) {
    static NSHashTable* overlays;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        overlays = [NSHashTable weakObjectsHashTable];
    });
    return overlays;
}


// X's line saying the author labeled the media, replaced by why a place
// warns about it.
static void ShowZoneExplanation(HFSensitiveTweetBlurredInterstitialView* overlay) {
    UILabel* explanation = objectIvar(overlay, "$__lazy_storage_$_explanationLabel");
    NSString* text = [[BHTBundle sharedBundle] localizedStringForKey:@"SENSITIVE_ZONES_OVERLAY_EXPLANATION"];
    if ([explanation isKindOfClass:UILabel.class] && text.length > 0 && ![explanation.text isEqualToString:text]) {
        explanation.text = text;
    }
}

// An overlay over one item of a carousel given the place's label (see
// T1StatusPhotoVideoForwardView below). Those are built in Swift, past the
// view model hook, so they're found through the photo view they're in.
static BOOL OverlayInZoneCarousel(UIView* overlay) {
    Class photoViewClass = objc_getClass("T1StatusPhotoVideoForwardView");
    for (UIView* view = overlay.superview; view && photoViewClass; view = view.superview) {
        if ([view isKindOfClass:photoViewClass]) {
            return objc_getAssociatedObject(view, ZoneCarouselKey) != nil;
        }
    }
    return NO;
}

%hook HFSensitiveTweetBlurredInterstitialView

- (void)didMoveToWindow {
    %orig;
    if (self.window) {
        [SensitiveMediaOverlays() addObject:self];
        if (SensitiveWarningsWereSuppressed < 0) {
            SensitiveWarningsWereSuppressed = BHTSensitiveWarningsSuppressed() ? 1 : 0;
        }
    }
    UpdateJudgedOverlayButton(self);
    ScheduleJudgedOverlayReveal(self);
}

- (void)layoutSubviews {
    %orig;
    if (OverlayInZoneCarousel(self)) {
        ShowZoneExplanation(self);
    }
    UpdateJudgedOverlayButton(self);
    BHTUpdateSensitiveOverlayDebug(self);
}

- (void)setViewModel:(id)viewModel {
    %orig;
    if (viewModel && objc_getAssociatedObject(viewModel, ZoneOverlayKey)) {
        ShowZoneExplanation(self);
    }
}

- (void)setBlurViewIsHidden:(BOOL)hidden {
    %orig;
    UpdateJudgedOverlayButton(self);
    if (!hidden) {
        ScheduleJudgedOverlayReveal(self);
    }
}

%end

// X remembers, for the session, every post whose sensitive media was shown
// (by its Show button, which the automatic reveal above also goes through),
// and opens those posts revealed wherever they appear again. One store per
// account; tracked so it can be emptied.
static NSHashTable* SensitiveRevealedContentStores(void) {
    static NSHashTable* stores;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        stores = [NSHashTable weakObjectsHashTable];
    });
    return stores;
}

// The field a media item keeps its label in (TFSTwitterEntityMedia's
// sensitiveMediaWarning); NULL when X no longer keeps it that way.
static Ivar MediaWarningIvar(void) {
    static Ivar ivar;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class mediaClass = objc_getClass("TFSTwitterEntityMedia");
        Ivar found = mediaClass ? class_getInstanceVariable(mediaClass, "sensitiveMediaWarning") : NULL;
        const char* type = found ? ivar_getTypeEncoding(found) : NULL;
        if (type && type[0] == '@') {
            ivar = found;
        }
    });
    return ivar;
}

// The photo view setting up a post X should warn about in a place: its
// media without a label of its own read as labeled while it builds the
// overlay.
%hook T1StatusPhotoVideoForwardView

// Several photos or videos side by side (the carousel) get an overlay over
// each item, as X does for media it labeled itself, and X then hides the
// single overlay over the whole view; without one per item, that single
// overlay covered the middle and the items showed past its edges. The
// carousel builds them in Swift from the label stored on each item, which
// the reading hook below doesn't reach, so while it sets up, each item
// without a label of its own holds the place's label in that field, and
// gets its own value back right after.
- (void)_t1_setupCarouselSensitiveOverlays {
    id viewModel = BHTSafeObject(self, @selector(viewModel));
    id warning = ZoneForcesWarningFor(viewModel) ? ZoneWarningFor(viewModel) : nil;
    Ivar ivar = warning ? MediaWarningIvar() : NULL;
    Class mediaClass = objc_getClass("TFSTwitterEntityMedia");
    NSArray* media = ivar ? BHTSafeObject(viewModel, @selector(representedMediaEntities)) : nil;

    NSMutableArray* lentItems = [NSMutableArray array];
    NSPointerArray* ownValues =
        [NSPointerArray pointerArrayWithOptions:NSPointerFunctionsOpaqueMemory | NSPointerFunctionsOpaquePersonality];
    if ([media isKindOfClass:NSArray.class]) {
        for (id item in media) {
            if (!mediaClass || ![item isKindOfClass:mediaClass]) {
                continue;
            }
            // Swift's own field, written as is: its value goes back exactly as
            // it was, so what it holds is never retained or released here.
            void** field = (void**)((uint8_t*)(__bridge void*)item + ivar_getOffset(ivar));
            __unsafe_unretained id own = (__bridge id)*field;
            if (own && BHTSafeBool(own, @selector(hasAnyWarning))) {
                continue;
            }
            [lentItems addObject:item];
            [ownValues addPointer:*field];
            *field = (__bridge void*)warning;
        }
    }

    @try {
        %orig;
    } @finally {
        for (NSUInteger index = 0; index < lentItems.count; index++) {
            void** field = (void**)((uint8_t*)(__bridge void*)lentItems[index] + ivar_getOffset(ivar));
            *field = [ownValues pointerAtIndex:index];
        }
    }
    objc_setAssociatedObject(self, ZoneCarouselKey, lentItems.count > 0 ? @YES : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)setViewModel:(id)viewModel
                  options:(unsigned long long)options
                  account:(id)account
            scribeContext:(id)scribeContext
           attachmentType:(unsigned long long)attachmentType
              displayType:(long long)displayType {
    id warning = ZoneForcesWarningFor(viewModel) ? ZoneWarningFor(viewModel) : nil;
    id savedWarning = ZoneWarningInUse;
    BOOL savedUsed = ZoneWarningUsed;
    ZoneWarningInUse = warning;
    ZoneWarningUsed = NO;
    @try {
        %orig;
    } @finally {
        ZoneWarningInUse = savedWarning;
        ZoneWarningUsed = savedUsed;
    }
}

%end

%hook TFSTwitterEntityMedia

- (id)sensitiveMediaWarning {
    id warning = %orig;
    if (!ZoneWarningInUse || BHTReadingRawSensitivity) {
        return warning;
    }
    if (warning && BHTSafeBool(warning, @selector(hasAnyWarning))) {
        return warning;
    }
    ZoneWarningUsed = YES;
    return ZoneWarningInUse;
}

%end

%hook HFSensitiveTweetBlurredInterstitialViewModel

- (id)initWithWarnings:(id)warnings {
    self = %orig;
    if (self && ZoneWarningUsed) {
        objc_setAssociatedObject(self, ZoneOverlayKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return self;
}

%end

%hook T1StatusAttachmentSensitiveContentRevealedContentStore

- (instancetype)init {
    self = %orig;
    if (self) {
        [SensitiveRevealedContentStores() addObject:self];
    }
    return self;
}

%end

static void BHTForgetRevealedSensitiveContent(void) {
    for (id store in SensitiveRevealedContentStores().allObjects) {
        NSMutableSet* revealed = objectIvar(store, "_revealedSet");
        if ([revealed isKindOfClass:NSMutableSet.class]) {
            [revealed removeAllObjects];
        }
    }
}

// Blurs one overlay again through its own Hide action, so the media and X's
// bookkeeping follow; an overlay whose button was never built is set directly.
static void BHTConcealSensitiveMedia(HFSensitiveTweetBlurredInterstitialView* overlay) {
    if (![overlay respondsToSelector:@selector(blurViewIsHidden)] || !overlay.blurViewIsHidden) {
        return;
    }

    UIButton* button = OverlayRevealButton(overlay);
    if (button && [overlay respondsToSelector:@selector(showOrHideMediaButtonPressed:)]) {
        [overlay showOrHideMediaButtonPressed:button];
    } else if ([overlay respondsToSelector:@selector(setBlurViewIsHidden:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(overlay, @selector(setBlurViewIsHidden:), NO);
    }
}

// Entering a registered place resets every sensitive image to hidden: the
// ones revealed automatically and the ones shown by hand, on screen or
// scrolled away, and X's memory of them, so they come back blurred too. A
// Show tapped after that is left alone. Leaving reveals them again. Tweets
// laid out while warnings were off have no overlay at all, so those only pick
// up a warning once they are shown again.
static void BHTApplySensitiveZoneChange(void) {
    ZoneMarkGeneration++;
    BOOL suppressed = BHTSensitiveWarningsSuppressed();
    BOOL warningsCameBack = SensitiveWarningsWereSuppressed == 1 && !suppressed;
    SensitiveWarningsWereSuppressed = suppressed ? 1 : 0;

    if (warningsCameBack) {
        BHTForgetRevealedSensitiveContent();
    }

    for (HFSensitiveTweetBlurredInterstitialView* overlay in SensitiveMediaOverlays().allObjects) {
        if (![overlay respondsToSelector:@selector(blurViewIsHidden)]) {
            continue;
        }

        if (suppressed) {
            if (overlay.window) {
                BHTScheduleSensitiveMediaReveal(overlay);
            }
            continue;
        }

        if (warningsCameBack) {
            BHTConcealSensitiveMedia(overlay);
        }
        BHTUpdateSensitiveMediaRevealButton(overlay);
        UpdateJudgedOverlayButton(overlay);
    }
}

// MARK: - Telling the viewer a place brought the warnings back

// The place last announced, until the device is out of every place's range
// again: a place is announced once as the device comes in range (or is in
// range when the app starts), not every time the location is checked again.
static NSString* AnnouncedPlace;

// X's own in-app notification (the one for a sent post), with X's location
// icon.
static void ShowSensitiveZoneToast(NSString* place) {
    Class toastClass = objc_getClass("TFNInformationToast");
    Class toasterClass = objc_getClass("TFNToaster");
    SEL initializer = @selector(initWithMessageText:detailText:iconName:);
    if (!toastClass || !toasterClass || ![toastClass instancesRespondToSelector:initializer] ||
        ![toasterClass respondsToSelector:@selector(defaultToaster)]) {
        return;
    }
    BHTBundle* bundle = [BHTBundle sharedBundle];
    NSString* message =
        place.length > 0
            ? [NSString stringWithFormat:[bundle localizedStringForKey:@"SENSITIVE_ZONES_ENTERED_TOAST"], place]
            : [bundle localizedStringForKey:@"SENSITIVE_ZONES_ENTERED_TOAST_UNNAMED"];
    NSString* detail = [bundle localizedStringForKey:@"SENSITIVE_ZONES_ENTERED_TOAST_DETAIL"];
    id toast = ((id (*)(id, SEL, id, id, id))objc_msgSend)([toastClass alloc], initializer, message, detail,
                                                           @"location_stroke");
    id toaster = ((id (*)(id, SEL))objc_msgSend)(toasterClass, @selector(defaultToaster));
    if (toast && [toaster respondsToSelector:@selector(pushToast:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(toaster, @selector(pushToast:), toast);
    }
}

static void AnnounceSensitiveZoneEntry(void) {
    BHTSensitiveZones* zones = BHTSensitiveZones.shared;
    switch (zones.status) {
        case BHTSensitiveZoneStatusInside: {
            NSString* place = zones.insidePlaceName ?: @"";
            if (AnnouncedPlace && [AnnouncedPlace isEqualToString:place]) {
                return;
            }
            AnnouncedPlace = place;
            ShowSensitiveZoneToast(place);
            return;
        }
        // Still finding out where the device is: nothing changes yet.
        case BHTSensitiveZoneStatusLocating:
        case BHTSensitiveZoneStatusNeedsPermission:
            return;
        default:
            AnnouncedPlace = nil;
            return;
    }
}

%ctor {
    %init;

    [NSNotificationCenter.defaultCenter addObserverForName:BHTSensitiveZonesDidChangeNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification* notification) {
                                                    BHTApplySensitiveZoneChange();
                                                    AnnounceSensitiveZoneEntry();
                                                }];

    // A post X turns out to hide from logged-out viewers (BHTLoggedOutCheck)
    // is warned about from the next time it's shown: each post's kept answer
    // is worked out again.
    [NSNotificationCenter.defaultCenter addObserverForName:BHTLoggedOutCheckDidFinishNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification* notification) {
                                                    ZoneMarkGeneration++;
                                                }];

    // Start watching registered places at launch, so the first timeline
    // already respects them.
    dispatch_async(dispatch_get_main_queue(), ^{
        (void)BHTSensitiveZones.shared;
    });
}
