# MissionWatch Project

## Overview
MissionWatch is a macOS utility that monitors Mission Control events and desktop switching, with the goal of providing custom desktop naming capabilities.

## Project Goals
1. Detect when Mission Control is launched (multi-finger swipe up)
2. Detect desktop switching events and print current desktop name
3. Allow users to list desktops via CLI
4. Store custom desktop names in ~/.missionwatch
5. Display custom names as overlay graphics (similar to default desktop names)
6. Track desktop add/remove events for syncing
7. Show horizontal overlay bar with custom desktop names when Mission Control is active

## Technical Details
- Uses Objective-C bridge for Apple APIs (easier than Swift for this use case)
- Zig as the main language with C interop
- Monitors NSDistributedNotificationCenter for Mission Control events
- Uses NSWorkspace notifications for space changes

## Build & Run
```bash
zig build
./zig-out/bin/missionwatch
```

## Testing
Run the binary in a separate tmux pane for easier UI testing:
```bash
tmux send-keys -t 1 "./zig-out/bin/missionwatch" Enter
```

## Current Status (Updated - 08/21/2025)

### What's Working
✅ **Mission Control Detection**: Successfully detects when Mission Control activates/deactivates by monitoring Dock-owned full-screen windows
✅ **Desktop Switching**: Detects desktop switches using NSWorkspace.activeSpaceDidChangeNotification 
✅ **Per-Display Tracking**: Uses mouse position to determine which display's desktop actually switched (macOS always switches the desktop where the mouse is)
✅ **Desktop Addition/Deletion Detection**: Polls NSUserDefaults every 0.76 seconds to detect when desktops are added or removed
✅ **Clean Output Format**: Outputs events as "Display ID | Resolution | Event Type"

### Technical Implementation
- **NSApplication Initialization**: Required for NSWorkspace notifications to work properly
- **Notification Center**: Must use `[[NSWorkspace sharedWorkspace] notificationCenter]` NOT the default notification center
- **Display Identification**: Uses CGDirectDisplayID for consistent display tracking
- **Window Monitoring**: Separate thread monitors Dock windows to detect Mission Control state
- **Desktop Monitoring**: Separate DesktopMonitor class polls NSUserDefaults for space configuration changes
- **Optimal Polling**: 0.76 second interval (per URAT organization recommendations)

### Key Discoveries
1. NSWorkspace notifications require NSApplication initialization with activation policy
2. Mouse position determines which display's desktop switches (not window changes)
3. Dock creates full-screen invisible windows when Mission Control is active
4. Desktop numbering doesn't need to match Apple's - we can use our own system

### Recent Changes
- Added desktop addition/deletion detection via NSUserDefaults polling
- Factored desktop monitoring into separate `desktop_monitor.h/m` files
- Removed unnecessary keyboard event tap (Mission Control detection works regardless of trigger method)
- Set polling interval to 0.76 seconds for optimal responsiveness
- Cleaned up code organization and removed redundant functionality

### Next Steps
1. Implement CLI to list desktops
2. Add functionality to store custom desktop names in ~/.missionwatch
3. Create overlay graphics to display custom desktop names
4. Track desktop add/remove events for syncing
5. Implement horizontal overlay bar for Mission Control view