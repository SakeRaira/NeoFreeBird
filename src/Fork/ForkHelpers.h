//
//  ForkHelpers.h
//  NeoFreeBird (fork)
//
//  The fork's shared helpers, imported at the end of upstream's
//  Hooks/HookHelpers.h so every hook file sees them.
//

#import <Foundation/Foundation.h>
#import "Fork/Core/BHTNGWords.h"
#import "Fork/Core/BHTLoggedOutCheck.h"
#import "Fork/Core/BHTSensitiveZones.h"

// Live restyling of sensitive tweet highlights (SensitiveHighlight.x)
void applySensitiveHighlightSetting(void);

// Live For You tab hiding when the setting is toggled (HideForYouTab.x)
void applyHideForYouTabSetting(void);

// Panels always kept out of the side drawer, and a fresh drawer snapshot
// after the sidebar editor changes something (FeatureSwitches)
BOOL BHTSidebarPanelIsForcedHidden(long long panelID);
void applySidebarItemsSetting(void);

// Reset period used to keep For You topic snoozes and filters on: ten years,
// long enough never to elapse while minutes * 60 still fits in 32 bits for
// any code that narrows it (ForkFeatureSwitches.m, TimelineFilters.x).
static const NSInteger BHTTimelineFilterNeverResetMinutes = 10 * 365 * 24 * 60;

// Zero-argument getters called only when the receiver really implements them
// (not forwarded) with the expected return type, for probing X's view models,
// whose shapes vary between classes and versions. nil / NO / 0 otherwise.
id BHTSafeObject(id object, SEL selector);
BOOL BHTSafeBool(id object, SEL selector);
long long BHTSafeLongLong(id object, SEL selector);
NSString* BHTSafeString(id object, SEL selector);

// BHTSettings values as stored. "Hide sensitive warnings" otherwise reads
// as off inside a registered place and while the highlight reads raw
// (SensitiveWarnings.x); settings pages and the places themselves read it
// stored.
BOOL BHTStoredSettingBool(NSString* key);
BOOL BHTBeginStoredSettingReads(void);
void BHTEndStoredSettingReads(BOOL wasReading);

// Set while the sensitive highlight reads what X itself says about a post:
// the warning hooks then answer as X would, warnings hidden or not.
extern __thread BOOL BHTReadingRawSensitivity;

// An account's profileInterstitialType that is X's sensitive-media warning,
// decided the way X's own profile decides it
// (-[T1ProfileDisplayInterstitialedUserContentProvider
// private_isSensitiveMediaInterstitialType:]). Ordinary accounts have a
// value too (0 only when none was received), so non-zero says nothing.
static inline BOOL BHTIsSensitiveMediaInterstitialType(long long type) {
    return (type & ~1LL) == 4;
}
