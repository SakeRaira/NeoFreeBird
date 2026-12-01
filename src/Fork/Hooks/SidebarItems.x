//
//  SidebarItems.x
//  NeoFreeBird (fork)
//
//  The side drawer taking a new snapshot of its panels when the sidebar
//  editor (Fork/Settings/SidebarItemsViewController.m) changes something.
//  Which panels it hides is decided in upstream's panelIDsForDashSnapshot
//  (Hooks/FeatureSwitches/FeatureSwitches.m, marked NFB-FORK).
//

#import <objc/message.h>
#import "Hooks/HookHelpers.h"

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

%hook T1DashContentController

- (void)updateVisiblePanelIDs {
    [DashContentControllers() addObject:self];
    %orig;
}

%end
