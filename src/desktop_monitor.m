#import "desktop_monitor.h"
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#include "state.h"

@interface DesktopMonitor ()
@property (nonatomic) BOOL isPolling;
@property (nonatomic, strong) NSThread *pollingThread;
@end

@implementation DesktopMonitor

- (instancetype)init {
    self = [super init];
    if (self) {
        self.spacesPerDisplay = [NSMutableDictionary dictionary];
        self.displayInfo = [NSMutableDictionary dictionary];
        self.isPolling = NO;
        
        // Initialize display info
        [self updateDisplayInfo];
    }
    return self;
}

- (void)updateDisplayInfo {
    for (NSScreen *screen in [NSScreen screens]) {
        NSDictionary *deviceDescription = [screen deviceDescription];
        NSNumber *screenNumber = deviceDescription[@"NSScreenNumber"];
        CGDirectDisplayID displayID = [screenNumber unsignedIntValue];
        NSString *displayIDStr = [NSString stringWithFormat:@"%u", displayID];
        
        CGSize screenSize = screen.frame.size;
        self.displayInfo[displayIDStr] = @{
            @"width": @(screenSize.width),
            @"height": @(screenSize.height),
            @"displayID": @(displayID)
        };
    }
}

- (void)startPolling {
    if (self.isPolling) {
        return;
    }
    
    self.isPolling = YES;
    self.pollingThread = [[NSThread alloc] initWithTarget:self 
                                                  selector:@selector(pollSpaces) 
                                                    object:nil];
    [self.pollingThread start];
}

- (void)stopPolling {
    self.isPolling = NO;
    if (self.pollingThread) {
        [self.pollingThread cancel];
        self.pollingThread = nil;
    }
}

- (void)pollSpaces {
    BOOL firstRun = YES;
    
    while (self.isPolling && ![[NSThread currentThread] isCancelled]) {
        @autoreleasepool {
            // Add com.apple.spaces suite to read spaces configuration
            [[NSUserDefaults standardUserDefaults] removeSuiteNamed:@"com.apple.spaces"];
            [[NSUserDefaults standardUserDefaults] addSuiteNamed:@"com.apple.spaces"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            
            // Get the spaces configuration dictionary
            NSDictionary *spacesConfig = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"SpacesDisplayConfiguration"];
            NSDictionary *managementData = spacesConfig[@"Management Data"];
            NSArray *monitors = managementData[@"Monitors"];
            
            if (monitors) {
                // Update display info in case displays changed
                [self updateDisplayInfo];
                
                // Process each monitor's spaces
                for (NSDictionary *monitor in monitors) {
                    NSString *displayIdentifier = monitor[@"Display Identifier"];
                    NSArray *spaces = monitor[@"Spaces"];
                    
                    if (spaces && displayIdentifier) {
                        NSMutableArray *spaceIDs = [NSMutableArray array];
                        
                        // Extract space IDs
                        for (NSDictionary *space in spaces) {
                            NSNumber *spaceID = space[@"ManagedSpaceID"];
                            if (spaceID) {
                                [spaceIDs addObject:spaceID];
                            }
                        }
                        
                        // Compare with cached spaces
                        NSArray *cachedSpaces = self.spacesPerDisplay[displayIdentifier];
                        
                        if (cachedSpaces && !firstRun) {
                            // Check for added spaces
                            for (NSNumber *spaceID in spaceIDs) {
                                if (![cachedSpaces containsObject:spaceID]) {
                                    [self reportDesktopAdded:spaceID 
                                             displayIdentifier:displayIdentifier 
                                                    totalCount:spaceIDs.count];
                                }
                            }
                            
                            // Check for removed spaces
                            for (NSNumber *spaceID in cachedSpaces) {
                                if (![spaceIDs containsObject:spaceID]) {
                                    [self reportDesktopRemoved:spaceID 
                                               displayIdentifier:displayIdentifier 
                                                      totalCount:spaceIDs.count];
                                }
                            }
                        }
                        
                        // Update cached spaces
                        self.spacesPerDisplay[displayIdentifier] = [spaceIDs copy];
                        
                        // Print initial state on first run
                        if (firstRun) {
                            [self reportInitialDesktopCount:spaceIDs.count 
                                             displayIdentifier:displayIdentifier];
                        }
                    }
                }
                
                firstRun = NO;
            }
            
            // Poll every 0.76 seconds (optimal URAT timing)
            [NSThread sleepForTimeInterval:0.76];
        }
    }
}

- (NSString *)displayInfoStringForIdentifier:(NSString *)displayIdentifier {
    if ([displayIdentifier isEqualToString:@"Main"]) {
        // Main display is usually the one with the menu bar
        CGDirectDisplayID mainDisplay = CGMainDisplayID();
        NSDictionary *info = self.displayInfo[[NSString stringWithFormat:@"%u", mainDisplay]];
        if (info) {
            return [NSString stringWithFormat:@"Display %u | %.0fx%.0f",
                         [info[@"displayID"] unsignedIntValue],
                         [info[@"width"] doubleValue],
                         [info[@"height"] doubleValue]];
        }
    } else if ([displayIdentifier length] == 36) {  // UUID format
        // Try to find display by matching UUID (this would need more work for full mapping)
        // For now, just return the UUID
        return displayIdentifier;
    }
    
    return @"Unknown Display";
}

- (void)reportDesktopAdded:(NSNumber *)spaceID 
            displayIdentifier:(NSString *)displayIdentifier 
                   totalCount:(NSUInteger)totalCount {
    NSString *displayInfo = [self displayInfoStringForIdentifier:displayIdentifier];
    printf("%s | Desktop Added (ID: %d, Total: %lu)\n",
           [displayInfo UTF8String],
           [spaceID intValue],
           (unsigned long)totalCount);
    fflush(stdout);
    notify_state_change(EVENT_DESKTOP_ADDED);
}

- (void)reportDesktopRemoved:(NSNumber *)spaceID 
              displayIdentifier:(NSString *)displayIdentifier 
                     totalCount:(NSUInteger)totalCount {
    NSString *displayInfo = [self displayInfoStringForIdentifier:displayIdentifier];
    printf("%s | Desktop Removed (ID: %d, Total: %lu)\n",
           [displayInfo UTF8String],
           [spaceID intValue],
           (unsigned long)totalCount);
    fflush(stdout);
    notify_state_change(EVENT_DESKTOP_REMOVED);
}

- (void)reportInitialDesktopCount:(NSUInteger)count 
                  displayIdentifier:(NSString *)displayIdentifier {
    NSString *displayInfo = [self displayInfoStringForIdentifier:displayIdentifier];
    printf("%s | Initial Desktop Count: %lu\n",
           [displayInfo UTF8String],
           (unsigned long)count);
    fflush(stdout);
}

- (void)dealloc {
    [self stopPolling];
}

@end