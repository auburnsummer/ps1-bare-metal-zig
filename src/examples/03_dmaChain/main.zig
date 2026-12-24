// ps1-bare-metal - Copyright (C) 2023-2026 spicyjpeg
// ps1-bare-metal-zig - Copyright (c) 2026 auburnsummer
// SPDX-License-Identifier: MIT

// In the previous examples, we saw how to control the GPU and draw graphics by
// writing commands directly to the GP1 and GP0 registers. While this approach is
// simple and easy to understand, it also limits performance: the CPU must wait
// for the GPU to drain the GP0 queue before writing a command (otherwise
// the GPU may miss it) and the GPU can only process commands while the CPU is
// actively feeding it, remaining idle otherwise.
//
// To get around this restriction, the PS1 includes a peripheral known as the
// direct memory access (DMA) controller, which resides alongside the CPU and can
// temporarily "borrow" RAM access from it. The DMA controller will then handle
// feeding the GPU commands from the area of main RAM assigned to it, while the CPU
// does other tasks. We're going to see how to allocate a double-buffered command area,
// populate it with GP0 commands, and then use DMA to feed it to the GPU
// asynchronously without ever stalling on for a command.

const std = @import("std");

const gpu = @import("psx").gpu;
const gp0 = @import("psx").gp0;
const gp1 = @import("psx").gp1;
const dma = @import("psx").dma;

const stdio = @import("cornet").stdio;
const graphics = @import("cornet").graphics;

const SCREEN_HRES: gpu.HorizontalResolution = .res_320;
const SCREEN_VRES: gpu.VerticalResolution = .res_240;
const SCREEN_WIDTH = 320;
const SCREEN_HEIGHT = 240;

pub fn setupGpu(
    mode: gpu.VideoMode,
    horiz_res: gpu.HorizontalResolution,
    vert_res: gpu.VerticalResolution,
    width: u32,
    height: u32,
) void {
    const x = 0x760;
    const y: u32 = if (mode == .pal) 0xa3 else 0x88;

    const offset_x = (width * gp1.clockMultiplierH(horiz_res)) / 2;
    const offset_y = (height / gp1.clockDividerV(vert_res)) / 2;

    gpu.GP1.* = gp1.reset();
    gpu.GP1.* = gp1.fbRangeH(.{
        .x1 = @truncate(x - offset_x),
        .x2 = @truncate(x + offset_x),
    });
    gpu.GP1.* = gp1.fbRangeV(.{
        .y1 = @truncate(y - offset_y),
        .y2 = @truncate(y + offset_y),
    });
    gpu.GP1.* = gp1.fbMode(.{
        .horiz_res1 = @truncate(@backingInt(horiz_res) >> 1),
        .horiz_res2 = @truncate(@backingInt(horiz_res) & 1),
        .vert_res = vert_res,
        .color_depth = .bits_15,
        .mode = mode,
        .vert_interlace = vert_res == .res_480,
        .flip_horiz = false,
    });

    gpu.GP1.* = gp1.displayBlank(false);

    // Make sure GPU-related DMA channels are enabled and reset them. The OTC
    // channel is not used here, but will be introduced in later examples
    // showing how to use ordering tables.
    dma.CTRL.* = dma.DmaControl{
        .gpu = .{ .enabled = true },
        .otc = .{ .enabled = true },
    };
    dma.CHAN(.gpu).* = @fromBackingInt(0);
    dma.CHAN(.otc).* = @fromBackingInt(0);
}

fn waitForGpuDmaDone() void {
    // Wait for the GPU's DMA channel to finish any pending transfers
    while (dma.CHAN(.gpu).start) {}
    // Wait for the GPU itself to flush the last chunk
    while (!gpu.STAT.idle) {}
}

// Set up some buffers to write packets into.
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

