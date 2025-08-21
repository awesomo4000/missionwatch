const std = @import("std");
const fs = std.fs;
const print = std.debug.print;
const display_info = @import("display_info.zig");

pub const Desktop = struct {
    display_id: u32,
    desktop_num: u32,
    name: []const u8,
    space_id: ?u32 = null,  // Optional space ID from macOS
};

pub const DesktopConfig = struct {
    allocator: std.mem.Allocator,
    desktops: std.ArrayList(Desktop),
    config_path: []const u8,

    pub fn init(allocator: std.mem.Allocator) !DesktopConfig {
        const home = std.process.getEnvVarOwned(allocator, "HOME") catch |err| switch (err) {
            error.EnvironmentVariableNotFound => return error.NoHomeDirectory,
            else => return err,
        };
        defer allocator.free(home);
        const config_path = try std.fmt.allocPrint(allocator, "{s}/.missionwatch", .{home});
        
        var config = DesktopConfig{
            .allocator = allocator,
            .desktops = std.ArrayList(Desktop).init(allocator),
            .config_path = config_path,
        };
        
        try config.loadOrInitialize();
        return config;
    }

    pub fn deinit(self: *DesktopConfig) void {
        for (self.desktops.items) |desktop| {
            self.allocator.free(desktop.name);
        }
        self.desktops.deinit();
        self.allocator.free(self.config_path);
    }

    fn loadOrInitialize(self: *DesktopConfig) !void {
        const file = fs.openFileAbsolute(self.config_path, .{}) catch |err| switch (err) {
            error.FileNotFound => {
                // File doesn't exist, create with defaults
                try self.initializeDefaults();
                try self.save();
                return;
            },
            else => return err,
        };
        defer file.close();

        // Read existing config
        const contents = try file.readToEndAlloc(self.allocator, 1024 * 1024); // 1MB max
        defer self.allocator.free(contents);

        try self.parse(contents);
    }

    fn initializeDefaults(self: *DesktopConfig) !void {
        // For now, create some default desktops
        // In practice, we'd query the actual desktop state from macOS
        
        // Main display defaults
        var i: u32 = 1;
        while (i <= 3) : (i += 1) {
            const name = try std.fmt.allocPrint(self.allocator, "Desktop {d}", .{i});
            try self.desktops.append(.{
                .display_id = 2,  // Main display (from our monitoring)
                .desktop_num = i,
                .name = name,
            });
        }
    }

    fn parse(self: *DesktopConfig, contents: []const u8) !void {
        var lines = std.mem.tokenizeScalar(u8, contents, '\n');
        
        while (lines.next()) |line| {
            // Skip comments and empty lines
            if (line.len == 0 or line[0] == '#') continue;
            
            // Parse format: display_id:desktop_num:name[:space_id]
            var parts = std.mem.tokenizeScalar(u8, line, ':');
            
            const display_str = parts.next() orelse continue;
            const desktop_str = parts.next() orelse continue;
            const name_str = parts.next() orelse continue;
            const space_str = parts.next(); // Optional
            
            const display_id = std.fmt.parseInt(u32, display_str, 10) catch continue;
            const desktop_num = std.fmt.parseInt(u32, desktop_str, 10) catch continue;
            const name = try self.allocator.dupe(u8, name_str);
            
            var desktop = Desktop{
                .display_id = display_id,
                .desktop_num = desktop_num,
                .name = name,
            };
            
            if (space_str) |space| {
                desktop.space_id = std.fmt.parseInt(u32, space, 10) catch null;
            }
            
            try self.desktops.append(desktop);
        }
    }

    pub fn save(self: *DesktopConfig) !void {
        const file = try fs.createFileAbsolute(self.config_path, .{});
        defer file.close();
        
        const writer = file.writer();
        
        // Get current display info for the header
        var displays = try display_info.DisplayInfo.init(self.allocator);
        defer displays.deinit();
        
        try displays.generateConfigHeader(writer);
        
        for (self.desktops.items) |desktop| {
            if (desktop.space_id) |space_id| {
                try writer.print("{d}:{d}:{s}:{d}\n", .{
                    desktop.display_id,
                    desktop.desktop_num,
                    desktop.name,
                    space_id,
                });
            } else {
                try writer.print("{d}:{d}:{s}\n", .{
                    desktop.display_id,
                    desktop.desktop_num,
                    desktop.name,
                });
            }
        }
    }

    pub fn listDesktops(self: *DesktopConfig) !void {
        const stdout = std.io.getStdOut().writer();
        
        if (self.desktops.items.len == 0) {
            try stdout.print("No desktops configured.\n", .{});
            return;
        }
        
        try stdout.print("Display ID | Desktop | Name\n", .{});
        try stdout.print("---------- | ------- | ----\n", .{});
        
        var current_display: ?u32 = null;
        for (self.desktops.items) |desktop| {
            // Add separator between displays
            if (current_display) |cd| {
                if (cd != desktop.display_id) {
                    try stdout.print("---------- | ------- | ----\n", .{});
                }
            }
            current_display = desktop.display_id;
            
            try stdout.print("{d:10} | {d:7} | {s}", .{
                desktop.display_id,
                desktop.desktop_num,
                desktop.name,
            });
            
            if (desktop.space_id) |space_id| {
                try stdout.print(" (Space ID: {d})", .{space_id});
            }
            try stdout.print("\n", .{});
        }
    }

    pub fn getDesktop(self: *DesktopConfig, display_id: u32, desktop_num: u32) ?*Desktop {
        for (self.desktops.items) |*desktop| {
            if (desktop.display_id == display_id and desktop.desktop_num == desktop_num) {
                return desktop;
            }
        }
        return null;
    }

    pub fn setDesktopName(self: *DesktopConfig, display_id: u32, desktop_num: u32, name: []const u8) !void {
        if (self.getDesktop(display_id, desktop_num)) |desktop| {
            self.allocator.free(desktop.name);
            desktop.name = try self.allocator.dupe(u8, name);
        } else {
            // Create new desktop entry
            const new_name = try self.allocator.dupe(u8, name);
            try self.desktops.append(.{
                .display_id = display_id,
                .desktop_num = desktop_num,
                .name = new_name,
            });
        }
    }
};