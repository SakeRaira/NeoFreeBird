//
//  ForkSettingsUI.x
//  NeoFreeBird (fork)
//
//  What the fork's settings rows (Fork/Core/ForkSettingsRegistry.m) do,
//  kept out of upstream's settings pages:
//  - row actions ("action" in the registry), as methods every settings page
//    has (a category on ModernSettingsPageViewController, whose rows call
//    their action on the page they're on);
//  - rows showing a value ("forkSubtitle") and the build row;
//  - what a fork switch changes live, after the page has stored it;
//  - the fork's Performance page in the main settings list.
//

#import "Core/BHTBundle.h"
#import "Fork/ForkHelpers.h"
#import "Fork/Core/BHTSensitiveZones.h"
#import "Fork/Core/BHTTweetLog.h"
#import "Fork/Core/BHTWatermark.h"
#import "Fork/Settings/NGWordsViewController.h"
#import "Fork/Settings/SensitiveZonesViewController.h"
#import "Fork/Settings/SidebarItemsViewController.h"
#import "Headers/TWHeaders.h"
#import "Settings/ModernSettingsCells.h"
#import "Settings/ModernSettingsPageViewController.h"
#import "Settings/ModernSettingsViewController.h"

#ifndef NFB_BUILD_DATE_STRING
#define NFB_BUILD_DATE_STRING ""
#endif

extern void applySensitiveHighlightSetting(void);
extern void applyHideForYouTabSetting(void);
// ReadReceipts.x: what the read receipt block hooked and how often it held a
// read marker back.
extern NSString* BHTReadReceiptsStatusDetail(void);

static NSString* ForkString(NSString* key) {
    return [[BHTBundle sharedBundle] localizedStringForKey:key];
}

// MARK: - Values shown on rows

static NSString* WatermarkOpacityLabel(NSInteger percent) {
    return [NSString stringWithFormat:ForkString(@"WATERMARK_OPACITY_FORMAT"), (long)percent];
}

static NSString* TweetLogLimitLabel(NSInteger limit) {
    return [NSString stringWithFormat:ForkString(@"TWEET_LOG_LIMIT_FORMAT"), (long)limit];
}

// When the tweak in this IPA was compiled (the IPA's build, in this device's
// time zone) and the commit it came from (fork.mk stamps both).
static NSString* BuildInfoText(void) {
    NSString* stamp = @NFB_BUILD_DATE_STRING;
    NSString* when = stamp.length > 0 ? stamp : @"?";
    NSDate* date = stamp.length > 0 ? [[[NSISO8601DateFormatter alloc] init] dateFromString:stamp] : nil;
    if (date) {
        NSDateFormatter* formatter = [[NSDateFormatter alloc] init];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        formatter.timeZone = NSTimeZone.localTimeZone;
        formatter.dateFormat = @"yyyy/MM/dd HH:mm";
        when = [formatter stringFromDate:date];
    }
    return [NSString stringWithFormat:@"%@ (%@)", when, @NFB_COMMIT_STRING];
}

static NSString* ForkSubtitle(NSString* kind) {
    if ([kind isEqualToString:@"watermarkOpacity"]) {
        return WatermarkOpacityLabel(BHTWatermark.opacityPercent);
    }
    if ([kind isEqualToString:@"tweetLogLimit"]) {
        return TweetLogLimitLabel(BHTTweetLog.limit);
    }
    return nil;
}

// MARK: - Live changes

// After a page stored a switch: what the fork changes right away.
static void ForkSettingDidChange(NSString* key) {
    if ([key hasPrefix:@"background_watermark"]) {
        [BHTWatermark postChange];
    } else if ([key isEqualToString:@"hide_for_you_tab"]) {
        applyHideForYouTabSetting();
    } else if ([key isEqualToString:@"highlight_sensitive_tweets"] ||
               [key isEqualToString:@"highlight_sensitive_tweets_debug"]) {
        applySensitiveHighlightSetting();
    } else if ([key isEqualToString:@"disable_sensitive_tweet_warnings"]) {
        [BHTSensitiveZones.shared reload];
    }
}

// MARK: - Watermark picture

// The photo picker's delegate for the watermark row, kept by the picker.
@interface BHTForkWatermarkPicker : NSObject <UIImagePickerControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, weak) ModernSettingsPageViewController* page;
@end

static const void* WatermarkPickerDelegateKey = &WatermarkPickerDelegateKey;

@implementation BHTForkWatermarkPicker

