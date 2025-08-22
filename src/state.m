#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#include "state.h"
#include <stdlib.h>
#include <string.h>

// Global callback
static StateCallback g_state_callback = NULL;

// Global mission control state (tracked by mission_control.m)
extern bool g_mission_control_active;

// Global mapping of display_id to current desktop
// Key: display_id, Value: current_desktop number
static NSMutableDictionary *g_current_desktops = nil;

// Initialize global state
__attribute__((constructor))
static void init_global_state(void) {
    g_current_desktops = [[NSMutableDictionary alloc] init];
}

SystemState* read_current_state(void) {
    @autoreleasepool {
        SystemState* state = (SystemState*)calloc(1, sizeof(SystemState));
        if (!state) return NULL;
        
        // Get all displays
        NSArray *screens = [NSScreen screens];
        state->display_count = (uint32_t)[screens count];
        if (state->display_count > MAX_DISPLAYS) {
            state->display_count = MAX_DISPLAYS;
        }
        
        CGDirectDisplayID mainDisplayID = CGMainDisplayID();
        
        // Get mouse location to determine active display
        NSPoint mouseLocation = [NSEvent mouseLocation];
        state->active_display_id = 0;
        
        // Fill in display information
        for (NSUInteger i = 0; i < state->display_count; i++) {
            NSScreen *screen = screens[i];
            NSDictionary *deviceDescription = [screen deviceDescription];
            NSNumber *screenNumber = deviceDescription[@"NSScreenNumber"];
            CGDirectDisplayID displayID = [screenNumber unsignedIntValue];
            
            DisplayState* display = &state->displays[i];
            display->display_id = displayID;
            display->is_main = (displayID == mainDisplayID);
            
            // Get display bounds for signature
            CGRect bounds = CGDisplayBounds(displayID);
            display->signature.x = (int32_t)bounds.origin.x;
            display->signature.y = (int32_t)bounds.origin.y;
            display->signature.width = (uint32_t)bounds.size.width;
            display->signature.height = (uint32_t)bounds.size.height;
            
            // Generate display name based on position
            if (display->is_main) {
                strncpy(display->display_name, "Main", MAX_DISPLAY_NAME - 1);
            } else if (display->signature.x < 0) {
                strncpy(display->display_name, "Left", MAX_DISPLAY_NAME - 1);
            } else if (display->signature.x > 0) {
                strncpy(display->display_name, "Right", MAX_DISPLAY_NAME - 1);
            } else {
                snprintf(display->display_name, MAX_DISPLAY_NAME, "Display-%u", displayID);
            }
            
            // Check if mouse is on this display
            CGRect mouseBounds = CGDisplayBounds(displayID);
            CGPoint cgMouseLocation = CGPointMake(mouseLocation.x, 
                                                 CGDisplayPixelsHigh(CGMainDisplayID()) - mouseLocation.y);
            
            if (CGRectContainsPoint(mouseBounds, cgMouseLocation)) {
                state->active_display_id = displayID;
            }
            
            // Get current desktop from global tracking
            NSNumber *currentDesktop = g_current_desktops[@(displayID)];
            if (currentDesktop) {
                display->current_desktop = [currentDesktop unsignedIntValue];
            } else {
                display->current_desktop = 1;  // Default to 1
            }
            display->desktop_count = 0;    // Will be filled by reading spaces config
        }
        
        // Read desktop counts from NSUserDefaults
        [[NSUserDefaults standardUserDefaults] removeSuiteNamed:@"com.apple.spaces"];
        [[NSUserDefaults standardUserDefaults] addSuiteNamed:@"com.apple.spaces"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        
        NSDictionary *spacesConfig = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"SpacesDisplayConfiguration"];
        NSDictionary *managementData = spacesConfig[@"Management Data"];
        NSArray *monitors = managementData[@"Monitors"];
        
        if (monitors) {
            for (NSDictionary *monitor in monitors) {
                NSString *displayIdentifier = monitor[@"Display Identifier"];
                NSArray *spaces = monitor[@"Spaces"];
                NSDictionary *currentSpace = monitor[@"Current Space"];
                
                if (spaces) {
                    // Find matching display and update desktop count
                    for (uint32_t i = 0; i < state->display_count; i++) {
                        DisplayState* display = &state->displays[i];
                        
                        // Match "Main" or by display signature
                        BOOL isMatch = NO;
                        if ([displayIdentifier isEqualToString:@"Main"] && display->is_main) {
                            isMatch = YES;
                        } else if ([displayIdentifier length] == 36) {  // UUID format
                            // Match by display signature
                            // For now, use a heuristic based on desktop count and position
                            // This will build a mapping over time
                            NSUInteger spaceCount = [spaces count];
                            
                            // Match based on unique desktop counts and positions
                            if (spaceCount == 2 && display->signature.x > 0) {
                                // Laptop display (2 desktops, on the right)
                                isMatch = YES;
                            } else if (spaceCount == 4 && display->signature.x < 0) {
                                // Vertical display (4 desktops, on the left)
                                isMatch = YES;
                            }
                        }
                        
                        if (isMatch) {
                            display->desktop_count = (uint32_t)[spaces count];
                            
                            // Try to determine current desktop
                            if (currentSpace) {
                                NSNumber *spaceID = currentSpace[@"ManagedSpaceID"];
                                if (spaceID) {
                                    // Find index of this space
                                    for (NSUInteger j = 0; j < [spaces count]; j++) {
                                        NSDictionary *space = spaces[j];
                                        NSNumber *sid = space[@"ManagedSpaceID"];
                                        if ([sid isEqual:spaceID]) {
                                            display->current_desktop = (uint32_t)(j + 1);
                                            break;
                                        }
                                    }
                                }
                            }
                            break;
                        }
                    }
                }
            }
        }
        
        // Get mission control state from global
        state->mission_control_active = g_mission_control_active;
        
        return state;
    }
}

