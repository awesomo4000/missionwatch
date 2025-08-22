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

## Current Status (Updated - 12/21/2024)

### What's Working
✅ **Mission Control Detection**: Successfully detects when Mission Control activates/deactivates by monitoring Dock-owned full-screen windows
✅ **Desktop Switching**: Detects desktop switches using NSWorkspace.activeSpaceDidChangeNotification 
✅ **Per-Display Tracking**: Uses mouse position to determine which display's desktop actually switched (macOS always switches the desktop where the mouse is)
✅ **Desktop Addition/Deletion Detection**: Polls NSUserDefaults every 0.76 seconds to detect when desktops are added or removed
✅ **Display Position Tracking**: Uses DisplaySignature (x, y, width, height) as stable display identifier
✅ **TUI Mode**: Added -t flag for development TUI showing display/desktop state in real-time
✅ **Event Callback System**: Stateless architecture that re-reads all state on each event
✅ **Desktop Count Detection**: Correctly identifies desktop counts per display (Main: 12, Right: 2, Left: 4)

### Technical Implementation
- **NSApplication Initialization**: Required for NSWorkspace notifications to work properly
- **Notification Center**: Must use `[[NSWorkspace sharedWorkspace] notificationCenter]` NOT the default notification center
- **Display Identification**: Uses DisplaySignature struct (position + size) instead of volatile CGDirectDisplayID
- **Window Monitoring**: Separate thread monitors Dock windows to detect Mission Control state
- **Desktop Monitoring**: Separate DesktopMonitor class polls NSUserDefaults for space configuration changes
- **Optimal Polling**: 0.76 second interval (per URAT organization recommendations)
- **UUID Matching**: Matches display UUIDs to physical displays using position/desktop count heuristics

### Key Discoveries
1. NSWorkspace notifications require NSApplication initialization with activation policy
2. Mouse position determines which display's desktop switches (not window changes)
3. Dock creates full-screen invisible windows when Mission Control is active
4. Desktop numbering doesn't need to match Apple's - we can use our own system

### Recent Changes (Session 3)
- Implemented DisplaySignature struct for stable display identification
- Fixed display UUID to CGDirectDisplayID mapping using position/size matching
- Added position-based display naming (Left, Main, Right)
- Enhanced `displays` command to show position coordinates
- Added debug output for tracking desktop switch events
- Fixed Mission Control state tracking using global flag

### Event Callback Architecture
- **No shared state**: Each event triggers complete state re-read
- **Simple callback**: `void callback(EventType, SystemState*)`
- **State structure**: Contains all displays, desktops, Mission Control status
- **Event types**: MISSION_CONTROL_ACTIVE/INACTIVE, DESKTOP_SWITCH, DESKTOP_ADDED/REMOVED
- **Integration**: Added `notify_state_change()` calls alongside existing printf statements

### Current Issues to Fix
1. **Desktop number not updating on switch**: While desktop switch events fire, the current desktop number doesn't update when switching (stays at Desktop 4 even when switching to other desktops)
2. **Desktop numbering mismatch**: Our desktop numbers (1-12) may not match Mission Control's visual numbering

### File Structure
```
src/
├── main.zig                 # CLI entry point with commands
├── desktop_config.zig       # Desktop name configuration
├── display_info.zig/h/m     # Display information retrieval
├── state.h/m               # Event callback system
├── mission_control.h/m      # Mission Control & desktop switch detection
├── desktop_monitor.h/m      # Desktop add/remove polling
└── build.zig               # Build configuration
```

### Display Configuration
- Display 2 (3200x1800 at 0,0): Main display, 12 desktops
- Display 1 (1728x1117 at 3200,311): Right/Laptop display, 2 desktops  
- Display 3 (1080x1920 at -1080,0): Left/Vertical monitor, 4 desktops
- Uses UUID identifiers in com.apple.spaces.plist
- Display position used as stable identifier (DisplaySignature)

### Next Steps
1. Implement CLI to list desktops
2. Add functionality to store custom desktop names in ~/.missionwatch
3. Create overlay graphics to display custom desktop names
4. Track desktop add/remove events for syncing
5. Implement horizontal overlay bar for Mission Control view