- (void)imagePickerController:(UIImagePickerController*)picker
    didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey, id>*)info {
    UIImage* image = info[UIImagePickerControllerOriginalImage];
    ModernSettingsPageViewController* page = self.page;
    [picker dismissViewControllerAnimated:YES
                               completion:^{
                                   if (![image isKindOfClass:UIImage.class]) {
                                       return;
                                   }
                                   if (![BHTWatermark setImage:image]) {
                                       UIAlertController* failed = [UIAlertController
                                           alertControllerWithTitle:ForkString(@"WATERMARK_IMAGE_FAILED")
                                                            message:nil
                                                     preferredStyle:UIAlertControllerStyleAlert];
                                       [failed addAction:[UIAlertAction actionWithTitle:ForkString(@"OK_ACTION_LABEL")
                                                                                  style:UIAlertActionStyleDefault
                                                                                handler:nil]];
                                       [page presentViewController:failed animated:YES completion:nil];
                                   }
                                   [page.tableView reloadData];
                               }];
}

- (void)imagePickerControllerDidCancel:(UIImagePickerController*)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

@end

// MARK: - Row actions

@interface ModernSettingsPageViewController (Fork)
- (void)bht_presentWatermarkImagePicker;
@end

@interface ModernSettingsViewController (Fork)
- (void)showPerformanceSettings;
@end

@implementation ModernSettingsPageViewController (Fork)

- (void)showSidebarItems:(NSDictionary*)sender {
    SidebarItemsViewController* items = [[SidebarItemsViewController alloc] initWithAccount:self.account];
    [self.navigationController pushViewController:items animated:YES];
}

- (void)showNGWords:(NSDictionary*)sender {
    NGWordsViewController* words = [[NGWordsViewController alloc] initWithAccount:self.account];
    [self.navigationController pushViewController:words animated:YES];
}

- (void)showSensitiveZones:(NSDictionary*)sender {
    SensitiveZonesViewController* zones = [[SensitiveZonesViewController alloc] initWithAccount:self.account];
    [self.navigationController pushViewController:zones animated:YES];
}

