//
//  ForkSettingsRegistry.m
//  NeoFreeBird (fork)
//
//  Each insertion names upstream's page, the entry it goes after (an entry's
//  key, or titleKey for rows without one; kAtStart for the top of the page)
//  and the entries, written like upstream's. When upstream renames or drops
//  the entry an insertion follows, its entries go to the end of the page
//  instead of disappearing. Row actions and custom rows are in
//  Fork/Settings/ForkSettingsUI.x.
//

#import "Fork/Core/ForkSettingsRegistry.h"

static NSString* const kAtStart = @"^";

static NSArray<NSDictionary*>* ForkSettingsInsertions(void) {
    return @[
        @{
            @"page": @"general",
            @"after": @"ipad_split_view",
            @"settings": @[
                // Keeps X from reading the device's location (Location.x).
                @{@"key": @"block_x_location",
                  @"default": @YES}
            ]
        },
        @{
            @"page": @"appearance",
            @"after": @"CUSTOM_TAB_BAR_OPTION_TITLE",
            @"settings": @[
                // Which panels the side drawer lists (BHTSidebarItems).
                @{
                    @"titleKey": @"SIDEBAR_ITEMS_TITLE",
                    @"action": @"showSidebarItems:",
                    @"type": @"button"
                }
            ]
        },
        @{
            @"page": @"appearance",
            @"after": @"BOLD_FONTS_PICKER_OPTION_TITLE",
            @"settings": @[
                // A wallpaper behind the tab screens (BHTWatermark).
                @{@"key": @"background_watermark",
                  @"default": @NO},
                @{
                    @"type": @"compactButton",
                    @"parentKey": @"background_watermark",
                    @"key": @"background_watermark_image_button",
                    @"titleKey": @"WATERMARK_IMAGE_TITLE",
                    @"action": @"showWatermarkImageOptions:",
                    @"prefKeyForSubtitle": @"background_watermark_image_summary",
                    @"subtitleDefaultKey": @"WATERMARK_IMAGE_NONE"
                },
                @{
                    @"type": @"compactButton",
                    @"parentKey": @"background_watermark",
                    @"key": @"background_watermark_opacity",
                    @"default": @30,
                    @"titleKey": @"WATERMARK_OPACITY_TITLE",
                    @"action": @"showWatermarkOpacityPicker:",
                    @"forkSubtitle": @"watermarkOpacity"
                }
            ]
        },
        @{
            @"page": @"timelines",
            @"after": @"hide_videos_for_you",
            @"settings": @[
                // The posts X lists below a post's replies
                // (PostRecommendations.x).
                @{@"key": @"hide_post_recommendations",
                  @"default": @YES}
            ]
        },
        @{
            @"page": @"timelines",
            @"after": @"hide_custom_timelines",
            @"settings": @[
                @{@"key": @"hide_for_you_tab",
                  @"default": @YES},
                @{@"key": @"hide_followed_replies",
                  @"default": @YES},
                @{@"key": @"keep_timeline_filters",
                  @"default": @YES}
            ]
        },
        @{
            @"page": @"timelines",
            @"after": @"hide_article_history",
            @"settings": @[
                // Words that hide posts (BHTNGWords).
                @{
                    @"type": @"compactButton",
                    @"titleKey": @"NG_WORDS_TITLE",
                    @"action": @"showNGWords:",
                    @"prefKeyForSubtitle": @"ng_words_summary",
                    @"subtitleDefaultKey": @"GENERIC_OFF_LABEL"
                },
                // Log of Tweets seen, shown under History (BHTTweetLog).
                @{@"key": @"tweet_log_enabled",
                  @"default": @YES},
                @{@"key": @"tweet_log_all_screens",
                  @"parentKey": @"tweet_log_enabled",
                  @"default": @NO},
                @{
                    @"type": @"compactButton",
                    @"key": @"tweet_log_limit",
                    @"parentKey": @"tweet_log_enabled",
                    @"default": @500,
                    @"titleKey": @"TWEET_LOG_LIMIT_TITLE",
                    @"action": @"showTweetLogLimitPicker:",
                    @"forkSubtitle": @"tweetLogLimit"
                }
            ]
        },
        @{
            @"page": @"grok",
            @"after": @"hide_grok_create",
            @"settings": @[
                @{
                    @"key": @"block_grok_modifications_by_default",
                    @"default": @YES,
                    @"type": @"toggle"
                }
            ]
        },
        @{
            @"page": @"profiles",
            @"after": @"show_unrounded_counts",
            @"settings": @[
                @{
                    @"key": @"profile_media_photos_first",
                    @"default": @YES,
                    @"type": @"toggle"
                },
                @{
                    @"key": @"profile_buttons_under_username",
                    @"default": @YES,
                    @"type": @"toggle"
                },
                // The numeric ID under the @username (ProfileExtras.x).
                @{
                    @"key": @"profile_show_user_id",
                    @"default": @YES,
                    @"type": @"toggle"
                },
                // Opens Shadowban Checker F for the profile (ShadowbanCheck.x).
                @{
                    @"key": @"shadowban_check_button",
                    @"default": @YES,
                    @"type": @"toggle"
                },
                @{
                    @"key": @"hide_tweet_button_on_profiles",
                    @"default": @YES,
                    @"type": @"toggle"
                }
            ]
        },
        @{
            @"page": @"chat",
            @"after": kAtStart,
            @"settings": @[
                @{
                    @"key": @"no_dm_read_receipts",
                    @"default": @YES,
                    @"type": @"toggle"
                },
                // Whether the block is in place, written by ReadReceipts.x.
                @{
                    @"type": @"compactButton",
                    @"parentKey": @"no_dm_read_receipts",
                    @"titleKey": @"READ_RECEIPTS_STATUS_TITLE",
                    @"action": @"showReadReceiptsStatus:",
                    @"prefKeyForSubtitle": @"no_dm_read_receipts_status",
                    @"subtitleDefaultKey": @"READ_RECEIPTS_STATUS_NOT_FOUND"
                }
            ]
        },
        @{
            @"page": @"tweets",
            @"after": @"disable_sensitive_tweet_warnings",
            @"settings": @[
                // Places where the warnings come back (BHTSensitiveZones).
                @{
                    @"type": @"compactButton",
                    @"parentKey": @"disable_sensitive_tweet_warnings",
                    @"titleKey": @"SENSITIVE_ZONES_TITLE",
                    @"action": @"showSensitiveZones:",
                    @"prefKeyForSubtitle": @"sensitive_zones_summary",
                    @"subtitleDefaultKey": @"GENERIC_OFF_LABEL"
                },
                // A retweet's warning comes from the post it shares, not
                // from who retweeted it (SensitiveWarnings.x).
                @{
                    @"key": @"sensitive_by_original_post",
                    @"default": @YES,
                    @"type": @"toggle"
                },
                @{
                    @"key": @"highlight_sensitive_tweets",
                    @"default": @YES,
                    @"type": @"toggle"
                },
                // Posts X hides from logged-out viewers count as sensitive
                // for the highlight and the places (BHTLoggedOutCheck).
                @{
                    @"key": @"sensitive_logged_out_check",
                    @"default": @YES,
                    @"type": @"toggle"
                }
            ]
        },
        @{
            @"page": @"debug",
            @"settings": @[
                @{@"key": @"highlight_sensitive_tweets_debug",
                  @"default": @NO,
                  @"type": @"toggle"},
                // When this build was made, and from which commit
                // (ForkSettingsUI.x).
                @{@"titleKey": @"BUILD_INFO_TITLE",
                  @"type": @"forkBuildInfo"}
            ]
        }
    ];
}

