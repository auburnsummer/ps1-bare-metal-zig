// ps1-bare-metal - Copyright (C) 2023-2026 spicyjpeg
// ps1-bare-metal-zig - Copyright (c) 2026 auburnsummer
// SPDX-License-Identifier: MIT

// We saw how to initialize the GPU and get basic graphics on screen in the last
// tutorial. It's now time to add motion to the mix: we're going to draw a
// square bouncing around the screen, DVD player screensaver style. This may
// sound simple, but there are a few caveats we'll have to look out for.
//
// We need some sort of timer for our animation, synchronized to the display
// output so that the position of our square is only updated once per frame;
// moreover, we shouldn't draw to the area of VRAM that is currently being sent
// to the display (doing so would introduce screen tearing and flicker). We are
// thus going to keep *two* frames in VRAM, drawing one while the other is being
// displayed, then swap them and run our update logic each time the GPU is done
// sending the previous frame (i.e. during the vertical sync/blanking interval).
// This will also cap our frame rate to the display's refresh rate (50 or 60Hz
// depending on video mode).
//
// This is a common practice known as page flipping or double buffering. You can
// read more about it here if you are not familiar with it:
//  https://gameprogrammingpatterns.com/double-buffer.html

// NOTE: many shared functions introduced in previous examples will be
// omitted and copies from the `cornet` library will be used instead.

const graphics = @import("cornet").graphics;
const stdio = @import("cornet").stdio;
const gpu = @import("psx").gpu;
const gp0 = @import("psx").gp0;
const gp1 = @import("psx").gp1;
const irq = @import("psx").irq;
const std = @import("std");

const SCREEN_HRES: gpu.HorizontalResolution = .res_320;
const SCREEN_VRES: gpu.VerticalResolution = .res_240;
const SCREEN_WIDTH = 320;
const SCREEN_HEIGHT = 240;

fn waitForVsync() void {
    // Acknowledge the vertical blanking signal...
    irq.STAT.vblank = false;
    // ...then wait for the GPU to set it again.
    while (!irq.STAT.vblank) {}
}

pub fn main() noreturn {
    stdio.enableSio1Logging();
    graphics.setupGpu(
        gpu.STAT.mode,
        SCREEN_HRES,
        SCREEN_VRES,
        SCREEN_WIDTH,
        SCREEN_HEIGHT,
    );

    var x: i16 = 0;
    var y: i16 = 0;
    var dx: i16 = 1;
    var dy: i16 = 1;

    var second_buffer = false;

    while (true) {
        // Determine where in VRAM to draw the next frame. We'll arrange the two
        // framebuffers horizontally, at (0, 0) and (SCREEN_WIDTH, 0) respectively,
        // and alternate between them each frame.
        const buffer_x: i32 = if (second_buffer) SCREEN_WIDTH else 0;
        const buffer_y: i32 = 0;

        std.log.info("{d}", .{buffer_x});

        // Set the scissoring region to match the current buffer and enable
        // dithering.
        graphics.waitForGp0Ready();
        gpu.GP0.* = gp0.setPage(.{ .dither = true });
        gpu.GP0.* = gp0.fbOffset1(
            @abs(buffer_x),
            @abs(buffer_y),
        );
        gpu.GP0.* = gp0.fbOffset2(
            @abs(buffer_x + SCREEN_WIDTH - 1),
            @abs(buffer_y + SCREEN_HEIGHT - 1),
        );

        gpu.GP0.* = gp0.fbOrigin(
            buffer_x,
            buffer_y,
        );

        graphics.waitForGp0Ready();
        // Clear the buffer by filling it with solid gray, then draw a yellow
        // bouncing square using a rectangle command.
        gpu.GP0.* = gp0.vramFill(.{ .r = 64, .g = 64, .b = 64 });
        // Recall that vramFill does not take into account the fbOrigin
        gpu.GP0.* = gp0.xy(buffer_x, buffer_y);
        gpu.GP0.* = gp0.xy(SCREEN_WIDTH, SCREEN_HEIGHT);

        graphics.waitForGp0Ready();
        // Bouncing square
        gpu.GP0.* = gp0.rectangle(.{
            .color = .{ .r = 255, .g = 255 },
        });
        gpu.GP0.* = gp0.xy(x, y);
        gpu.GP0.* = gp0.xy(32, 32);

        x += dx;
        y += dy;

        if (x <= 0 or x >= (SCREEN_WIDTH - 32)) {
            dx = -dx;
        }
        if (y <= 0 or y >= (SCREEN_HEIGHT - 32)) {
            dy = -dy;
        }

        // Wait for the GPU to finish drawing and enter vertical blanking, then
        // display the newly rendered frame and switch to the other buffer for the
        // next frame.
        graphics.waitForGp0Ready();
        waitForVsync();
        gpu.GP1.* = gp1.fbOffset(@abs(buffer_x), @abs(buffer_y));
        second_buffer = !second_buffer;
    }
}
