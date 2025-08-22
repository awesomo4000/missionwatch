#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ApplicationServices/ApplicationServices.h>
#include "mission_control.h"
#import "desktop_monitor.h"
#include "state.h"

// Global mission control state for state.m to read
bool g_mission_control_active = false;

@interface MissionControlObserver : NSObject
@property (nonatomic, strong) NSRunningApplication *dockApp;
@property (nonatomic) AXUIElementRef systemWideElement;
@property (nonatomic) AXObserverRef observer;
@property (nonatomic) BOOL missionControlActive;
@property (nonatomic, strong) DesktopMonitor *desktopMonitor;
@end

@implementation MissionControlObserver

- (instancetype)init {
    self = [super init];
    if (self) {
        printf("Initializing MissionControlObserver...\n");
        fflush(stdout);
        
        // Initialize desktop monitor
        self.desktopMonitor = [[DesktopMonitor alloc] init];
        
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
        
        // IMPORTANT: Must use NSWorkspace's notification center, not the default one
        [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self
                                                               selector:@selector(activeSpaceDidChange:)
                                                                   name:NSWorkspaceActiveSpaceDidChangeNotification
                                                                 object:nil];
        
        printf("Registered for NSWorkspaceActiveSpaceDidChangeNotification on NSWorkspace notification center\n");
        fflush(stdout);
        
        // Monitor for window title changes which might indicate Mission Control
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
            [self startMonitoringWindows];
        });
        
        // Start desktop monitoring
        [self.desktopMonitor startPolling];
        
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
    // Get mouse location to determine which display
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
            CGPoint cgMouseLocation = CGPointMake(mouseLocation.x, 
                                                 CGDisplayPixelsHigh(CGMainDisplayID()) - mouseLocation.y);
            
            if (CGRectContainsPoint(bounds, cgMouseLocation)) {
                mouseDisplay = displays[i];
                
                // Get display resolution
                CGSize displaySize = CGDisplayBounds(mouseDisplay).size;
                printf("Display %u | %.0fx%.0f | Desktop Switch\n", 
                       mouseDisplay, displaySize.width, displaySize.height);
                fflush(stdout);
                notify_desktop_switch(mouseDisplay);
                break;
            }
        }
        free(displays);
    }
}

- (void)spaceChanged:(NSNotification *)notification {
    printf("Space configuration changed\n");
    fflush(stdout);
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
                                g_mission_control_active = true;
                                notify_state_change(EVENT_MISSION_CONTROL_ACTIVE);
                                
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
                g_mission_control_active = false;
                notify_state_change(EVENT_MISSION_CONTROL_INACTIVE);
                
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
    
    [self.desktopMonitor stopPolling];
    
    if (self.observer) {
        CFRunLoopRemoveSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(self.observer), kCFRunLoopDefaultMode);
        CFRelease(self.observer);
    }
}

@end

static MissionControlObserver *observer = nil;

void init_mission_control_observer(void) {
    @autoreleasepool {
        // Initialize NSApplication if needed for workspace notifications
        if (![NSApplication sharedApplication]) {
            [NSApplication sharedApplication];
        }
        
        // Set activation policy to allow receiving notifications
        [[NSApplication sharedApplication] setActivationPolicy:NSApplicationActivationPolicyAccessory];
        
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