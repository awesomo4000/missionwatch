#ifndef DESKTOP_MONITOR_H
#define DESKTOP_MONITOR_H

#import <Foundation/Foundation.h>

@interface DesktopMonitor : NSObject

@property (nonatomic, strong) NSMutableDictionary *spacesPerDisplay;
@property (nonatomic, strong) NSMutableDictionary *displayInfo;

- (instancetype)init;
- (void)startPolling;
- (void)stopPolling;

@end

#endif