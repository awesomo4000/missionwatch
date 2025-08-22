#import <Foundation/Foundation.h>
#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#include "display_info.h"
#include <stdlib.h>

DisplayInfoC* get_display_info(uint32_t* count) {
    @autoreleasepool {
        NSArray *screens = [NSScreen screens];
        *count = (uint32_t)screens.count;
        
        if (*count == 0) {
            return NULL;
        }
        
        DisplayInfoC* displays = (DisplayInfoC*)malloc(sizeof(DisplayInfoC) * (*count));
        if (!displays) {
            return NULL;
        }
        
        CGDirectDisplayID mainDisplayID = CGMainDisplayID();
        
        for (NSUInteger i = 0; i < screens.count; i++) {
            NSScreen *screen = screens[i];
            NSDictionary *deviceDescription = [screen deviceDescription];
            NSNumber *screenNumber = deviceDescription[@"NSScreenNumber"];
            CGDirectDisplayID displayID = [screenNumber unsignedIntValue];
            
            // Get display bounds for position
            CGRect bounds = CGDisplayBounds(displayID);
            
            displays[i].id = displayID;
            displays[i].x = (int32_t)bounds.origin.x;
            displays[i].y = (int32_t)bounds.origin.y;
            displays[i].width = (uint32_t)bounds.size.width;
            displays[i].height = (uint32_t)bounds.size.height;
            displays[i].is_main = (displayID == mainDisplayID);
        }
        
        return displays;
    }
}

void free_display_info(DisplayInfoC* displays) {
    if (displays) {
        free(displays);
    }
}