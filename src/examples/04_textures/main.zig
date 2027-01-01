// ps1-bare-metal - Copyright (C) 2023-2026 spicyjpeg
// ps1-bare-metal-zig - Copyright (c) 2026 auburnsummer
// SPDX-License-Identifier: MIT

// The last example showed how to use the PS1's DMA controller to send commands
// to the GPU efficiently in the background. While that is the most common use
// case for DMA, the GPU's DMA channel has another crucial role: it allows for
// fast data transfer to and from VRAM, which is useful for uploading image data
// to VRAM to be used as a texture while drawing.
//
// This example shows how to upload raw 16-bits-per-pixel RGB image data embedded
// in the executable to an arbitrary location within the 1024x512 VRAM buffer, store
// its coordinates in the buffer and recall them later in order to draw a textured
// sprite on screen.
//
// This process involves dealing with a number of the PS1's GPU idiosyncracies, such
// as its lack of support for textures larger than 256x256 or its requirement for
// all textures to be arranged into a grid of 64x256 regions of VRAM known as
// "texture pages" (a texture may span up to four pages horizontally but only one
// vertically, so it can't, e.g. cross the Y=256 boundary). With those details out
// of the way, using textures boils down to simply performing a DMA transfer to the
// and then setting the appropriate fields in GP0 commands.

const gpu = @import("psx").gpu;
const gp1 = @import("psx").gp1;
const gp0 = @import("psx").gp0;
const dma = @import("psx").dma;

const graphics = @import("cornet").graphics;
const stdio = @import("cornet").stdio;

const std = @import("std");

// We're going to convert our texture into raw binary data using a Python script
// which is available to be embedded using @embedFile. See build.zig for details.
// @embedFile has 1-byte alignment, but we want the texture to be aligned to 4-byte
// boundaries for DMA. We can enforce that with an `align(4)` annotation on the deferenced data.
const image_data align(4) = @embedFile("test16bpp.dat").*;
const image: [*]const u32 = @ptrCast(&image_data);

const SCREEN_HRES: gpu.HorizontalResolution = .res_320;
const SCREEN_VRES: gpu.VerticalResolution = .res_240;
const SCREEN_WIDTH = 320;
const SCREEN_HEIGHT = 240;

const DMA_CHUNK_SIZE = 16;

fn sendVramData(
    data: [*]const u32,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) void {
    graphics.waitForGpuDmaDone();

    // Disconnect the GPU from DMA and manually send the GP0 command headers to
    // kick off the VRAM upload.
    gpu.GP1.* = gp1.dmaDirection(.off);
    graphics.waitForGp0Ready();

    gpu.GP0.* = gp0.vramWrite();
    gpu.GP0.* = gp0.xy(@bitCast(x), @bitCast(y));
    gpu.GP0.* = gp0.xy(@bitCast(width), @bitCast(height));
    // GP0 expects to receive the data next. We'll send it via DMA.

    // Calculate how many 32-bit words need to be sent based on the texture's
    // area, assuming 16bpp and rounding up.
    const length = ((width * height) + 1) / 2;

    graphics.waitForGp0Ready();

    // We'll configure DMA for "slice" mode, which sends data to the GPU
    // in 16 word chunks. Unlike the linked list mode we saw earlier, this
    // mode does not include the DMA tags (so it can only send from one contigious
    // block of memory). Slice mode can only send whole chunks, so we must
    // ensure our transfer length is a multiple of 16 words.
    if (length % DMA_CHUNK_SIZE != 0) {
        @panic("transfer length not 16");
    }

    gpu.GP1.* = gp1.dmaDirection(.write);
    dma.BASE(.gpu).* = @intFromPtr(data);
    dma.BLOCK(.gpu).* = dma.DmaBlockControl{
        .words = DMA_CHUNK_SIZE,
        .blocks = @truncate(length / DMA_CHUNK_SIZE),
    };
    dma.CHAN(.gpu).* = dma.DmaChannelControl{
        .mode = .slice,
        .transfer_dir = .ram_to_device,
        .start = true,
    };
}

const TextureInfo = struct {
    u: u8,
    v: u8,
    width: u16,
    height: u16,
    page: gp0.Texpage,
};

