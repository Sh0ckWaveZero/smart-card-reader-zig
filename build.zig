const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Dependencies
    const websocket = b.dependency("websocket", .{
        .target = target,
        .optimize = optimize,
    });

    // Create the executable with a root module
    const exe = b.addExecutable(.{
        .name = "smart-card-reader-zig",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });

    // Add WebSocket module import to the root module
    exe.root_module.addImport("websocket", websocket.module("websocket"));

    const target_os = target.result.os.tag;
    if (target_os == .macos) {
        exe.linkFramework("PCSC");
    } else if (target_os == .windows) {
        exe.linkSystemLibrary("winscard");
    }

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
