#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ApplicationServices/ApplicationServices.h>
#include "mission_control.h"

@interface MissionControlObserver : NSObject
@property (nonatomic, strong) NSRunningApplication *dockApp;
@property (nonatomic) AXUIElementRef systemWideElement;
@property (nonatomic) AXObserverRef observer;
@property (nonatomic) CFRunLoopSourceRef eventTapSource;
@property (nonatomic) CFMachPortRef eventTap;
@property (nonatomic) BOOL missionControlActive;
@end

@implementation MissionControlObserver

CGEventRef eventCallback(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *userInfo) {
    MissionControlObserver *observer = (__bridge MissionControlObserver *)userInfo;
    
    if (type == kCGEventKeyDown) {
        CGKeyCode keyCode = (CGKeyCode)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        CGEventFlags flags = CGEventGetFlags(event);
        
        // F3 key (Mission Control) or Control+Up Arrow
        if (keyCode == 0x69 || (keyCode == 0x7E && (flags & kCGEventFlagMaskControl))) {
            printf("Mission Control triggered via keyboard\n");
            fflush(stdout);
        }
    }
    
    return event;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        printf("Initializing MissionControlObserver...\n");
        fflush(stdout);
        
        // Set up accessibility observer for Dock
        NSArray *apps = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"];
        if (apps.count > 0) {
            self.dockApp = apps[0];
            pid_t dockPid = [self.dockApp processIdentifier];
            
            AXUIElementRef dockApp = AXUIElementCreateApplication(dockPid);
            
            // Create observer with a dummy callback
            AXObserverCreate(dockPid, (AXObserverCallback)CFRunLoopGetCurrent, &_observer);
            
            // Try to observe window changes
            AXObserverAddNotification(_observer, dockApp, kAXWindowCreatedNotification, (__bridge void *)self);
            AXObserverAddNotification(_observer, dockApp, kAXFocusedUIElementChangedNotification, (__bridge void *)self);
            
            CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(_observer), kCFRunLoopDefaultMode);
            
            CFRelease(dockApp);
        }
        
        // Set up workspace notifications - these require app to be bundled properly
        [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self
                                                               selector:@selector(activeSpaceDidChange:)
                                                                   name:NSWorkspaceActiveSpaceDidChangeNotification
                                                                 object:nil];
        
        // Monitor space changes by tracking window movements
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self monitorDesktopChanges];
        });
        
        // Set up event tap for keyboard events
        CGEventMask eventMask = (1 << kCGEventKeyDown);
        
        self.eventTap = CGEventTapCreate(kCGSessionEventTap,
                                         kCGHeadInsertEventTap,
                                         kCGEventTapOptionListenOnly,
                                         eventMask,
                                         eventCallback,
                                         (__bridge void *)self);
        
        if (self.eventTap) {
            self.eventTapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, self.eventTap, 0);
            CFRunLoopAddSource(CFRunLoopGetCurrent(), self.eventTapSource, kCFRunLoopCommonModes);
            CGEventTapEnable(self.eventTap, true);
            printf("Event tap created successfully\n");
        } else {
            printf("WARNING: Could not create event tap. You may need to grant accessibility permissions.\n");
            printf("Go to System Preferences > Security & Privacy > Privacy > Accessibility\n");
            printf("and add Terminal (or your terminal app) to the list.\n");
        }
        
        // Monitor for window title changes which might indicate Mission Control
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self startMonitoringWindows];
        });
        
        printf("Observer setup complete. Listening for events...\n");
        fflush(stdout);
    }
    return self;
}

- (void)missionControlActivated:(NSNotification *)notification {
    printf("Mission Control activated\n");
    fflush(stdout);
}

- (void)missionControlDeactivated:(NSNotification *)notification {
    printf("Mission Control deactivated\n");
    fflush(stdout);
}

- (void)activeSpaceDidChange:(NSNotification *)notification {
    printf("Desktop switched\n");
    
    // Try to get current space/desktop info
    NSArray *windows = (__bridge_transfer NSArray *)CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
    
    // Look for desktop number in window server
    for (NSDictionary *window in windows) {
        if ([window[(NSString *)kCGWindowOwnerName] isEqualToString:@"Window Server"] &&
            [window[(NSString *)kCGWindowName] isEqualToString:@"Desktop"]) {
            NSNumber *windowNumber = window[(NSString *)kCGWindowNumber];
            if (windowNumber) {
                printf("  Current desktop window ID: %d\n", [windowNumber intValue]);
            }
        }
    }
    
    fflush(stdout);
}

- (void)spaceChanged:(NSNotification *)notification {
    printf("Space configuration changed\n");
    fflush(stdout);
}

