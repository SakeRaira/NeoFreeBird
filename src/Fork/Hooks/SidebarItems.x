//
//  SidebarItems.x
//  NeoFreeBird (fork)
//
//  The side drawer taking a new snapshot of its panels when the sidebar
//  editor (Fork/Settings/SidebarItemsViewController.m) changes something,
//  and whenever X refreshes it behind the panel hiding's back. Which panels
//  it hides is decided in upstream's panelIDsForDashSnapshot
//  (Hooks/FeatureSwitches/FeatureSwitches.m, marked NFB-FORK), which only
//  applies inside -[T1DashContentController updateVisiblePanelIDs].
//
//  X also refreshes the drawer's panels without going through that method:
//  when the app comes back to the foreground, when the tab screen appears
//  again, and when the account's details update. The drawer then lists every
//  panel, the hidden ones included. After each of those, the drawer takes
//  its snapshot again the way that hides them.
//

#import <objc/message.h>
#import "Hooks/FeatureSwitches/FeatureSwitches.h"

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

%hook T1DashContentController

- (void)updateVisiblePanelIDs {
    [DashContentControllers() addObject:self];
    %orig;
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

// The tab screen refreshes the drawer as it appears; its other reads of the
// panel list are the tab bar's, which must stay as they are.
%hook _TtC14T1TwitterSwift34XTabbedAppNavigationViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    RetakeDrawerSnapshotsSoon();
}

%end

%ctor {
    %init;
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(NSNotification* notification) {
                                                    RetakeDrawerSnapshotsSoon();
                                                }];
}
