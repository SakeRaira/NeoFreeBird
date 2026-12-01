//
//  ForkHeaders.h
//  NeoFreeBird (fork)
//
//  X's classes as the fork uses them, beyond what upstream declares;
//  imported at the end of upstream's Headers/T1Headers.h. Members of
//  classes upstream declares are categories, so upstream can change its
//  own declarations freely. If upstream starts declaring a class declared
//  here (T1ProfileViewController), drop it from here.
//

#import <UIKit/UIKit.h>

@interface TFNTwitterStatus (Fork)
// The server's possibly_sensitive verdict, independent of whether the app
// shows a warning for it.
@property (readonly, nonatomic) BOOL isPossiblySensitive;
@property (readonly, nonatomic) BOOL hasSensitiveMediaWarningsFlaggedByAuthor;
// The retweeted original for a retweet, the status itself otherwise.
@property (readonly, nonatomic) TFNTwitterStatus* representedStatus;
@end

// The Media tab's default sub-tab (ProfileExtras.x).
@interface T1ProfileDisplayNormalMainContentProvider (Fork)
// Outer tabs in order; a tab with inner tabs (Media: Videos, Photos) is an
// array of its entries.
@property (readonly, nonatomic) NSArray* contentMainEntries;
// The selected inner tab of each tab group.
@property (retain, nonatomic) NSMutableArray* groupActiveIndices;
@property (retain, nonatomic) id photoEntry;
@property (readonly, nonatomic) id videoEntry;
@end

// Hooked to open the Media tab on Photos: its tab bar data source calls, and
// the explicit jump to a profile's Videos tab that must win over that default
@interface T1ProfileViewController : UIViewController
@property (retain, nonatomic) NSArray* displayContentProviders;
- (void)showProfileVideosTabWithPersist:(BOOL)persist;
@end

@interface T1StatusCell (Fork)
// T1StandardStatusView in timelines, T1ConversationFocalStatusView for the
// focal tweet of a conversation.
@property (readonly, nonatomic) UIView* statusView;
@end
