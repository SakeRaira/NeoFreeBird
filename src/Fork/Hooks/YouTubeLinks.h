//
//  YouTubeLinks.h
//  NeoFreeBird (fork)
//
//  Links leaving the app go to the YouTube app when they're YouTube's
//  (upstream's Hooks/WebLinks/WebLinks.x calls OpenURLOutsideApp where it
//  opened a link outside the app, marked NFB-FORK).
//

#import <UIKit/UIKit.h>

NSURL* YouTubeAppURL(NSURL* url);
void OpenURLOutsideApp(NSURL* url);
