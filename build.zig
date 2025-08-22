const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "missionwatch",
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });

    exe.addCSourceFile(.{
        .file = b.path("src/mission_control.m"),
        .flags = &.{"-fobjc-arc"},
    });
    exe.addCSourceFile(.{
        .file = b.path("src/desktop_monitor.m"),
        .flags = &.{"-fobjc-arc"},
    });
    exe.addCSourceFile(.{
        .file = b.path("src/display_info.m"),
        .flags = &.{"-fobjc-arc"},
    });
    exe.addCSourceFile(.{
        .file = b.path("src/state.m"),
        .flags = &.{"-fobjc-arc"},
    });
    
    exe.addIncludePath(b.path("src"));
    
    exe.linkFramework("Foundation");
    exe.linkFramework("Cocoa");
    exe.linkFramework("CoreGraphics");
    exe.linkLibC();

    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());

    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);
}