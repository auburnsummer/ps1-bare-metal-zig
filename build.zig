const std = @import("std");

const LazyPath = std.Build.LazyPath;
const Module = std.Build.Module;
const ResolvedTarget = std.Build.ResolvedTarget;

fn addExample(b: *std.Build, target: ResolvedTarget, name: []const u8, path: LazyPath, modpsx: *Module) error{NoSpaceLeft}!void {
    var buffer: [64]u8 = @splat(0);

    const name_elf = try std.mem.print(&buffer, "{s}.elf", .{name});

    const example = b.addExecutable(.{
        .name = name_elf,
        .use_lld = true,
        .use_llvm = true,
        .root_module = b.createModule(.{
            .root_source_file = path,
            .target = target,
            .optimize = .fast,
        }),
    });
    example.root_module.addImport("psx", modpsx);
    example.setLinkerScript(b.path("tools/executable.ld"));
    example.bundle_compiler_rt = false;
    example.bundle_ubsan_rt = false;

    b.installArtifact(example);

    const out_path = try std.mem.print(&buffer, "zig-out/bin/{s}.psexe", .{name});

    const tool_run = b.addSystemCommand(&.{"python"});
    tool_run.addArg("./tools/convertExecutable.py");
    tool_run.addFileArg2(example.getEmittedBin(), .{});
    tool_run.addFileArg2(b.path(out_path), .{});

    b.getInstallStep().dependOn(&tool_run.step);
}

pub fn build(b: *std.Build) void {
    const target = b.resolveTargetQuery(.{
        .os_tag = .psx,
        .cpu_arch = .mipsel,
    });

    const modpsx = b.addModule("psx", .{
        .root_source_file = b.path("src/psx/root.zig"),
        .target = target,
        .optimize = .fast,
    });

    addExample(b, target, "00_helloWorld", b.path("./src/examples/00_helloWorld/main.zig"), modpsx) catch unreachable;
    addExample(b, target, "01_basicGraphics", b.path("./src/examples/01_basicGraphics/main.zig"), modpsx) catch unreachable;
}
