const std = @import("std");
const desktop_config = @import("desktop_config.zig");
const display_info = @import("display_info.zig");
const c = @cImport({
    @cInclude("mission_control.h");
});

const Command = enum {
    monitor,
    list,
    name,
    displays,
    genconfig,
    help,
};

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const args = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, args);

    const stdout = std.io.getStdOut().writer();

    // Parse command
    const command = if (args.len > 1) blk: {
        if (std.mem.eql(u8, args[1], "list")) {
            break :blk Command.list;
        } else if (std.mem.eql(u8, args[1], "name")) {
            break :blk Command.name;
        } else if (std.mem.eql(u8, args[1], "displays")) {
            break :blk Command.displays;
        } else if (std.mem.eql(u8, args[1], "genconfig")) {
            break :blk Command.genconfig;
        } else if (std.mem.eql(u8, args[1], "help") or std.mem.eql(u8, args[1], "--help")) {
            break :blk Command.help;
        } else {
            try stdout.print("Unknown command: {s}\n", .{args[1]});
            try printHelp();
            return;
        }
    } else Command.monitor;

    switch (command) {
        .monitor => {
            try stdout.print("MissionWatch started\n", .{});
            try stdout.print("Initializing displays...\n\n", .{});
            
            // Initialize desktop config
            var config = try desktop_config.DesktopConfig.init(allocator);
            defer config.deinit();
            
            // Start monitoring
            c.init_mission_control_observer();
            c.start_observing();
        },
        .list => {
            var config = try desktop_config.DesktopConfig.init(allocator);
            defer config.deinit();
            
            try config.listDesktops();
        },
        .name => {
            if (args.len < 5) {
                try stdout.print("Usage: missionwatch name <display_id> <desktop_num> <name>\n", .{});
                return;
            }
            
            const display_id = try std.fmt.parseInt(u32, args[2], 10);
            const desktop_num = try std.fmt.parseInt(u32, args[3], 10);
            const name = args[4];
            
            var config = try desktop_config.DesktopConfig.init(allocator);
            defer config.deinit();
            
            try config.setDesktopName(display_id, desktop_num, name);
            try config.save();
            
            try stdout.print("Set desktop {d} on display {d} to \"{s}\"\n", .{
                desktop_num, display_id, name
            });
        },
        .displays => {
            var displays = try display_info.DisplayInfo.init(allocator);
            defer displays.deinit();
            
            try displays.printDisplays();
        },
        .genconfig => {
            var config = try desktop_config.DesktopConfig.init(allocator);
            defer config.deinit();
            
            // Save with updated display header
            try config.save();
            
            try stdout.print("Regenerated config file at ~/.missionwatch\n", .{});
            try stdout.print("Display information has been added to the config header.\n", .{});
        },
        .help => {
            try printHelp();
        },
    }
}

fn printHelp() !void {
    const stdout = std.io.getStdOut().writer();
    try stdout.print(
        \\MissionWatch - macOS desktop monitoring and naming utility
        \\
        \\Usage:
        \\  missionwatch                          Start monitoring (default)
        \\  missionwatch list                     List all desktops and their names
        \\  missionwatch displays                  Show connected display information
        \\  missionwatch genconfig                 Regenerate config with display info
        \\  missionwatch name <display> <num> <name>  Set desktop name
        \\  missionwatch help                     Show this help message
        \\
        \\Examples:
        \\  missionwatch                          # Start monitoring
        \\  missionwatch list                     # Show all desktops
        \\  missionwatch displays                  # Show display IDs and resolutions
        \\  missionwatch genconfig                 # Update config with display info
        \\  missionwatch name 2 1 "Work"          # Name desktop 1 on display 2
        \\
        \\Configuration is stored in ~/.missionwatch
        \\
    , .{});
}