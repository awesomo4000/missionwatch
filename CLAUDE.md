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

## Current Status
Working on detecting Mission Control activation events via multi-finger swipe up gesture.