void free_state(SystemState* state) {
    if (state) {
        free(state);
    }
}

void register_state_callback(StateCallback callback) {
    g_state_callback = callback;
}

void unregister_state_callback(void) {
    g_state_callback = NULL;
}

void notify_state_change(EventType event_type) {
    if (g_state_callback) {
        SystemState* state = read_current_state();
        if (state) {
            g_state_callback(event_type, state);
            free_state(state);
        }
    }
}

void notify_desktop_switch(uint32_t display_id) {
    // Find current desktop for this display from spaces config
    @autoreleasepool {
        [[NSUserDefaults standardUserDefaults] removeSuiteNamed:@"com.apple.spaces"];
        [[NSUserDefaults standardUserDefaults] addSuiteNamed:@"com.apple.spaces"];
        [[NSUserDefaults standardUserDefaults] synchronize];
        
        NSDictionary *spacesConfig = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"SpacesDisplayConfiguration"];
        NSDictionary *managementData = spacesConfig[@"Management Data"];
        NSArray *monitors = managementData[@"Monitors"];
        
        // Get display bounds to match by signature
        CGRect bounds = CGDisplayBounds(display_id);
        BOOL isMain = (display_id == CGMainDisplayID());
        
        if (monitors) {
            for (NSDictionary *monitor in monitors) {
                NSString *displayIdentifier = monitor[@"Display Identifier"];
                NSArray *spaces = monitor[@"Spaces"];
                NSDictionary *currentSpace = monitor[@"Current Space"];
                
                BOOL isMatch = NO;
                if ([displayIdentifier isEqualToString:@"Main"] && isMain) {
                    isMatch = YES;
                } else if ([displayIdentifier length] == 36) {
                    // Match by desktop count and position
                    NSUInteger spaceCount = [spaces count];
                    if (spaceCount == 2 && bounds.origin.x > 0) {
                        isMatch = YES;  // Laptop
                    } else if (spaceCount == 4 && bounds.origin.x < 0) {
                        isMatch = YES;  // Vertical
                    }
                }
                
                if (isMatch && currentSpace) {
                    NSNumber *spaceID = currentSpace[@"ManagedSpaceID"];
                    if (spaceID && spaces) {
                        // Find index of this space
                        for (NSUInteger j = 0; j < [spaces count]; j++) {
                            NSDictionary *space = spaces[j];
                            NSNumber *sid = space[@"ManagedSpaceID"];
                            if ([sid isEqual:spaceID]) {
                                uint32_t desktopNum = (uint32_t)(j + 1);
                                g_current_desktops[@(display_id)] = @(desktopNum);
                                break;
                            }
                        }
                    }
                    break;
                }
            }
        }
    }
    
    notify_state_change(EVENT_DESKTOP_SWITCH);
}

const char* event_type_to_string(EventType event_type) {
    switch (event_type) {
        case EVENT_MISSION_CONTROL_ACTIVE:
            return "MISSION_CONTROL_ACTIVE";
        case EVENT_MISSION_CONTROL_INACTIVE:
            return "MISSION_CONTROL_INACTIVE";
        case EVENT_DESKTOP_SWITCH:
            return "DESKTOP_SWITCH";
        case EVENT_DESKTOP_ADDED:
            return "DESKTOP_ADDED";
        case EVENT_DESKTOP_REMOVED:
            return "DESKTOP_REMOVED";
        case EVENT_INITIAL_STATE:
            return "INITIAL_STATE";
        default:
            return "UNKNOWN";
    }
}