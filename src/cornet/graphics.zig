const gpu = @import("psx").gpu;
const gp0 = @import("psx").gp0;
const gp1 = @import("psx").gp1;
const irq = @import("psx").irq;
const dma = @import("psx").dma;

const std = @import("std");

pub fn waitForGp0Ready() void {
    while (!gpu.STAT.write_fifo_empty) {}
}

pub fn setupGpu(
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

    gpu.GP1.* = gp1.reset();
    gpu.GP1.* = gp1.fbRangeH(x - offset_x, x + offset_x);
    gpu.GP1.* = gp1.fbRangeV(y - offset_y, y + offset_y);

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

    gpu.GP1.* = gp1.displayBlank(false);

    irq.MASK.vblank = false;

    dma.CTRL.* = dma.DmaControl{
        .gpu = .{ .enabled = true },
        .otc = .{ .enabled = true },
    };
    dma.CHAN(.gpu).* = @fromBackingInt(0);
    dma.CHAN(.otc).* = @fromBackingInt(0);
}

pub fn waitForVsync() void {
    // Acknowledge the vertical blanking signal...
    irq.STAT.vblank = false;
    // ...then wait for the GPU to set it again.
    while (!irq.STAT.vblank) {}
}

pub fn waitForGpuDmaDone() void {
    // Wait for the GPU's DMA channel to finish any pending transfers
    while (dma.CHAN(.gpu).start) {}
    // Wait for the GPU itself to flush the last chunk
    while (!gpu.STAT.idle) {}
}

/// A helper class for managing a chain of DMA packets.
pub const DmaChain = struct {
    arena: std.mem.Allocator,
    start: *dma.DmaTag,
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
        self.curr.setNext(next);
        self.curr = next;
    }

    pub fn allocateGp0Packet(self: *DmaChain, length: u8) DmaPacket {
        // We need to allocate one more word to store the tag as well.
        const buf = self.arena.alignedAlloc(u32, .@"4", length + 1) catch unreachable;
        const tag: *dma.DmaTag = @ptrCast(&buf[0]);
        tag.len = length;
        self.setNext(tag);
        return .{
            .tag = tag,
            .data = buf[1..].ptr,
        };
    }

    pub fn terminate(self: *DmaChain) void {
        self.curr.addr = 0xffffff;
    }

    pub fn send(self: *DmaChain) void {
        self.terminate();
        waitForGpuDmaDone();
        gpu.GP1.* = gp1.dmaDirection(.write);

        dma.BASE(.gpu).* = @intFromPtr(self.start);
        dma.CHAN(.gpu).* = dma.DmaChannelControl{
            .transfer_dir = .ram_to_device,
            .mode = .linked_list,
            .start = true,
        };
    }
};

const DMA_CHUNK_SIZE = 16;

pub fn sendVramData(
    data: [*]const u32,
    x: u32,
    y: u32,
    width: u32,
    height: u32,
) void {
    waitForGpuDmaDone();

    // Disconnect the GPU from DMA and manually send the GP0 command headers to
    // kick off the VRAM upload.
    gpu.GP1.* = gp1.dmaDirection(.off);
    waitForGp0Ready();

    gpu.GP0.* = gp0.vramWrite();
    gpu.GP0.* = gp0.xy(@bitCast(x), @bitCast(y));
    gpu.GP0.* = gp0.xy(@bitCast(width), @bitCast(height));
    // GP0 expects to receive the data next.

    // Calculate how many 32-bit words need to be sent based on the texture's
    // area, assuming 16bpp and rounding up.
    const length = ((width * height) + 1) / 2;

    waitForGp0Ready();

    // If the transfer length is not a multiple of the chunk size, manually
    // add the first few words into GP0 until it is a multiple, then send the
    // rest via DMA.
    const breakaways = length % DMA_CHUNK_SIZE;

    for (0..breakaways) |i| {
        gpu.GP0.* = data[i];
    }

    waitForGp0Ready();

    const remaining = length - breakaways;

    if (remaining > 0) {
        gpu.GP1.* = gp1.dmaDirection(.write);
        dma.BASE(.gpu).* = @intFromPtr(&data[breakaways]);
        dma.BLOCK(.gpu).* = dma.DmaBlockControl{
            .words = DMA_CHUNK_SIZE,
            .blocks = @truncate(remaining / DMA_CHUNK_SIZE),
        };
        dma.CHAN(.gpu).* = dma.DmaChannelControl{
            .mode = .slice,
            .transfer_dir = .ram_to_device,
            .start = true,
        };
    }
}
