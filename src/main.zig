const std = @import("std");
const c = @cImport({
    @cInclude("mission_control.h");
});

pub fn main() !void {
    const stdout = std.io.getStdOut().writer();
    try stdout.print("MissionWatch started. Monitoring Mission Control events...\n", .{});
    try stdout.print("Swipe up with multiple fingers to activate Mission Control\n", .{});
    try stdout.print("Press Ctrl+C to exit\n\n", .{});
    
    c.init_mission_control_observer();
    c.start_observing();
}