// Pages of the fork's own, opened from the main settings list
// (ForkSettingsUI.x).
static NSDictionary<NSString*, NSDictionary*>* ForkSettingsPages(void) {
    return @{
        @"performance": @{
            @"titleKey": @"MODERN_SETTINGS_PERFORMANCE_TITLE",
            @"subtitleKey": @"MODERN_SETTINGS_PERFORMANCE_SUBTITLE",
            @"settings": @[
                @{@"key": @"perf_no_frame_drop_reports",
                  @"default": @YES,
                  @"type": @"toggle"},
                @{@"key": @"perf_no_tracing",
                  @"default": @YES,
                  @"type": @"toggle"},
                @{@"key": @"perf_no_thread_diagnostics",
                  @"default": @YES,
                  @"type": @"toggle"},
                @{@"key": @"perf_no_watchdogs",
                  @"default": @YES,
                  @"type": @"toggle"}
            ]
        }
    };
}

static BOOL EntryIsAnchor(NSDictionary* entry, NSString* anchor) {
    return [entry[@"key"] isEqual:anchor] || (!entry[@"key"] && [entry[@"titleKey"] isEqual:anchor]);
}

NSDictionary<NSString*, NSDictionary*>* BHTForkSettingsPages(NSDictionary<NSString*, NSDictionary*>* pages) {
    NSMutableDictionary<NSString*, NSDictionary*>* result = [pages mutableCopy] ?: [NSMutableDictionary dictionary];

    for (NSDictionary* insertion in ForkSettingsInsertions()) {
        NSString* pageKey = insertion[@"page"];
        NSDictionary* page = result[pageKey];
        if (!page) {
            continue;
        }
        NSMutableArray* settings = [page[@"settings"] mutableCopy] ?: [NSMutableArray array];
        NSString* anchor = insertion[@"after"];
        NSUInteger index = settings.count;
        if ([anchor isEqualToString:kAtStart]) {
            index = 0;
        } else if (anchor) {
            for (NSUInteger i = 0; i < settings.count; i++) {
                if (EntryIsAnchor(settings[i], anchor)) {
                    index = i + 1;
                    break;
                }
            }
        }
        NSArray* entries = insertion[@"settings"];
        [settings insertObjects:entries atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(index, entries.count)]];

        NSMutableDictionary* updated = [page mutableCopy];
        updated[@"settings"] = [settings copy];
        result[pageKey] = [updated copy];
    }

    [ForkSettingsPages() enumerateKeysAndObjectsUsingBlock:^(NSString* key, NSDictionary* page, BOOL* stop) {
        if (!result[key]) {
            result[key] = page;
        }
    }];
    return [result copy];
}