fn uploadTexture(
    data: [*]const u32,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) TextureInfo {
    if (width > 256 or height > 256) {
        unreachable;
    }

    // Upload the texture to VRAM, wait for the process to complete and flush
    // any previously used texture from the GPU's internal cache.
    sendVramData(data, x, y, width, height);
    graphics.waitForGpuDmaDone();
    gpu.GP0.* = gp0.clearCache();

    return .{
        // The "texture page" attribute is a field that tells the GPU which
        // 64x256 page the texture can be found in, its color depth, and how
        // semitransparent pixels shall be blended.
        .page = .{
            .x_base = @truncate(x / 64),
            .y_base = @truncate(y / 256),
            .transparency = .avg,
            .texpage_colors = .bits_15,
        },
        // The texture's UV coordinates are its X/Y coordinates relative
        // to the top-left corner of the texture page.
        .u = @truncate(x % 64),
        .v = @truncate(y % 256),
        .width = @truncate(width),
        .height = @truncate(height),
    };
}

const GPU_CHAIN_BUFFER_SIZE = 4096;

var alloc_buffer_1: [GPU_CHAIN_BUFFER_SIZE]u8 align(4) = @splat(0);
var alloc_buffer_2: [GPU_CHAIN_BUFFER_SIZE]u8 align(4) = @splat(0);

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

    const texture = uploadTexture(
        image,
        SCREEN_WIDTH * 2,
        0,
        32,
        32,
    );

    var x: i16 = 0;
    var y: i16 = 0;
    var dx: i16 = 1;
    var dy: i16 = 1;

    var second_buffer = false;

    while (true) {
        const back_buffer: VramBufferArea = if (second_buffer) vram_buf_b else vram_buf_a;
        const mid_buffer: VramBufferArea = if (second_buffer) vram_buf_a else vram_buf_b;
        var fba: std.heap.FixedBufferAllocator = if (second_buffer) .init(&alloc_buffer_1) else .init(&alloc_buffer_2);
        var chain: graphics.DmaChain = .init(fba.allocator());

        var packet = chain.allocateGp0Packet(4);

        packet.data[0] = gp0.setPage(.{ .dither = true });
        packet.data[1] = gp0.fbOffset1(
            @abs(back_buffer.x),
            @abs(back_buffer.y),
        );
        packet.data[2] = gp0.fbOffset2(
            @abs(back_buffer.x + SCREEN_WIDTH - 1),
            @abs(back_buffer.y + SCREEN_HEIGHT - 1),
        );
        packet.data[3] = gp0.fbOrigin(
            back_buffer.x,
            back_buffer.y,
        );

        packet = chain.allocateGp0Packet(3);
        packet.data[0] = gp0.vramFill(.gray(64));
        packet.data[1] = gp0.xy(back_buffer.x, back_buffer.y);
        packet.data[2] = gp0.xy(SCREEN_WIDTH, SCREEN_HEIGHT);

        // Use the texture we uploaded to draw a sprite (textured rectangle).
        // We will send two seperate commands: a texture page command to apply
        // our page attribute and disable dithering, followed by the rectangle
        // drawing command. Any subsequent rectangle commands will reuse the last
        // page set, so it's not strictly necessary to send a page command for
        // each rectangle drawn.
        // NOTE: while not covered here, triangle and quad commands have an inline
        // page attribute and do not use a separate page setting command (except
        // to toggle dithering, which the inline page attribute does not affect.)
        packet = chain.allocateGp0Packet(5);
        packet.data[0] = gp0.setPage(.{ .texpage = texture.page });
        packet.data[1] = gp0.rectangle(.{
            .unshaded = true,
            .textured = true,
        });
        packet.data[2] = gp0.xy(x, y);
        packet.data[3] = gp0.uv(.{
            .u = texture.u,
            .v = texture.v,
        });
        packet.data[4] = gp0.xy(texture.width, texture.height);

        x += dx;
        y += dy;

        if (x <= 0 or x >= (SCREEN_WIDTH - 32)) {
            dx = -dx;
        }
        if (y <= 0 or y >= (SCREEN_HEIGHT - 32)) {
            dy = -dy;
        }

        graphics.waitForGpuDmaDone();
        graphics.waitForVsync();

        gpu.GP1.* = gp1.fbOffset(@abs(mid_buffer.x), @abs(mid_buffer.y));
        // The `DmaChain` provided by cornet also terminates on `send`.
        chain.send();

        second_buffer = !second_buffer;
    }
}
