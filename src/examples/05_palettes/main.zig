// ps1-bare-metal - Copyright (C) 2023-2026 spicyjpeg
// ps1-bare-metal-zig - Copyright (c) 2026 auburnsummer
// SPDX-License-Identifier: MIT

const gpu = @import("psx").gpu;
const gp1 = @import("psx").gp1;
const gp0 = @import("psx").gp0;
const dma = @import("psx").dma;

const graphics = @import("cornet").graphics;
const stdio = @import("cornet").stdio;

const std = @import("std");

// We add a new field to this struct to store the "Color
// Lookup Table" attribute, which will hold the coordinates of our
// texture's palette within VRAM.
const TextureInfo = struct {
    u: u8,
    v: u8,
    width: u16,
    height: u16,
    page: gp0.Texpage,
    clut: gp0.Clut,
};

fn uploadIndexedTexture(
    image: *const anyopaque,
    palette: *const anyopaque,
    image_x: u32,
    image_y: u32,
    palette_x: u32,
    palette_y: u32,
    width: u32,
    height: u32,
    color_depth: gpu.TexpageColors,
) TextureInfo {
    std.log.info("1", .{});
    if (width > 256 or height > 256) {
        @panic("width or height");
    }

    // how large the palette is
    const num_colors: u32 = if (color_depth == .bits_8) 256 else 16;
    // by what factor the image is squished horizontally in VRAM
    const width_divisor: u32 = if (color_depth == .bits_8) 2 else 4;

    // make sure the palette is aligned correctly within VRAM
    if (palette_x % 16 != 0) {
        @panic("palette not mod 16");
    }

    // Upload the image and palette data, then flush any previously used
    // texture from the GPU's internal cache.
    graphics.sendVramData(
        image,
        image_x,
        image_y,
        width / width_divisor,
        height,
    );
    std.log.info("2", .{});
    graphics.waitForGpuDmaDone();
    std.log.info("3", .{});
    graphics.sendVramData(
        palette,
        palette_x,
        palette_y,
        num_colors,
        1,
    );
    std.log.info("4", .{});
    graphics.waitForGpuDmaDone();
    std.log.info("5", .{});
    gpu.GP0.* = gp0.clearCache();

    return .{
        .clut = .{
            .x = @truncate(palette_x / 16),
            .y = @truncate(palette_y),
        },
        .page = .{
            .x_base = @truncate(image_x / 64),
            .y_base = @truncate(image_y / 256),
            .transparency = .avg,
            .texpage_colors = color_depth,
        },
        .u = @truncate((image_x % 64) * width_divisor),
        .v = @truncate(image_y % 256),
        .width = @truncate(width),
        .height = @truncate(height),
    };
}

const texture_data align(4) = @embedFile("test4bpp.texture.dat").*;
const palette_data align(4) = @embedFile("test4bpp.palette.dat").*;

const SCREEN_HRES: gpu.HorizontalResolution = .res_320;
const SCREEN_VRES: gpu.VerticalResolution = .res_240;
const SCREEN_WIDTH = 320;
const SCREEN_HEIGHT = 240;

const DMA_CHUNK_SIZE = 16;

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

    const texture = uploadIndexedTexture(
        &texture_data,
        &palette_data,
        SCREEN_WIDTH * 2,
        0,
        0,
        SCREEN_HEIGHT,
        32,
        32,
        .bits_4,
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
            .clut = texture.clut,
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
        chain.send();

        second_buffer = !second_buffer;
    }
}
