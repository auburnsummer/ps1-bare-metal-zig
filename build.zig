const std = @import("std");

const LazyPath = std.Build.LazyPath;
const Module = std.Build.Module;
const ResolvedTarget = std.Build.ResolvedTarget;

fn addExample(
    b: *std.Build,
    target: ResolvedTarget,
    name: []const u8,
    path: LazyPath,
    modpsx: *Module,
    modcornet: *Module,
    modrt: *Module,
    pcsx: bool,
) error{NoSpaceLeft}!void {
    const step = b.step(name, "");

    var buffer: [64]u8 = @splat(0);

    const name_elf = try std.mem.print(&buffer, "{s}.elf", .{name});

    const modexample = b.createModule(.{
        .root_source_file = path,
        .target = target,
        .optimize = .fast,
    });

    modexample.addImport("psx", modpsx);
    modexample.addImport("cornet", modcornet);
    modexample.addImport("rt", modrt);

    var entry = b.addExecutable(.{
        .name = name_elf,
        .use_lld = true,
        .use_llvm = true,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/examples/entry.zig"),
            .target = target,
            .optimize = .fast,
        }),
    });
    entry.root_module.addImport("main", modexample);
    entry.root_module.addImport("psx", modpsx);
    entry.root_module.addImport("cornet", modcornet);
    entry.root_module.addImport("rt", modrt);

    entry.setLinkerScript(b.path("tools/executable.ld"));
    entry.bundle_compiler_rt = false;
    entry.bundle_ubsan_rt = false;

    const install_entry = b.addInstallArtifact(entry, .{});

    const out_path = try std.mem.print(&buffer, "zig-out/bin/{s}.psexe", .{name});

    const tool_run = b.addSystemCommand(&.{"python"});
    tool_run.addArg("./tools/convertExecutable.py");
    tool_run.addFileArg2(entry.getEmittedBin(), .{});
    tool_run.addFileArg2(b.path(out_path), .{});

    tool_run.step.dependOn(&install_entry.step);
    step.dependOn(&tool_run.step);
    b.getInstallStep().dependOn(&tool_run.step);

    if (pcsx) {
        const pcsx_run = b.addSystemCommand(&.{"pcsx-redux"});
        pcsx_run.addFileArg2(b.path(out_path), .{
            .prefix = "-exe=",
        });
        pcsx_run.step.dependOn(&tool_run.step);
        step.dependOn(&pcsx_run.step);
    }
}

const Example = struct {
    name: []const u8,
    path: std.Build.LazyPath,
};

pub fn build(b: *std.Build) void {
    const pcsx = b.option(bool, "pcsx", "open file in pcsx-redux") orelse false;
    const target = b.resolveTargetQuery(.{
        .os_tag = .psx,
        .cpu_arch = .mipsel,
    });

    const modpsx = b.addModule("psx", .{
        .root_source_file = b.path("src/psx/root.zig"),
        .target = target,
        .optimize = .fast,
    });

    const modcornet = b.addModule("cornet", .{
        .root_source_file = b.path("src/cornet/root.zig"),
        .target = target,
        .optimize = .fast,
    });
    modcornet.addImport("psx", modpsx);

    const modrt = b.addModule("rt", .{
        .root_source_file = b.path("src/rt/root.zig"),
        .target = target,
        .optimize = .fast,
        .no_builtin = true,
    });
    modrt.addImport("psx", modrt);

    const examples = [_]Example{ .{
        .name = "00_helloWorld",
        .path = b.path("src/examples/00_helloWorld/main.zig"),
    }, .{
        .name = "01_basicGraphics",
        .path = b.path("src/examples/01_basicGraphics/main.zig"),
    }, .{
        .name = "02_doubleBuffer",
        .path = b.path("src/examples/02_doubleBuffer/main.zig"),
    }, .{
        .name = "03_dmaChain",
        .path = b.path("src/examples/03_dmaChain/main.zig"),
    } };
    for (examples) |example| {
        addExample(
            b,
            target,
            example.name,
            example.path,
            modpsx,
            modcornet,
            modrt,
            pcsx,
        ) catch unreachable;
    }
}
