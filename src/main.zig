const std = @import("std");
const c = @cImport({
    @cInclude("mission_control.h");
});

pub fn main() !void {
    const stdout = std.io.getStdOut().writer();
    try stdout.print("MissionWatch started\n", .{});
    try stdout.print("Initializing displays...\n\n", .{});
    
    c.init_mission_control_observer();
    c.start_observing();
}