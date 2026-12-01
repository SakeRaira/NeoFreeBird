#import "../HookHelpers.h"

extern __thread BOOL DashPanelIDQuery;
extern __thread BOOL ReportGenuineSubscription;
extern __thread BOOL ReportGenuineTabGates;

// nil lets X handle the value; otherwise the NSNumber or NSString to report
id BHTFeatureSwitchOverrideValue(NSString* key, BOOL reportGenuineTabGates,
                                 BOOL (^isGenuinelyPremium)(void));
id FeatureSwitchAnyOverrideForKey(NSString* key);
// Typed views of the same override, for the bool/number and string accessors
NSNumber* FeatureSwitchOverrideValueForKey(NSString* key);
NSString* FeatureSwitchStringOverrideForKey(NSString* key);
BOOL panelIsGenuinelyAvailable(long long panelID);
NSArray* panelIDsForDashSnapshot(NSArray* panelIDs);
NSHashTable* DashContentControllers(void);
UIButton* BHTSensitiveMediaRevealButton(HFSensitiveTweetBlurredInterstitialView* overlay);
void BHTUpdateSensitiveMediaRevealButton(HFSensitiveTweetBlurredInterstitialView* overlay);
void BHTScheduleSensitiveMediaReveal(HFSensitiveTweetBlurredInterstitialView* overlay);
// Warnings off altogether, or `model` a retweet judged by its original
// post ("Judge retweets by the original post").
BOOL BHTHidesSensitiveWarningFor(id model);
// A media overlay showing a post through a retweet whose original has no
// sensitive mark ("Judge retweets by the original post").
BOOL BHTOverlayShowsRetweetOfUnmarkedPost(UIView* overlay);

// With the sensitive highlight's debug display on, what the retweet
// judgement saw, written over a blurred media overlay.
void BHTUpdateSensitiveOverlayDebug(HFSensitiveTweetBlurredInterstitialView* overlay);
