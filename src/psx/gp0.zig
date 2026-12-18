const gpu = @import("./gpu.zig");

const Gp0Command = packed struct(u32) {
    data: u24,
    cmd: u8,
};

/// A texpage refers to a region of VRAM that will be used
/// for drawing operations with textured polygons (and SetPage E1h)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#tpage-attribute-parameter-for-textured-polygon-commands
pub const Texpage = packed struct(u12) {
    /// 0-3   TBX   Texture page X Base   (N*64) (ie. in 64-halfword steps)    ;GP1.R.0-3
    x_base: u4 = 0,
    /// 4     TBY   Texture page Y Base 1 (N*256) (ie. 0, 256, 512 or 768)     ;GP1.R.4
    y_base_1: u1 = 0,
    /// 5-6   ABR   Semi-transparency     (0=B/2+F/2, 1=B+F, 2=B-F, 3=B+F/4)   ;GP1.R.5-6
    transparency: gpu.BlendMode = .avg,
    /// 7-8   TPF   Texture page colors   (0=4bit, 1=8bit, 2=15bit, 3=Reserved);GP1.R.7-8
    texpage_colors: gpu.TexpageColors = .bits_4,
    _: u2 = 0,
    /// 11    TBY2  Texture page Y Base 2 (N*512) (v1/v2 GPU only, w/ 2MB VRAM);GP1.R.15
    y_base_2: u1 = 0,
};

pub const Rgb = packed struct(u24) {
    r: u8,
    g: u8,
    b: u8,
};

const SetPage = packed struct(u24) {
    _: u9 = 0,
    /// 9     DTD   Dither 24bit to 15bit (0=Off/strip LSBs, 1=Dither Enabled) ;GP1.R.9
    dither: bool = false,
    /// 10    DFE   Drawing to display area (0=Prohibited, 1=Allowed)          ;GP1.R.10
    unlock_fb: bool = false,
    _2: u1 = 0,
    /// 12    IX?   Textured Rectangle X-Flip     (v2 GPU only)
    x_flip: bool = false,
    /// 13    IY?   Textured Rectangle Y-Flip     (v2 GPU only)
    y_flip: bool = false,
    _3: u10 = 0,
};

/// GP0(E1h) - Draw Mode setting (aka "TPage")
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e1h-draw-mode-setting-aka-tpage
pub fn setPage(texpage: Texpage, setpage: SetPage) u32 {
    // the idea here is we bitwise OR the two together to form the GP0(E1h).
    const data: u24 = @backingInt(texpage) | @backingInt(setpage);
    return @backingInt(Gp0Command{
        .data = data,
        .cmd = 0xe1,
    });
}

const SetDrawingArea = packed struct(u24) {
    /// 0-9    X-coordinate (0..1023)
    x: u10 = 0,
    /// 10-18  Y-coordinate (0..511)   ;\on v0 GPU (max 1 MB VRAM)
    /// 10-19  Y-coordinate (0..1023)  ;\on v2 GPU (max 2 MB VRAM)
    y: u10 = 0,
    _: u4 = 0,
};

/// GP0(E3h) - Set Drawing Area top left (X1,Y1)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e3h-set-drawing-area-top-left-x1y1
pub fn fbOffset1(args: SetDrawingArea) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(args),
        .cmd = 0xe3,
    });
}

/// GP0(E4h) - Set Drawing Area bottom right (X2,Y2)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e4h-set-drawing-area-bottom-right-x2y2
pub fn fbOffset2(args: SetDrawingArea) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(args),
        .cmd = 0xe4,
    });
}

const SetOrigin = packed struct(u24) {
    /// 0-10   X-offset (-1024..+1023) (usually within X1,X2 of Drawing Area)
    x: u11 = 0,
    /// 11-21  Y-offset (-1024..+1023) (usually within Y1,Y2 of Drawing Area)
    y: u11 = 0,
    _: u2 = 0,
};

/// GP0(E5h) - Set Drawing Offset (X,Y)
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e5h-set-drawing-offset-xy
pub fn fbOrigin(args: SetOrigin) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(args),
        .cmd = 0xe5,
    });
}

/// GP0(02h) - Quick Rectangle Fill
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#quick-rectangle-fill
pub fn vramFill(color: Rgb) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(color),
        .cmd = 0x02,
    });
}
