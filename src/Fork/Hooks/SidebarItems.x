//
//  SidebarItems.x
//  NeoFreeBird (fork)
//
//  The side drawer taking a new snapshot of its panels when the sidebar
//  editor (Fork/Settings/SidebarItemsViewController.m) changes something,
//  and keeping hidden panels hidden whenever X refreshes it. Which panels it
//  hides is decided in upstream's panelIDsForDashSnapshot
//  (Hooks/FeatureSwitches/FeatureSwitches.m, marked NFB-FORK), which only
//  applies while DashPanelIDQuery is set, as it is inside
//  -[T1DashContentController updateVisiblePanelIDs].
//
//  X also refreshes the drawer without going through that method: when the
//  app comes back to the foreground, when the tab screen appears again, when
//  the panels or the account's details change. All of those run the same
//  routine of X's, which reads the visible panels from the app navigation
//  (-visiblePanelIDs) at one place in its code; X's navigation reads the same
//  list elsewhere to decide where things open, and must keep the real one.
//  So the place the drawer reads from is learned while the drawer refreshes
//  through -updateVisiblePanelIDs, and a read from that place hides the
//  panels too, whichever way the refresh came. Nothing about X's code is
//  assumed beyond that; if the place can't be told, the drawer still takes
//  its snapshot again right after X's refreshes (a moment with every panel
//  listed).
//

#import <dlfcn.h>
#import <mach-o/getsect.h>
#import <objc/message.h>
#import "Hooks/FeatureSwitches/FeatureSwitches.h"

#if __has_feature(ptrauth_calls)
#import <ptrauth.h>
#define StripCodePointer(pointer) ptrauth_strip(pointer, ptrauth_key_return_address)
#else
#define StripCodePointer(pointer) (pointer)
#endif

// Drawers that have taken a snapshot.
static NSHashTable* DashContentControllers(void) {
    static NSHashTable* controllers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        controllers = [NSHashTable weakObjectsHashTable];
    });
    return controllers;
}

void applySidebarItemsSetting(void) {
    for (id controller in DashContentControllers().allObjects) {
        if ([controller respondsToSelector:@selector(updateVisiblePanelIDs)]) {
            ((void (*)(id, SEL))objc_msgSend)(controller, @selector(updateVisiblePanelIDs));
        }
    }
}

// Right after X's own refresh, and once more a moment later for one X
// finishes asynchronously.
static void RetakeDrawerSnapshotsSoon(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        applySidebarItemsSetting();
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        applySidebarItemsSetting();
    });
}

// MARK: - Where the drawer reads the visible panels

// This tweak's own code (its hooks call each other, so the caller worth
// knowing is the first one outside it).
static uintptr_t TweakCodeStart, TweakCodeEnd;

static void FindTweakCode(void) {
    Dl_info info;
    if (!dladdr((const void*)&FindTweakCode, &info) || !info.dli_fbase) {
        return;
    }
    unsigned long size = 0;
    uint8_t* text = getsegmentdata((const struct mach_header_64*)info.dli_fbase, "__TEXT", &size);
    if (text && size) {
        TweakCodeStart = (uintptr_t)text;
        TweakCodeEnd = TweakCodeStart + size;
    }
}

static BOOL InTweakCode(const void* address) {
    uintptr_t value = (uintptr_t)address;
    return value >= TweakCodeStart && value < TweakCodeEnd;
}

// The first of a hook's two callers that isn't this tweak: X's call site.
static const void* CallSiteOutsideTweak(const void* caller, const void* callersCaller) {
    if (!TweakCodeEnd) {
        return NULL;
    }
    caller = StripCodePointer(caller);
    callersCaller = StripCodePointer(callersCaller);
    if (caller && !InTweakCode(caller)) {
        return caller;
    }
    if (callersCaller && !InTweakCode(callersCaller)) {
        return callersCaller;
    }
    return NULL;
}

static const void* DashReadSites[4];
static NSUInteger DashReadSiteCount;
static BOOL InDrawerUpdate;

static BOOL IsDashReadSite(const void* site) {
    for (NSUInteger i = 0; i < DashReadSiteCount; i++) {
        if (DashReadSites[i] == site) {
            return YES;
        }
    }
    return NO;
}

static void LearnDashReadSite(const void* site) {
    if (!site || IsDashReadSite(site) || DashReadSiteCount >= sizeof(DashReadSites) / sizeof(DashReadSites[0])) {
        return;
    }
    DashReadSites[DashReadSiteCount++] = site;
}

// The panels stay hidden until the end of this turn of the main run loop:
// the read finishes (through upstream's hook too, before or after this
// one) and the drawer takes it in.
static NSUInteger HidingTurns;

static void HidePanelsForRestOfTurn(void) {
    HidingTurns++;
    DashPanelIDQuery = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (HidingTurns > 0 && --HidingTurns == 0) {
            DashPanelIDQuery = NO;
        }
    });
}

static void NoteVisiblePanelsRead(const void* caller, const void* callersCaller) {
    if (!NSThread.isMainThread) {
        return;
    }
    const void* site = CallSiteOutsideTweak(caller, callersCaller);
    if (!site) {
        return;
    }
    if (InDrawerUpdate) {
        LearnDashReadSite(site);
    } else if (!DashPanelIDQuery && IsDashReadSite(site)) {
        HidePanelsForRestOfTurn();
    }
}

// The app navigation, older (ObjC) and newer (Swift); upstream hooks the
// newer one's -visiblePanelIDs too. __builtin_return_address is read in the
// hooks themselves.
%hook T1TabbedAppNavigation

- (NSArray*)visiblePanelIDs {
    NoteVisiblePanelsRead(__builtin_return_address(0), __builtin_return_address(1));
    return %orig;
}

%end

%hook _TtC14T1TwitterSwift20XTabbedAppNavigation

- (NSArray*)visiblePanelIDs {
    NoteVisiblePanelsRead(__builtin_return_address(0), __builtin_return_address(1));
    return %orig;
}

%end

%hook T1DashContentController

- (void)updateVisiblePanelIDs {
    [DashContentControllers() addObject:self];
    BOOL wasInDrawerUpdate = InDrawerUpdate;
    InDrawerUpdate = YES;
    @try {
        %orig;
    } @finally {
        InDrawerUpdate = wasInDrawerUpdate;
    }
}

// The drawer's own refreshes: its panel list is what hides panels here.
- (void)accountUserDidUpdateWithNotification:(id)notification {
    BOOL saved = DashPanelIDQuery;
    DashPanelIDQuery = YES;
    @try {
        %orig;
    } @finally {
        DashPanelIDQuery = saved;
    }
    RetakeDrawerSnapshotsSoon();
}

- (void)teamsInvitationDidUpdateWithNotification:(id)notification {
    BOOL saved = DashPanelIDQuery;
    DashPanelIDQuery = YES;
    @try {
        %orig;
    } @finally {
        DashPanelIDQuery = saved;
    }
    RetakeDrawerSnapshotsSoon();
}

%end

// The tab screen refreshes the drawer as it appears (caught at the read
// above); the snapshot is taken again too, for a read not learned yet.
%hook _TtC14T1TwitterSwift34XTabbedAppNavigationViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    RetakeDrawerSnapshotsSoon();
}

%end

%ctor {
    FindTweakCode();
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification* notification) {
                                                    RetakeDrawerSnapshotsSoon();
                                                }];
}
