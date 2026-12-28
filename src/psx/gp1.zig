const gpu = @import("./gpu.zig");

pub fn clockMultiplierH(horiz_res: gpu.HorizontalResolution) u32 {
    return switch (horiz_res) {
        .res_256 => 10,
        .res_320 => 8,
        .res_368 => 7,
        .res_512 => 5,
        .res_640 => 4,
    };
}

pub fn clockDividerV(vert_res: gpu.VerticalResolution) u32 {
    return switch (vert_res) {
        .res_240 => 1,
        .res_480 => 2,
    };
}

const Gp1Command = packed struct(u32) {
    data: u24,
    cmd: u8,
};

pub const Reset = packed struct(u32) {
    data: u24 = 0,
    _cmd: u8 = 0x00,
};

/// GP1(00h) - Reset GPU
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp100h-reset-gpu
pub fn reset() u32 {
    return @backingInt(Gp1Command{
        .data = 0,
        .cmd = 0x00,
    });
}

const FbRangeH = packed struct(u24) {
    ///  0-11   X1 (260h+0)       ;12bit       ;\counted in video clock units,
    x1: u12,
    ///  12-23  X2 (260h+320*8)   ;12bit       ;/relative to HSYNC
    x2: u12,
};

/// GP1(06h) - Horizontal Display range (on Screen)
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp106h-horizontal-display-range-on-screen
pub fn fbRangeH(x1: u32, x2: u32) u32 {
    return @backingInt(Gp1Command{
        .data = @backingInt(FbRangeH{
            .x1 = @truncate(x1),
            .x2 = @truncate(x2),
        }),
        .cmd = 0x06,
    });
}

const FbRangeV = packed struct(u24) {
    ///   0-9   Y1 (NTSC=88h-(240/2), (PAL=A3h-(288/2))  ;\scanline numbers on screen,
    y1: u10,
    ///  10-19 Y2 (NTSC=88h+(240/2), (PAL=A3h+(288/2))  ;/relative to VSYNC
    y2: u10,
    _: u4 = 0,
};

/// GP1(07h) - Vertical Display range (on Screen)
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp107h-vertical-display-range-on-screen
pub fn fbRangeV(y1: u32, y2: u32) u32 {
    return @backingInt(Gp1Command{
        .data = @backingInt(FbRangeV{
            .y1 = @truncate(y1),
            .y2 = @truncate(y2),
        }),
        .cmd = 0x07,
    });
}

const FbMode = packed struct(u24) {
    /// 0-1  HDS   Horizontal Resolution 1     (0=256, 1=320, 2=512, 3=640) ;GP1.R.17-18
    horiz_res1: u2,
    /// 2    VDS   Vertical Resolution         (0=240, 1=480, when Bit5=1)  ;GP1.R.19
    vert_res: gpu.VerticalResolution,
    /// 3    NPB   Video Mode                  (0=NTSC/60Hz, 1=PAL/50Hz)    ;GP1.R.20
    mode: gpu.VideoMode,
    /// 4    LBS   Display Area Color Depth    (0=15bit, 1=24bit)           ;GP1.R.21
    color_depth: gpu.ColorDepth,
    /// 5    IRS   Vertical Interlace          (0=Off, 1=On)                ;GP1.R.22
    vert_interlace: bool,
    /// 6    HDS2  Horizontal Resolution 2     (0=256/320/512/640, 1=368)   ;GP1.R.16
    horiz_res2: u1,
    /// 7    REV?  Flip screen horizontally    (0=Off, 1=On, v1 only)       ;GP1.R.14
    flip_horiz: bool,
    _: u16 = 0,
};

/// GP1(08h) - Display mode
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp108h-display-mode
pub fn fbMode(args: FbMode) u32 {
    return @backingInt(Gp1Command{
        .data = @backingInt(args),
        .cmd = 0x08,
    });
}

/// GP1(03h) - Display Enable
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp103h-display-enable
pub fn displayBlank(blank: bool) u32 {
    const Layout = packed struct(u24) {
        blank: bool,
        _: u23 = 0,
    };
    return @backingInt(Gp1Command{
        .data = @backingInt(Layout{ .blank = blank }),
        .cmd = 0x03,
    });
}

const FbOffset = packed struct(u24) {
    /// 0-9   X (0-1023)    (halfword address in VRAM)  (relative to begin of VRAM)
    x: u10,
    y: u9,
    _: u5 = 0,
};

/// GP1(05h) - Start of Display area (in VRAM)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp105h-start-of-display-area-in-vram
pub fn fbOffset(x: u32, y: u32) u32 {
    return @backingInt(Gp1Command{
        .data = @backingInt(FbOffset{
            .x = @truncate(x),
            .y = @truncate(y),
        }),
        .cmd = 0x05,
    });
}

pub const DataDirection = enum(u2) {
    /// 0 ---> DMA requests off
    off,
    ///     1 ---> DMA request on GP0 write FIFO not full? don't understand what that means
    fifo,
    ///     2 ---> DMA request on GP0 write FIFO empty
    write,
    ///     3 ---> DMA request on GP0 read FIFO full
    read,
};

/// GP1(04h) - GP1(04h) - DMA Direction / Data Request
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp104h-dma-direction-data-request
pub fn dmaDirection(dir: DataDirection) u32 {
    const Layout = packed struct(u24) {
        dir: DataDirection,
        _: u22 = 0,
    };
    return @backingInt(Gp1Command{
        .data = @backingInt(Layout{ .dir = dir }),
        .cmd = 0x04,
    });
}