/// A helper class for managing a chain of DMA packets.
const DmaChain = struct {
    arena: std.mem.Allocator,
    // The first DMA tag. We need to keep a pointer to this so DMA knows where to start sending from.
    start: *dma.DmaTag,
    // The last DMA tag we allocated. When we make a new one, we point to this one to the newly created one.
    curr: *dma.DmaTag,

    const DmaPacket = struct {
        tag: *dma.DmaTag,
        data: [*]u32,
    };

    pub fn init(arena: std.mem.Allocator) DmaChain {
        // Create an empty tag with 0 length to start us off.
        const tag = arena.alignedCreate(dma.DmaTag, .@"4") catch unreachable;
        tag.len = 0;
        return .{
            .arena = arena,
            .start = tag,
            .curr = tag,
        };
    }

    fn setNext(self: *DmaChain, next: *dma.DmaTag) void {
        // The current tag we're tracking points to the new tag, then we track the new tag.
        self.curr.setNext(next);
        self.curr = next;
    }

    pub fn allocateGp0Packet(self: *DmaChain, length: u8) DmaPacket {
        // We need to allocate one more word to store the tag as well.
        const buf = self.arena.alignedAlloc(u32, .@"4", length + 1) catch unreachable;
        // The first word in the allocated slice is the DMA tag.
        const tag: *dma.DmaTag = @ptrCast(&buf[0]);
        tag.len = length;
        self.setNext(tag);
        return .{
            .tag = tag,
            // The remainder of the allocated slice is data to put GP0 commands in.
            .data = buf[1..].ptr,
        };
    }

    pub fn terminate(self: *DmaChain) void {
        // The end marker is when all bits of the address are set (i.e. 0xFFFFFF)
        self.curr.addr = 0xffffff;
    }

    pub fn send(self: *DmaChain) void {
        waitForGpuDmaDone();

        // Tell the GPU to fetch GP0 commands from DMA whenever available.
        gpu.GP1.* = gp1.dmaDirection(.write);

        // Give DMA a pointer to the beginning of the data and tell it to send it in
        // "linked list" mode. The DMA unit will start running in the background and
        // parsing a chain of "packets", each consisting of a 32-bit header followed
        // by zero or more 32-bit GP0 command words.
        dma.BASE(.gpu).* = @intFromPtr(self.start);
        dma.CHAN(.gpu).* = dma.DmaChannelControl{
            .transfer_dir = .ram_to_device,
            .mode = .linked_list,
            .start = true,
        };
    }
};

pub fn main() noreturn {
    stdio.enableSio1Logging();

    setupGpu(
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
        // To display a frame on the screen, there are now three stages:
        //  1. The CPU preparing the command list and triggering a DMA transfer
        //  2. DMA transfers the command list to the GPU
        //  3. The GPU executes the command list

        // Where the command list we're writing this turn will write to. This is also
        // what's currently on display.
        const back_buffer: VramBufferArea = if (second_buffer) vram_buf_b else vram_buf_a;
        // The buffer that is about to be put on display at the end of this turn.
        // While we're preparing this list, this is being drawn to by the GPU (being fed by DMA the previous frame's list)
        const mid_buffer: VramBufferArea = if (second_buffer) vram_buf_a else vram_buf_b;

        var fba: std.heap.FixedBufferAllocator = if (second_buffer) .init(&alloc_buffer_1) else .init(&alloc_buffer_2);
        var chain: DmaChain = .init(fba.allocator());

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

        packet = chain.allocateGp0Packet(3);
        packet.data[0] = gp0.rectangle(.{ .color = .yellow });
        packet.data[1] = gp0.xy(x, y);
        packet.data[2] = gp0.xy(32, 32);

        x += dx;
        y += dy;

        if (x <= 0 or x >= (SCREEN_WIDTH - 32)) {
            dx = -dx;
        }
        if (y <= 0 or y >= (SCREEN_HEIGHT - 32)) {
            dy = -dy;
        }

        waitForGpuDmaDone();
        graphics.waitForVsync();

        // The previous command list has finished rendering, so we show that one now.
        gpu.GP1.* = gp1.fbOffset(@abs(mid_buffer.x), @abs(mid_buffer.y));

        // Finish the command list with a terminator packet, that tells the DMA when to stop.
        chain.terminate();
        // Send the command list. It'll be ready by the end of next frame.
        chain.send();

        second_buffer = !second_buffer;
    }
}