- (void)monitorDesktopChanges {
    static NSString *lastWindowSignature = nil;
    static NSMutableArray *knownDesktops = nil;
    
    if (!knownDesktops) {
        knownDesktops = [NSMutableArray array];
    }
    
    while (true) {
        @autoreleasepool {
            // Get windows and check for space changes
            CFArrayRef windowList = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
            NSArray *windows = (__bridge NSArray *)windowList;
            
            // Build a signature of current visible windows (excluding Mission Control windows)
            NSMutableArray *appWindows = [NSMutableArray array];
            
            for (NSDictionary *window in windows) {
                NSString *ownerName = window[(NSString *)kCGWindowOwnerName];
                NSNumber *windowID = window[(NSString *)kCGWindowNumber];
                NSNumber *layer = window[(NSString *)kCGWindowLayer];
                
                // Skip Dock windows and system UI elements, focus on actual app windows
                if (![ownerName isEqualToString:@"Dock"] && 
                    ![ownerName isEqualToString:@"Window Server"] &&
                    ![ownerName isEqualToString:@"SystemUIServer"] &&
                    ![ownerName isEqualToString:@"Control Center"] &&
                    [layer intValue] == 0 && // Normal window layer
                    windowID) {
                    [appWindows addObject:windowID];
                }
            }
            
            // Sort for consistent comparison
            [appWindows sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
                return [a compare:b];
            }];
            
            NSString *currentSignature = [appWindows componentsJoinedByString:@","];
            
            if (lastWindowSignature && ![lastWindowSignature isEqualToString:currentSignature]) {
                // Desktop has changed
                printf("Desktop switched\n");
                
                // Find or assign desktop number
                NSInteger desktopNum = [knownDesktops indexOfObject:currentSignature];
                if (desktopNum == NSNotFound) {
                    [knownDesktops addObject:currentSignature];
                    desktopNum = knownDesktops.count - 1;
                }
                
                printf("  Current Desktop: %ld\n", (long)desktopNum);
                fflush(stdout);
            }
            
            if (!lastWindowSignature) {
                // First run - record initial desktop
                [knownDesktops addObject:currentSignature];
                printf("Initial Desktop: 0\n");
                fflush(stdout);
            }
            
            lastWindowSignature = currentSignature;
            
            CFRelease(windowList);
            [NSThread sleepForTimeInterval:0.2];
        }
    }
}

- (void)startMonitoringWindows {
    while (true) {
        @autoreleasepool {
            // Get all windows including off-screen ones
            CFArrayRef windowList = CGWindowListCopyWindowInfo(kCGWindowListOptionAll, kCGNullWindowID);
            NSArray *windows = (__bridge NSArray *)windowList;
            
            BOOL foundMissionControl = NO;
            
            
            for (NSDictionary *window in windows) {
                NSString *ownerName = window[(NSString *)kCGWindowOwnerName];
                NSString *windowName = window[(NSString *)kCGWindowName] ?: @"";
                
                // Look for Dock-owned windows but exclude the actual Dock bar
                if ([ownerName isEqualToString:@"Dock"]) {
                    NSDictionary *bounds = window[(NSString *)kCGWindowBounds];
                    if (bounds) {
                        CGFloat y = [bounds[@"Y"] floatValue];
                        CGFloat height = [bounds[@"Height"] floatValue];
                        CGFloat width = [bounds[@"Width"] floatValue];
                        
                        // Mission Control creates a full-screen window
                        // Look for windows that are full screen size but not the Dock bar itself
                        NSScreen *mainScreen = [NSScreen mainScreen];
                        CGFloat screenHeight = mainScreen.frame.size.height;
                        CGFloat screenWidth = mainScreen.frame.size.width;
                        
                        // Check if it's a full-screen window (not the Dock bar which is typically < 100 pixels tall)
                        if (height > screenHeight * 0.8 && width > screenWidth * 0.8 && 
                            [windowName length] == 0) {  // Mission Control windows typically have no name
                            foundMissionControl = YES;
                            
                            if (!self.missionControlActive) {
                                printf("Mission Control activated\n");
                                fflush(stdout);
                                self.missionControlActive = YES;
                            }
                            break;
                        }
                    }
                }
            }
            
            if (!foundMissionControl && self.missionControlActive) {
                printf("Mission Control deactivated\n");
                fflush(stdout);
                self.missionControlActive = NO;
            }
            
            CFRelease(windowList);
            [NSThread sleepForTimeInterval:0.1];
        }
    }
}

- (void)dealloc {
    [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
    
    if (self.eventTap) {
        CGEventTapEnable(self.eventTap, false);
        CFRelease(self.eventTap);
    }
    
    if (self.eventTapSource) {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), self.eventTapSource, kCFRunLoopCommonModes);
        CFRelease(self.eventTapSource);
    }
    
    if (self.observer) {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(self.observer), kCFRunLoopDefaultMode);
        CFRelease(self.observer);
    }
}

@end

static MissionControlObserver *observer = nil;

void init_mission_control_observer(void) {
    @autoreleasepool {
        observer = [[MissionControlObserver alloc] init];
    }
}

void start_observing(void) {
    @autoreleasepool {
        [[NSRunLoop currentRunLoop] run];
    }
}

void stop_observing(void) {
    @autoreleasepool {
        observer = nil;
    }
}