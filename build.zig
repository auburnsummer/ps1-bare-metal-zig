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
    asset16: LazyPath,
    asset4_tex: LazyPath,
    asset4_palette: LazyPath,
    pcsx: bool,
) void {
    const step = b.step(name, "");

    var buffer: [64]u8 = @splat(0);

    const name_elf = std.mem.print(&buffer, "{s}.elf", .{name}) catch unreachable;

    const modexample = b.createModule(.{
        .root_source_file = path,
        .target = target,
        .optimize = .fast,
    });

    modexample.addImport("psx", modpsx);
    modexample.addImport("cornet", modcornet);
    modexample.addImport("rt", modrt);

    modexample.addAnonymousImport("test16bpp.dat", .{
        .root_source_file = asset16,
    });
    modexample.addAnonymousImport("test4bpp.texture.dat", .{
        .root_source_file = asset4_tex,
    });
    modexample.addAnonymousImport("test4bpp.palette.dat", .{
        .root_source_file = asset4_palette,
    });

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

    const out_path = std.mem.print(&buffer, "zig-out/bin/{s}.psexe", .{name}) catch unreachable;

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

    const asset16 = b.addSystemCommand(&.{"python"});
    asset16.addArg("./tools/convertImage.py");
    asset16.addFileArg2(b.path("./assets/test16bpp.png"), .{});
    const asset16_path = asset16.addOutputFileArg2("test16bpp.dat", .{});

    const asset4 = b.addSystemCommand(&.{"python"});
    asset4.addArgs(&.{ "./tools/convertImage.py", "--bpp=4" });
    asset4.addFileArg2(b.path("./assets/test4bpp.png"), .{});
    const asset4_img_path = asset4.addOutputFileArg2("test4bpp.texture.dat", .{});
    const asset4_clut_path = asset4.addOutputFileArg2("test4bpp.palette.dat", .{});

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
    }, .{
        .name = "04_textures",
        .path = b.path("src/examples/04_textures/main.zig"),
    }, .{
        .name = "05_palettes",
        .path = b.path("src/examples/05_palettes/main.zig"),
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
            asset16_path,
            asset4_img_path,
            asset4_clut_path,
            pcsx,
        );
    }
}
