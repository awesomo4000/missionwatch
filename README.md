# MissionWatch

A macOS tool that monitors Mission Control events and lets you name your desktops.

## What it does

- Detects when Mission Control opens/closes
- Tracks desktop switches per display
- Monitors desktop additions and deletions
- Lets you assign custom names to desktops

## Installation

```bash
zig build
```

Requires Zig 0.14+ and macOS.

## Usage

Start monitoring:
```bash
missionwatch
```

List your desktops:
```bash
missionwatch list
```

Name a desktop:
```bash
missionwatch name 2 1 "Work"    # Names desktop 1 on display 2
```

See which displays you have:
```bash
missionwatch displays
```

## Configuration

Desktop names are stored in `~/.missionwatch`. It's a simple text file you can edit directly if you want.

Format: `display_id:desktop_num:name`

## Examples

```bash
# See what displays are connected
$ missionwatch displays
ID       | Name         | Resolution  | Type
---------|--------------|-------------|----------
       1 |       Laptop |  1728x1117  | Extended
       2 |         Main |  3200x1800  | Main
       3 |     Vertical |  1080x1920  | Extended

# Name some desktops
$ missionwatch name 2 1 "Work"
$ missionwatch name 2 2 "Personal"
$ missionwatch name 2 3 "Gaming"

# Start monitoring
$ missionwatch
Display 2 | 3200x1800 | Desktop Switch
All Displays | All Resolutions | All Desktops | Mission Control Active
Display 2 | 3200x1800 | Desktop Added (ID: 1082, Total: 11)
```

## Notes

- Polls for desktop changes every 0.76 seconds
- Doesn't require accessibility permissions
- Works with any Mission Control trigger (keyboard, trackpad, hot corners)

## License

MIT