//  Shared imports and helpers for the hook files in src/Hooks.

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreText/CoreText.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <dlfcn.h>
#import <math.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#import "Core/BHTBundle.h"
#import "Core/BHTManager.h"
#import "Fork/Core/BHTNGWords.h"
#import "Fork/Core/BHTSensitiveZones.h"
#import "Core/BHTSettings.h"
#import "Core/BHTTerminology.h"
#import "CustomTabBar/CustomTabBarUtility.h"
#import "Headers/BHHeaders.h"
#import "Headers/TFNHeaders.h"
#import "Headers/TWHeaders.h"
#import "Headers/UIHeaders.h"
#import "Headers/XHeaders.h"
#import "Padlock/AuthViewController.h"
#import "Settings/ModernSettingsViewController.h"
#import "Theme/Theme.h"
#import "ThemeColor/Palette.h"
#import "WebLogin/WebLoginViewController.h"

static NSString* const WebClientBearer = @"Bearer "
                                         @"AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejRCOuH5E6I8xnZz4puT"
                                         @"s%3D1Zv7ttfk8LF81IUq16cHjhLTvJu4FA33AGWWjCpTnA";

static NSString* const NativeClientBearer =
    @"Bearer "
    @"AAAAAAAAAAAAAAAAAAAAAAj4AQAAAAAAPraK64zCZ9CSzdLesbE7LB%2Bw4uE%"
    @"3DVJQREvQNCZJNiz3rHO7lOXlkVOQkzzdsgu6wWgcazdMUaGoUGm";

// Recursive view traversal (BHTHookHelpers.m)
void EnumerateSubviewsRecursively(UIView* view,
                                  void (^block)(UIView* currentView));

// TFNDataViewItem unwrapping for timeline section filtering (BHTHookHelpers.m)
id unwrapDataViewItem(id item);

// Module header/footer cleanup for timeline section filtering (BHTHookHelpers.m)
BOOL IsModuleHeaderItem(id item);
BOOL IsModuleFooterItem(id item);
void MarkEmptiedModuleChrome(NSArray* items, NSMutableIndexSet* removed);

// Live square-avatar restyling (Avatars.x)
void applySquareAvatarsSetting(void);

// Live restyling of sensitive tweet highlights (SensitiveHighlight.x)
void applySensitiveHighlightSetting(void);

// Reset period used to keep For You topic snoozes and filters on: ten years,
// long enough never to elapse while minutes * 60 still fits in 32 bits for
// any code that narrows it (FeatureSwitches, TimelineFilters.x).
static const NSInteger BHTTimelineFilterNeverResetMinutes = 10 * 365 * 24 * 60;

NSString* formatNumberWithSuffix(long long number);

bool NFBLiquidGlassEnabled(void);

// Long press on the home navigation bar opens NeoFreeBird settings (Settings.x)
void attachNeoFreeBirdSettingsGesture(UIViewController* home);

// Live pinned-tabs refresh when the hide setting is toggled (Timeline.x)
void applyHideCustomTimelinesSetting(void);

// Whether the account genuinely has a panel's tab, ignoring the forced tab
// gates (FeatureSwitches.x)
BOOL panelIsGenuinelyAvailable(long long panelID);

// Panels always kept out of the side drawer, and a fresh drawer snapshot
// after the sidebar editor changes something (FeatureSwitches)
BOOL BHTSidebarPanelIsForcedHidden(long long panelID);
void applySidebarItemsSetting(void);

// Live For You tab hiding when the setting is toggled (HomeBars/HideForYouTab.x)
void applyHideForYouTabSetting(void);

// Web session and posting helpers.
#import "WebCreateTweet/WebCreateTweet.h"

BOOL boolIvar(id object, const char* name, BOOL fallback);

void setBoolIvar(id object, const char* name, BOOL value);

id objectIvar(id object, const char* name);

id ObjectForSelector(id object, SEL selector);

// Zero-argument getters called only when the receiver really implements them
// (not forwarded) with the expected return type, for probing X's view models,
// whose shapes vary between classes and versions. nil / NO / 0 otherwise.
id BHTSafeObject(id object, SEL selector);
BOOL BHTSafeBool(id object, SEL selector);
long long BHTSafeLongLong(id object, SEL selector);
NSString* BHTSafeString(id object, SEL selector);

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
