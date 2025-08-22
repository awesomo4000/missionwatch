const std = @import("std");
const desktop_config = @import("desktop_config.zig");
const display_info = @import("display_info.zig");
const c = @cImport({
    @cInclude("mission_control.h");
    @cInclude("state.h");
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
    const command = if (args.len > 1 and !std.mem.eql(u8, args[1], "-t")) blk: {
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
            // Check for -t flag
            const use_tui = args.len > 1 and std.mem.eql(u8, args[1], "-t");
            
            if (use_tui) {
                try stdout.print("MissionWatch TUI Mode (Development)\n", .{});
                try stdout.print("===================================\n\n", .{});
                
                // Register state callback
                c.register_state_callback(&state_callback);
                
                // Trigger initial state
                c.notify_state_change(c.EVENT_INITIAL_STATE);
            } else {
                try stdout.print("MissionWatch started\n", .{});
                try stdout.print("Initializing displays...\n\n", .{});
            }
            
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
        \\  missionwatch -t                       Start in TUI mode (development)
        \\  missionwatch list                     List all desktops and their names
        \\  missionwatch displays                  Show connected display information
        \\  missionwatch genconfig                 Regenerate config with display info
        \\  missionwatch name <display> <num> <name>  Set desktop name
        \\  missionwatch help                     Show this help message
        \\
        \\Examples:
        \\  missionwatch                          # Start monitoring
        \\  missionwatch -t                       # Start with TUI
        \\  missionwatch list                     # Show all desktops
        \\  missionwatch displays                  # Show display IDs and resolutions
        \\  missionwatch genconfig                 # Update config with display info
        \\  missionwatch name 2 1 "Work"          # Name desktop 1 on display 2
        \\
        \\Configuration is stored in ~/.missionwatch
        \\
    , .{});
}

// State callback for TUI mode
fn state_callback(event_type: c.EventType, state_ptr: [*c]const c.SystemState) callconv(.C) void {
    if (state_ptr == null) return;
    const state = state_ptr[0];
    
    const stdout = std.io.getStdOut().writer();
    
    // Print event header
    stdout.print("\n=== State Update: {s} ===\n", .{c.event_type_to_string(event_type)}) catch return;
    
    // Print each display's state
    var i: u32 = 0;
    while (i < state.display_count) : (i += 1) {
        const display = state.displays[i];
        
        // Format display line  
        const name_slice = std.mem.sliceTo(&display.display_name, 0);
        stdout.print("Display {d} ({s:8}): Desktop {d} of {d}", .{
            display.display_id,
            if (name_slice.len > 8) name_slice[0..8] else name_slice,
            display.current_desktop,
            display.desktop_count,
        }) catch return;
        
        // Mark active display
        if (display.display_id == state.active_display_id) {
            stdout.print(" [ACTIVE]", .{}) catch return;
        }
        
        stdout.print("\n", .{}) catch return;
    }
    
    // Print Mission Control state
    stdout.print("Mission Control: {s}\n", .{
        if (state.mission_control_active) "Active" else "Inactive"
    }) catch return;
    
    stdout.print("\n", .{}) catch return;
}