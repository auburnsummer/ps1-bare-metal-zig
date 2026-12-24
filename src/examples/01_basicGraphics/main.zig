// ps1-bare-metal - Copyright (C) 2023-2026 spicyjpeg
// ps1-bare-metal-zig - Copyright (c) 2026 auburnsummer
// SPDX-License-Identifier: MIT

// In this tutorial we will initialize the GPU and display some simple
// hardware-rendered graphics (namely, a shaded triangle).
//
// While the PS1's may appear daunting, its principle of operation is in
// fact very simple. At a high level it is a "rasterization machine" that
// draws triangles, quads, rectangles, and lines in 2D screen space, and displays a
// rectangular cutout of its 1024x512x16bpp (bits per pixel) framebuffer.
// The framebuffer resides in dedicated VRAM (not directly accessible from the CPU).
//
// It is controlled using two I/O registers:
//  - GP0: For "slow" drawing commands, backed by a 16-word queue
//  - GP1: For control commands that take effect immediately
//
// We're going to see how to configure the video output and draw our triangle by
// writing appropriate commands to these registers.

const std = @import("std");
const stdio = @import("cornet").stdio;
const gpu = @import("psx").gpu;
const gp1 = @import("psx").gp1;
const gp0 = @import("psx").gp0;

const SCREEN_HRES: gpu.HorizontalResolution = .res_320;
const SCREEN_VRES: gpu.VerticalResolution = .res_240;
const SCREEN_WIDTH = 320;
const SCREEN_HEIGHT = 240;

fn setupGpu(
    mode: gpu.VideoMode,
    horiz_res: gpu.HorizontalResolution,
    vert_res: gpu.VerticalResolution,
    width: u32,
    height: u32,
) void {
    // Set the origin of the displayed framebuffer relative to the GPU's
    // internal video clocks. The values below will center the picture on most
    // modern displays and upscalers, but may need adjustments on older CRTs.
    const x = 0x760;
    const y: u32 = if (mode == .pal) 0xa3 else 0x88;

    // Set the exact number of pixels that will be sent to the display
    // horizontally and vertically around the origin. These values are again
    // in GPU clock units rather than pixels, so they are dependent on the
    // selected resolution (see below).
    const offset_x = (width * gp1.clockMultiplierH(horiz_res)) / 2;
    const offset_y = (height / gp1.clockDividerV(vert_res)) / 2;

    // Reset the GPU and apply the calculated display range using GP1 commands.
    gpu.GP1.* = gp1.reset();
    gpu.GP1.* = gp1.fbRangeH(.{
        .x1 = @truncate(x - offset_x),
        .x2 = @truncate(x + offset_x),
    });
    gpu.GP1.* = gp1.fbRangeV(.{
        .y1 = @truncate(y - offset_y),
        .y2 = @truncate(y + offset_y),
    });

    // Set the video mode and resolution. This setting is separate from the
    // display range and controls how fast pixels are output (thus affecting
    // aspect ratio) rather than just cropping the image. The GPU provides a
    // number of fixed horizontal (256, 320, 368, 512, 640) and vertical
    // (240/256, 480/512 with interlace) resolutions to pick from.
    gpu.GP1.* = gp1.fbMode(.{
        .horiz_res1 = @truncate(@backingInt(horiz_res) >> 1),
        .horiz_res2 = @truncate(@backingInt(horiz_res) & 1),
        .vert_res = vert_res,
        .color_depth = .bits_15,
        .mode = mode,
        .vert_interlace = vert_res == .res_480,
        .flip_horiz = false,
    });

    // Turn on the video output
    gpu.GP1.* = gp1.displayBlank(false);
}

fn waitForGp0Ready() void {
    while (!gpu.STAT.idle) {}
}

pub fn main() noreturn {
    // This sets up SIO1 in the same way as 00_helloWorld does.
    // After this is called, we may use `std.log.info` etc to print to SIO1.
    // If you're wondering how hooking up `std.log.info` to SIO1 works, see `entry.zig`.
    stdio.enableSio1Logging();

    // Read the GPU's status register to check if it was left
    // in PAL or NTSC mode by the BIOS or loader, in order to keep
    // using the same mode.
    const mode = gpu.STAT.mode;
    if (mode == .pal) {
        std.log.info("PAL!", .{});
    } else {
        std.log.info("NTSC!", .{});
    }

    setupGpu(mode, SCREEN_HRES, SCREEN_VRES, SCREEN_WIDTH, SCREEN_HEIGHT);

    // Wait for the GPU to become ready for command words, then send some basic
    // GP0 commands to enable dithering and set up the scissoring region. All X/Y
    // coordinates will be relative to the origin point we set here.
    // Pixels drawn outside the scissoring region will be automatically clipped.
    waitForGp0Ready();
    gpu.GP0.* = gp0.setPage(.{ .dither = true });
    gpu.GP0.* = gp0.fbOffset1(0, 0);
    gpu.GP0.* = gp0.fbOffset2(SCREEN_WIDTH - 1, SCREEN_HEIGHT - 1);
    gpu.GP0.* = gp0.fbOrigin(0, 0);

    // Send a 3 word VRAM fill command to quickly fill our drawing area with
    // solid gray. Note this is one of the few commands that bypass the origin
    // setting and always use absolute VRAM coordinates.
    gpu.GP0.* = gp0.vramFill(.{
        .r = 64,
        .g = 64,
        .b = 64,
    });
    gpu.GP0.* = gp0.xy(0, 0);
    gpu.GP0.* = gp0.xy(SCREEN_WIDTH, SCREEN_HEIGHT);

    // Draw a Gouraud shaded triangle whose vertices are red, green and blue
    // respectively at the center of our area. The length of a triangle command
    // varies depending on whether Gouraud shading and/or texturing are enabled;
    // if we were to draw a flat shaded triangle instead, it would shorten to 4
    // words as we wouldn't have to provide the second and third vertex colors.
    gpu.GP0.* = gp0.polygon(.{
        .color = .{ .r = 255 },
        .shape = .triangle,
        .gourand = true,
    });
    gpu.GP0.* = gp0.xy(SCREEN_WIDTH / 2, 32);
    gpu.GP0.* = gp0.rgb(.{ .g = 255 });
    gpu.GP0.* = gp0.xy(32, SCREEN_HEIGHT - 32);
    gpu.GP0.* = gp0.rgb(.{ .b = 255 });
    gpu.GP0.* = gp0.xy(SCREEN_WIDTH - 32, SCREEN_HEIGHT - 32);

    // We sent 13 words to GP0 in total here, so they'll all fit in the
    // 16-word queue. However, if we were to send more than 16, we'd need
    // to wait for GP0 to be ready between batches. Later, we'll learn about a
    // PS1 peripheral, the DMA controller, which can manage this automatically.

    // Point the display side of the GPU at what we've just rendered.
    gpu.GP1.* = gp1.fbOffset(0, 0);

    while (true) {}
}