- (void)showWatermarkImageOptions:(NSDictionary*)sender {
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:ForkString(@"WATERMARK_IMAGE_TITLE")
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:ForkString(@"WATERMARK_IMAGE_CHOOSE")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction* action) {
                                                [self bht_presentWatermarkImagePicker];
                                            }]];
    if (BHTWatermark.image) {
        [alert addAction:[UIAlertAction actionWithTitle:ForkString(@"WATERMARK_IMAGE_REMOVE")
                                                  style:UIAlertActionStyleDestructive
                                                handler:^(UIAlertAction* action) {
                                                    [BHTWatermark removeImage];
                                                    [self.tableView reloadData];
                                                }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:ForkString(@"CANCEL_ACTION_LABEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)bht_presentWatermarkImagePicker {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypePhotoLibrary]) {
        return;
    }
    UIImagePickerController* picker = [[UIImagePickerController alloc] init];
    picker.sourceType = UIImagePickerControllerSourceTypePhotoLibrary;
    picker.mediaTypes = @[@"public.image"];
    BHTForkWatermarkPicker* delegate = [[BHTForkWatermarkPicker alloc] init];
    delegate.page = self;
    objc_setAssociatedObject(picker, WatermarkPickerDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    picker.delegate = delegate;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)showWatermarkOpacityPicker:(NSDictionary*)sender {
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:ForkString(@"WATERMARK_OPACITY_TITLE")
                                                                   message:ForkString(@"WATERMARK_OPACITY_MESSAGE")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    for (NSNumber* percent in BHTWatermark.opacityChoices) {
        [alert addAction:[UIAlertAction actionWithTitle:WatermarkOpacityLabel(percent.integerValue)
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction* action) {
                                                    BHTWatermark.opacityPercent = percent.integerValue;
                                                    [self.tableView reloadData];
                                                }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:ForkString(@"CANCEL_ACTION_LABEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showTweetLogLimitPicker:(NSDictionary*)sender {
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:ForkString(@"TWEET_LOG_LIMIT_TITLE")
                                                                   message:ForkString(@"TWEET_LOG_LIMIT_MESSAGE")
                                                            preferredStyle:UIAlertControllerStyleAlert];
    for (NSNumber* limit in BHTTweetLog.limitChoices) {
        [alert addAction:[UIAlertAction actionWithTitle:TweetLogLimitLabel(limit.integerValue)
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction* action) {
                                                    [BHTTweetLog setLimit:limit.integerValue];
                                                    [self.tableView reloadData];
                                                }]];
    }
    [alert addAction:[UIAlertAction actionWithTitle:ForkString(@"CANCEL_ACTION_LABEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)showReadReceiptsStatus:(NSDictionary*)sender {
    NSString* summary = [[NSUserDefaults standardUserDefaults] stringForKey:@"no_dm_read_receipts_status"]
                            ?: ForkString(@"READ_RECEIPTS_STATUS_NOT_FOUND");
    NSString* message = [NSString stringWithFormat:@"%@\n\n%@", summary, BHTReadReceiptsStatusDetail()];
    UIAlertController* alert = [UIAlertController alertControllerWithTitle:ForkString(@"READ_RECEIPTS_STATUS_TITLE")
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:ForkString(@"READ_RECEIPTS_STATUS_COPY")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction* action) {
                                                UIPasteboard.generalPasteboard.string = message;
                                            }]];
    [alert addAction:[UIAlertAction actionWithTitle:ForkString(@"OK_ACTION_LABEL")
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

// MARK: - The settings pages

static NSDictionary* EntryAtIndexPath(ModernSettingsPageViewController* page, NSIndexPath* indexPath) {
    NSArray* rows = page.visibleToggles;
    return indexPath.row < (NSInteger)rows.count ? rows[indexPath.row] : nil;
}

%hook ModernSettingsPageViewController

// Rows under a switch follow the switch as stored, not as it reads inside a
// registered place.
- (void)updateVisibleToggles {
    BOOL wasReading = BHTBeginStoredSettingReads();
    %orig;
    BHTEndStoredSettingReads(wasReading);
}

// Rows summarizing a page of their own (NG words, places, read receipts)
// show what was set there on the way back.
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (self.isViewLoaded) {
        [self.tableView reloadData];
    }
}

- (UITableViewCell*)tableView:(UITableView*)tableView cellForRowAtIndexPath:(NSIndexPath*)indexPath {
    NSDictionary* entry = EntryAtIndexPath(self, indexPath);
    if ([entry[@"type"] isEqualToString:@"forkBuildInfo"]) {
        ModernSettingsCompactButtonCell* cell =
            [tableView dequeueReusableCellWithIdentifier:@"CompactButtonCell" forIndexPath:indexPath];
        [cell configureWithTitle:ForkString(entry[@"titleKey"]) subtitle:BuildInfoText()];
        cell.chevronImageView.hidden = YES;
        return cell;
    }

    UITableViewCell* cell = %orig;
    if ([cell isKindOfClass:ModernSettingsCompactButtonCell.class]) {
        ModernSettingsCompactButtonCell* compact = (ModernSettingsCompactButtonCell*)cell;
        compact.chevronImageView.hidden = NO;
        NSString* subtitle = ForkSubtitle(entry[@"forkSubtitle"]);
        if (subtitle) {
            compact.subtitleLabel.text = subtitle;
        }
    }
    return cell;
}

// The build row copies itself, for reports.
- (void)tableView:(UITableView*)tableView didSelectRowAtIndexPath:(NSIndexPath*)indexPath {
    NSDictionary* entry = EntryAtIndexPath(self, indexPath);
    if (![entry[@"type"] isEqualToString:@"forkBuildInfo"]) {
        %orig;
        return;
    }
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    UIPasteboard.generalPasteboard.string = BuildInfoText();
    [[[UINotificationFeedbackGenerator alloc] init] notificationOccurred:UINotificationFeedbackTypeSuccess];
}

- (void)switchChanged:(UISwitch*)sender {
    %orig;
    NSString* key = objc_getAssociatedObject(sender, @"prefKey");
    if ([key isKindOfClass:NSString.class]) {
        ForkSettingDidChange(key);
    }
}

%end

// MARK: - The main settings list

@implementation ModernSettingsViewController (Fork)

- (void)showPerformanceSettings {
    ModernSettingsPageViewController* page =
        [[ModernSettingsPageViewController alloc] initWithAccount:[self valueForKey:@"account"] pageKey:@"performance"];
    [self.navigationController pushViewController:page animated:YES];
}

@end

%hook ModernSettingsViewController

// The fork's Performance page, after Branding (at the end without it).
- (void)setupSections {
    %orig;
    NSArray* sections = [self valueForKey:@"sections"];
    if (![sections isKindOfClass:NSArray.class]) {
        return;
    }
    NSDictionary* performance = @{
        @"title": ForkString(@"MODERN_SETTINGS_PERFORMANCE_TITLE"),
        @"subtitle": ForkString(@"MODERN_SETTINGS_PERFORMANCE_SUBTITLE"),
        @"icon": @"settings_stroke",
        @"action": @"showPerformanceSettings"
    };
    NSMutableArray* updated = [sections mutableCopy];
    NSUInteger index = updated.count;
    for (NSUInteger i = 0; i < updated.count; i++) {
        NSDictionary* section = updated[i];
        if ([section isKindOfClass:NSDictionary.class] && [section[@"action"] isEqual:@"showBrandingSettings"]) {
            index = i + 1;
            break;
        }
    }
    [updated insertObject:performance atIndex:index];
    [self setValue:[updated copy] forKey:@"sections"];
}

%end
