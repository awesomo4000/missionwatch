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
    static NSMutableDictionary *lastSignaturesByDisplay = nil;  // DisplayID -> last window signature
    static NSMutableDictionary *currentDesktopByDisplay = nil;  // DisplayID -> current desktop number (simple counter)
    static NSMutableDictionary *displayInfo = nil;  // DisplayID -> display info (resolution, etc)
    static NSMutableDictionary *switchCountByDisplay = nil;  // DisplayID -> number of switches
    static BOOL firstRun = YES;
    static NSTimeInterval lastChangeTime = 0;
    static BOOL missionControlJustChanged = NO;
    static NSTimeInterval missionControlChangeTime = 0;
    
    if (!lastSignaturesByDisplay) {
        lastSignaturesByDisplay = [NSMutableDictionary dictionary];
        currentDesktopByDisplay = [NSMutableDictionary dictionary];
        displayInfo = [NSMutableDictionary dictionary];
        switchCountByDisplay = [NSMutableDictionary dictionary];
        
        // Listen for Mission Control state changes
        [[NSNotificationCenter defaultCenter] addObserverForName:@"MissionControlStateChanged"
                                                          object:nil
                                                           queue:nil
                                                      usingBlock:^(NSNotification *note) {
            BOOL isActive = [note.object boolValue];
            missionControlJustChanged = YES;
            missionControlChangeTime = [[NSDate date] timeIntervalSince1970];
            
            if (isActive) {
                // Mission Control just activated - wait a moment then reset signatures
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 0.5 * NSEC_PER_SEC), 
                             dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                    // Clear last signatures to reset baseline
                    [lastSignaturesByDisplay removeAllObjects];
                });
            }
        }];
    }
    
    while (true) {
        @autoreleasepool {
            // Get all screens
            NSArray *screens = [NSScreen screens];
            
            // Print display info on first run
            if (firstRun) {
                printf("Connected Displays:\n");
                for (NSScreen *screen in screens) {
                    NSDictionary *deviceDescription = [screen deviceDescription];
                    NSNumber *screenNumber = deviceDescription[@"NSScreenNumber"];
                    CGDirectDisplayID displayID = [screenNumber unsignedIntValue];
                    CGSize screenSize = screen.frame.size;
                    
                    printf("Display ID: %u | Resolution: %.0fx%.0f\n", 
                           displayID, screenSize.width, screenSize.height);
                    
                    // Store display info
                    NSString *displayIDStr = [NSString stringWithFormat:@"%u", displayID];
                    displayInfo[displayIDStr] = @{
                        @"width": @(screenSize.width),
                        @"height": @(screenSize.height)
                    };
                }
                printf("\nDisplay ID | Resolution | Event\n");
                printf("--------------------------------\n");
                fflush(stdout);
                firstRun = NO;
            }
            
            // Get windows and check for space changes
            CFArrayRef windowList = CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
            NSArray *windows = (__bridge NSArray *)windowList;
            
            // Collect all changes in this iteration
            NSMutableArray *changes = [NSMutableArray array];
            
            // Process each display separately
            for (NSScreen *screen in screens) {
                // Get CGDirectDisplayID for this screen
                NSDictionary *deviceDescription = [screen deviceDescription];
                NSNumber *screenNumber = deviceDescription[@"NSScreenNumber"];
                CGDirectDisplayID displayID = [screenNumber unsignedIntValue];
                NSString *displayIDStr = [NSString stringWithFormat:@"%u", displayID];
                
                // Build signature of windows on this specific display
                NSMutableArray *windowsOnDisplay = [NSMutableArray array];
                
                // Get display bounds for debugging
                CGRect displayBounds = CGDisplayBounds(displayID);
                
                for (NSDictionary *window in windows) {
                    NSString *ownerName = window[(NSString *)kCGWindowOwnerName];
                    NSString *windowName = window[(NSString *)kCGWindowName];
                    NSNumber *windowID = window[(NSString *)kCGWindowNumber];
                    NSNumber *layer = window[(NSString *)kCGWindowLayer];
                    NSDictionary *bounds = window[(NSString *)kCGWindowBounds];
                    
                    // Skip system UI elements
                    if (![ownerName isEqualToString:@"Dock"] && 
                        ![ownerName isEqualToString:@"Window Server"] &&
                        ![ownerName isEqualToString:@"SystemUIServer"] &&
                        ![ownerName isEqualToString:@"Control Center"] &&
                        [layer intValue] == 0 && windowID && bounds) {
                        
                        CGFloat x = [bounds[@"X"] floatValue];
                        CGFloat y = [bounds[@"Y"] floatValue];
                        CGFloat width = [bounds[@"Width"] floatValue];
                        CGFloat height = [bounds[@"Height"] floatValue];
                        
                        // Check if window is on this display
                        // Use CGDirectDisplayBounds which matches CGWindow coordinate system
                        CGRect displayBounds = CGDisplayBounds(displayID);
                        CGPoint windowCenter = CGPointMake(x + width/2, y + height/2);
                        
                        if (CGRectContainsPoint(displayBounds, windowCenter)) {
                            // Create a stable identifier using app name and window title (not window ID which can change)
                            NSString *stableID = [NSString stringWithFormat:@"%@:%@", 
                                                 ownerName ?: @"Unknown", 
                                                 windowName ?: @"Untitled"];
                            [windowsOnDisplay addObject:stableID];
                        }
                    }
                }
                
                // Sort for consistent comparison
                [windowsOnDisplay sortUsingSelector:@selector(compare:)];
                
                NSString *currentSignature = [windowsOnDisplay componentsJoinedByString:@","];
                NSString *lastSignature = lastSignaturesByDisplay[displayIDStr];
                
                if (lastSignature && ![lastSignature isEqualToString:currentSignature]) {
                    // Desktop changed on this display
                    
                    // Increment switch count for this display
                    NSNumber *switchCount = switchCountByDisplay[displayIDStr];
                    NSInteger newCount = switchCount ? [switchCount integerValue] + 1 : 1;
                    switchCountByDisplay[displayIDStr] = @(newCount);
                    
                    // Record this change
                    [changes addObject:@{
                        @"displayID": @(displayID),
                        @"switchNumber": @(newCount),
                        @"signature": currentSignature
                    }];
                }
                
                if (!lastSignature) {
                    // First run for this display - initialize
                    switchCountByDisplay[displayIDStr] = @(0);
                }
                
                // Update last signature for this display
                lastSignaturesByDisplay[displayIDStr] = currentSignature;
            }
            
            // Process collected changes
            NSTimeInterval currentTime = [[NSDate date] timeIntervalSince1970];
            
            // Collect changes over a short window to handle transitions
            static NSMutableArray *pendingChanges = nil;
            static NSTimeInterval changeWindowStart = 0;
            
            if (!pendingChanges) {
                pendingChanges = [NSMutableArray array];
            }
            
            // Add new changes to pending
            if (changes.count > 0) {
                if (pendingChanges.count == 0) {
                    changeWindowStart = currentTime;
                }
                [pendingChanges addObjectsFromArray:changes];
            }
            
            // Process pending changes after a settle period
            BOOL shouldProcess = pendingChanges.count > 0 && 
                                (currentTime - changeWindowStart) > 0.5 &&
                                changes.count == 0;  // No new changes this iteration
            
            if (shouldProcess) {
                // Get mouse position to determine which display actually changed
                NSPoint mouseLocation = [NSEvent mouseLocation];
                CGDirectDisplayID mouseDisplay = 0;
                
                // Find which display contains the mouse
                uint32_t displayCount = 0;
                CGGetActiveDisplayList(0, NULL, &displayCount);
                if (displayCount > 0) {
                    CGDirectDisplayID *displays = malloc(displayCount * sizeof(CGDirectDisplayID));
                    CGGetActiveDisplayList(displayCount, displays, &displayCount);
                    
                    for (uint32_t i = 0; i < displayCount; i++) {
                        CGRect bounds = CGDisplayBounds(displays[i]);
                        // Convert NSPoint to CGPoint (flip Y coordinate)
                        CGPoint cgMouseLocation = CGPointMake(mouseLocation.x, 
                                                             CGDisplayPixelsHigh(CGMainDisplayID()) - mouseLocation.y);
                        
                        if (CGRectContainsPoint(bounds, cgMouseLocation)) {
                            mouseDisplay = displays[i];
                            break;
                        }
                    }
                    free(displays);
                }
                
                // Only report the change for the display with the mouse
                if (mouseDisplay > 0) {
                    // Check if any pending changes are for the mouse display
                    for (NSDictionary *change in pendingChanges) {
                        CGDirectDisplayID changeDisplay = [change[@"displayID"] unsignedIntValue];
                        
                        if (changeDisplay == mouseDisplay) {
                            NSString *displayIDStr = [NSString stringWithFormat:@"%u", changeDisplay];
                            NSDictionary *info = displayInfo[displayIDStr];
                            printf("Display %u | %.0fx%.0f | Desktop Switch\n", 
                                   changeDisplay,
                                   [info[@"width"] doubleValue],
                                   [info[@"height"] doubleValue]);
                            fflush(stdout);
                            break;  // Only report once per transition
                        }
                    }
                }
                
                // Clear pending changes
                [pendingChanges removeAllObjects];
                lastChangeTime = currentTime;
            }
            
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
                                printf("All Displays | All Resolutions | All Desktops | Mission Control Active\n");
                                fflush(stdout);
                                self.missionControlActive = YES;
                                
                                // Signal to reset signatures after Mission Control activates
                                [[NSNotificationCenter defaultCenter] postNotificationName:@"MissionControlStateChanged" 
                                                                                    object:@(YES)];
                            }
                            break;
                        }
                    }
                }
            }
            
            if (!foundMissionControl && self.missionControlActive) {
                printf("All Displays | All Resolutions | All Desktops | Mission Control Inactive\n");
                fflush(stdout);
                self.missionControlActive = NO;
                
                // Signal to reset signatures after Mission Control exits
                [[NSNotificationCenter defaultCenter] postNotificationName:@"MissionControlStateChanged" 
                                                                    object:@(NO)];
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