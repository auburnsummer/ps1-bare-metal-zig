const gpu = @import("psx").gpu;
const gp1 = @import("psx").gp1;
const irq = @import("psx").irq;
const dma = @import("psx").dma;

pub fn waitForGp0Ready() void {
    while (!gpu.STAT.idle) {}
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

    // Reset the GPU and apply the calculated display range using GP1 commands.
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

    // Turn on the video output
    gpu.GP1.* = gp1.displayBlank(false);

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
