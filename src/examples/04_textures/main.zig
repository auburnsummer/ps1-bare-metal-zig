const gpu = @import("psx").gpu;
const gp1 = @import("psx").gp1;
const gp0 = @import("psx").gp0;
const dma = @import("psx").dma;

const graphics = @import("cornet").graphics;
const stdio = @import("cornet").stdio;

const std = @import("std");

// We're going to convert our texture into raw binary data using a Python script
// which is available to be embedded using @embedFile. See build.zig for details.
const imageData align(4) = @embedFile("test16bpp.dat").*;

const SCREEN_HRES: gpu.HorizontalResolution = .res_320;
const SCREEN_VRES: gpu.VerticalResolution = .res_240;
const SCREEN_WIDTH = 320;
const SCREEN_HEIGHT = 240;

fn sendVramData(
    data: *const anyopaque,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) void {
    std.log.info("{*}", .{data});
    graphics.waitForGpuDmaDone();

    std.log.info("1", .{});

    // Disconnect the GPU from DMA and manually send the GP0 command header to
    // kick off the VRAM upload.
    gpu.GP1.* = gp1.dmaDirection(.off);
    graphics.waitForGp0Ready();

    std.log.info("2", .{});

    gpu.GP0.* = gp0.vramWrite();
    gpu.GP0.* = gp0.xy(@bitCast(x), @bitCast(y));
    gpu.GP0.* = gp0.xy(@bitCast(width), @bitCast(height));

    // Calculate how many 32-bit words need to be sent based on the texture's
    // area, assuming 16bpp and rounding up.
    const length = ((width * height) + 1) / 2;

    // graphics.waitForGp0Ready(); <-- huh?? I need to comment this out for it to work but why

    std.log.info("3", .{});

    // length should be dividable by 16, DMA does blocks of 16
    if (length % 16 != 0) {
        unreachable;
    }

    std.log.info("4", .{});

    gpu.GP1.* = gp1.dmaDirection(.write);
    dma.BASE(.gpu).* = @intFromPtr(data);
    dma.BLOCK(.gpu).* = dma.DmaBlockControl{
        .words = 16,
        .blocks = @truncate(length / 16),
    };
    dma.CHAN(.gpu).* = dma.DmaChannelControl{
        .mode = .slice,
        .transfer_dir = .ram_to_device,
        .start = true,
    };
}

const VramBufferArea = struct {
    x: i32,
    y: i32,
};

const vram_buf_a: VramBufferArea = .{
    .x = 0,
    .y = 0,
};

const vram_buf_b: VramBufferArea = .{
    .x = SCREEN_WIDTH,
    .y = 0,
};

pub fn main() noreturn {
    stdio.enableSio1Logging();

    graphics.setupGpu(
        gpu.STAT.mode,
        SCREEN_HRES,
        SCREEN_VRES,
        SCREEN_WIDTH,
        SCREEN_HEIGHT,
    );

    std.log.info("{any}", .{imageData[0..3]});

    while (true) {
        sendVramData(
            &imageData,
            0,
            0,
            32,
            32,
        );
    }
}
