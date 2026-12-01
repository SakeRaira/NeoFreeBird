//
//  ForkFeatureSwitchRules.m
//  NeoFreeBird (fork)
//

#import "Fork/Hooks/ForkFeatureSwitchRules.h"
#import "Fork/ForkHelpers.h"
#import "Hooks/FeatureSwitches/FeatureSwitchRules.h"

NSArray<BHTFeatureSwitchRule*>* BHTForkFeatureSwitchRules(void) {
    return @[
        // How long a topic snooze (or topic/country filter) on the For You
        // tab stays on before switching itself off; 1440 minutes
        // server-side. With "Keep timeline filters" it never does
        // (TimelineFilters.x).
        BHTSettingSwitches(@[
            @"co_timeline_reset_period_minutes",
        ],
                           @"keep_timeline_filters", @(BHTTimelineFilterNeverResetMinutes), nil),

        // X refuses to refresh a filtered timeline it no longer counts as
        // active; with filters kept on, it stays refreshable.
        BHTSettingSwitches(@[
            @"ios_home_timeline_filtered_timeline_refresh_requires_active_filter_enabled",
        ],
                           @"keep_timeline_filters", @NO, nil),
    ];
}
