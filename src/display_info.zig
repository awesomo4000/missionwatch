const std = @import("std");
const c = @cImport({
    @cInclude("display_info.h");
});

pub const Display = struct {
    id: u32,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    is_main: bool,
    name: []const u8,  // Friendly name we assign
};

pub const DisplayInfo = struct {
    allocator: std.mem.Allocator,
    displays: std.ArrayList(Display),

    pub fn init(allocator: std.mem.Allocator) !DisplayInfo {
        var info = DisplayInfo{
            .allocator = allocator,
            .displays = std.ArrayList(Display).init(allocator),
        };
        try info.refresh();
        return info;
    }

    pub fn deinit(self: *DisplayInfo) void {
        for (self.displays.items) |display| {
            self.allocator.free(display.name);
        }
        self.displays.deinit();
    }

    pub fn refresh(self: *DisplayInfo) !void {
        // Clear existing displays
        for (self.displays.items) |display| {
            self.allocator.free(display.name);
        }
        self.displays.clearAndFree();

        // Get display info from C function
        var display_count: u32 = 0;
        const displays_ptr = c.get_display_info(&display_count);
        if (displays_ptr == null) {
            return error.FailedToGetDisplays;
        }
        defer c.free_display_info(displays_ptr);

        // Convert C structs to Zig structs
        const displays = displays_ptr[0..display_count];
        for (displays) |d| {
            const name = try self.assignDisplayName(d.id, d.x, d.y, d.width, d.height, d.is_main);
            try self.displays.append(.{
                .id = d.id,
                .x = d.x,
                .y = d.y,
                .width = d.width,
                .height = d.height,
                .is_main = d.is_main,
                .name = name,
            });
        }

        // Sort by display ID for consistent ordering
        std.mem.sort(Display, self.displays.items, {}, struct {
            fn lessThan(_: void, a: Display, b: Display) bool {
                return a.id < b.id;
            }
        }.lessThan);
    }

    fn assignDisplayName(self: *DisplayInfo, id: u32, x: i32, _: i32, width: u32, height: u32, is_main: bool) ![]const u8 {
        // Assign friendly names based on position
        _ = width;
        _ = height;
        _ = id;
        if (is_main) {
            return try self.allocator.dupe(u8, "Main");
        } else if (x < 0) {
            return try self.allocator.dupe(u8, "Left");
        } else if (x > 0) {
            return try self.allocator.dupe(u8, "Right");
        } else {
            return try self.allocator.dupe(u8, "Center");
        }
    }

    pub fn printDisplays(self: *DisplayInfo) !void {
        const stdout = std.io.getStdOut().writer();
        
        try stdout.print("Connected Displays:\n", .{});
        try stdout.print("ID       | Name         | Position       | Resolution  | Type\n", .{});
        try stdout.print("---------|--------------|----------------|-------------|----------\n", .{});
        
        for (self.displays.items) |display| {
            const type_str = if (display.is_main) "Main" else "Extended";
            try stdout.print("{d:8} | {s:12} | ({d:5},{d:5}) | {d:5}x{d:<5} | {s}\n", .{
                display.id,
                display.name,
                display.x,
                display.y,
                display.width,
                display.height,
                type_str,
            });
        }
    }

    pub fn generateConfigHeader(self: *DisplayInfo, writer: anytype) !void {
        try writer.print("# MissionWatch Desktop Configuration\n", .{});
        try writer.print("# Generated: {d}\n", .{std.time.timestamp()});
        try writer.print("#\n", .{});
        try writer.print("# Display Information:\n", .{});
        try writer.print("# --------------------\n", .{});
        
        for (self.displays.items) |display| {
            try writer.print("# Display {d}: {s} at ({d},{d}) size {d}x{d}", .{
                display.id,
                display.name,
                display.x,
                display.y,
                display.width,
                display.height,
            });
            if (display.is_main) {
                try writer.print(" [MAIN]", .{});
            }
            try writer.print("\n", .{});
        }
        
        try writer.print("#\n", .{});
        try writer.print("# Format: display_id:desktop_num:name[:space_id]\n", .{});
        try writer.print("# Lines starting with # are comments\n", .{});
        try writer.print("#\n", .{});
        try writer.print("# Example:\n", .{});
        try writer.print("#   2:1:Work       # First desktop on display 2\n", .{});
        try writer.print("#   2:2:Personal   # Second desktop on display 2\n", .{});
        try writer.print("#\n\n", .{});
    }
};