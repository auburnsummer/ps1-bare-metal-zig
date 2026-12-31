const gpu = @import("./gpu.zig");

const Gp0Command = packed struct(u32) {
    data: u24,
    cmd: u8,
};

/// A texpage refers to a region of VRAM that will be used
/// for drawing operations with textured polygons (and SetPage E1h)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#tpage-attribute-parameter-for-textured-polygon-commands
pub const Texpage = packed struct(u9) {
    /// 0-3   TBX   Texture page X Base   (N*64) (ie. in 64-halfword steps)    ;GP1.R.0-3
    x_base: u4 = 0,
    /// 4     TBY   Texture page Y Base 1 (N*256) (ie. 0, 256, 512 or 768)     ;GP1.R.4
    y_base: u1 = 0,
    /// 5-6   ABR   Semi-transparency     (0=B/2+F/2, 1=B+F, 2=B-F, 3=B+F/4)   ;GP1.R.5-6
    transparency: gpu.BlendMode = .avg,
    /// 7-8   TPF   Texture page colors   (0=4bit, 1=8bit, 2=15bit, 3=Reserved);GP1.R.7-8
    texpage_colors: gpu.TexpageColors = .bits_4,
};

/// A Color Lookup Table (CLUT) refers to a 16x1 or 256x1 (depending on
/// how many colors the palette has) which can be used for indexed textures.
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#clut-attribute-color-lookup-table-aka-palette
pub const Clut = packed struct(u16) {
    /// 0-5  CLX  X coordinate X/16  (ie. in 16-halfword steps)
    x: u6 = 0,
    /// 6-14 CLY  Y coordinate 0-511 (ie. in 1-line steps)  ;\on v0 GPU (max 1 MB VRAM)
    y: u9 = 0,
    _: u1 = 0,
};

pub const Rgb = packed struct(u24) {
    r: u8 = 0,
    g: u8 = 0,
    b: u8 = 0,

    pub const yellow: Rgb = .{ .r = 255, .g = 255 };

    pub fn gray(lightness: u8) Rgb {
        return .{
            .r = lightness,
            .g = lightness,
            .b = lightness,
        };
    }
};

const SetPage = packed struct(u24) {
    texpage: Texpage = .{},
    /// 9     DTD   Dither 24bit to 15bit (0=Off/strip LSBs, 1=Dither Enabled) ;GP1.R.9
    dither: bool = false,
    /// 10    DFE   Drawing to display area (0=Prohibited, 1=Allowed)          ;GP1.R.10
    unlock_fb: bool = false,
    _: u13 = 0,
};

/// GP0(E1h) - Draw Mode setting (aka "TPage")
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e1h-draw-mode-setting-aka-tpage
pub fn setPage(args: SetPage) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(args),
        .cmd = 0xe1,
    });
}

const SetDrawingArea = packed struct(u24) {
    /// 0-9    X-coordinate (0..1023)
    x: u10 = 0,
    /// 10-18  Y-coordinate (0..511)   ;\on v0 GPU (max 1 MB VRAM)
    /// 10-19  Y-coordinate (0..1023)  ;\on v2 GPU (max 2 MB VRAM)
    y: u9 = 0,
    _: u5 = 0,
};

/// GP0(E3h) - Set Drawing Area top left (X1,Y1)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e3h-set-drawing-area-top-left-x1y1
pub fn fbOffset1(x: u32, y: u32) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(SetDrawingArea{
            .x = @truncate(x),
            .y = @truncate(y),
        }),
        .cmd = 0xe3,
    });
}

/// GP0(E4h) - Set Drawing Area bottom right (X2,Y2)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e4h-set-drawing-area-bottom-right-x2y2
pub fn fbOffset2(x: u32, y: u32) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(SetDrawingArea{
            .x = @truncate(x),
            .y = @truncate(y),
        }),
        .cmd = 0xe4,
    });
}

const SetOrigin = packed struct(u24) {
    /// 0-10   X-offset (-1024..+1023) (usually within X1,X2 of Drawing Area)
    x: i11 = 0,
    /// 11-21  Y-offset (-1024..+1023) (usually within Y1,Y2 of Drawing Area)
    y: i11 = 0,
    _: u2 = 0,
};

/// GP0(E5h) - Set Drawing Offset (X,Y)
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gp0e5h-set-drawing-offset-xy
pub fn fbOrigin(x: i32, y: i32) u32 {
    return @backingInt(Gp0Command{
        .data = @backingInt(SetOrigin{
            .x = @truncate(x),
            .y = @truncate(y),
        }),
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

/// Common argument for things that take X/Y or width/height pairs.
pub const XY = packed struct(u32) {
    x: i16 = 0,
    y: i16 = 0,
};

pub fn xy(x: i32, y: i32) u32 {
    return @backingInt(XY{
        .x = @truncate(x),
        .y = @truncate(y),
    });
}

const VertexCount = enum(u1) { triangle, quad };

const Polygon = packed struct(u32) {
    /// 0-7   R0     Polygon color       (or first vertex color if IIP=1, ignored if TGE=1)
    /// 8-15  G0     Polygon color       (or first vertex color if IIP=1, ignored if TGE=1)
    /// 16-23 B0     Polygon color       (or first vertex color if IIP=1, ignored if TGE=1)
    color: Rgb = .{},
    // 24    TGE    Texture Color Mode  (0=Shaded/Modulated, 1=Raw)
    unshaded: bool = false,
    // 25    ABE    Semi-transparency   (0=Off, 1=On) (if textured: texture bit15 must also be set)
    transparent: bool = false,
    // 26    TME    Texture Mapping     (0=Off, 1=On)
    textured: bool = false,
    // 27    VTX    Vertex Count        (0=Triangle, 1=Quad)
    shape: VertexCount = .triangle,
    // 28    IIP    Shading             (0=Flat, 1=Gouraud)
    gourand: bool = false,
    // 29-31 CODE   Command             (always 1 for polygons)
    _cmd: u3 = 1,
};

pub fn polygon(args: Polygon) u32 {
    return @backingInt(args);
}

pub fn rgb(args: Rgb) u32 {
    return @intCast(@backingInt(args));
}

const RectangleSize = enum(u2) {
    variable,
    px_1,
    px_8,
    px_16,
};

const Rectangle = packed struct(u32) {
    ///   0-7   R0    Rectangle color     (ignored if TGE=1)
    ///   8-15  G0    Rectangle color     (ignored if TGE=1)
    ///   16-23 B0    Rectangle color     (ignored if TGE=1)
    color: Rgb = .{},
    ///   24    TGE   Texture Color Mode  (0=Shaded/Modulated, 1=Raw)
    unshaded: bool = false,
    /// 25    ABE   Semi-transparency   (0=Off, 1=On) (if textured: texture bit15 must also be set)
    transparent: bool = false,
    /// 26    TME   Texture Mapping     (0=Off, 1=On)
    textured: bool = false,
    /// 27-28 SIZ   Rectangle Size      (0=Variable, 1=1x1, 2=8x8, 3=16x16)
    size: RectangleSize = .variable,
    /// 29-31 CODE  Command             (always 3 for rectangles)
    _cmd: u3 = 3,
};

pub fn rectangle(args: Rectangle) u32 {
    return @backingInt(args);
}

/// The next three commands being described are when the high 3 bits are set to the values 4 (100), 5 (101), and 6 (110). For them, the remaining 29 bits are ignored, and can be set to any arbitrary value.
const BlitCommand = packed struct(u32) {
    _padding: u29 = 0,
    cmd: u3,
};
/// VRAM to VRAM blitting - command 4 (100)
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#vram-to-vram-blitting-command-4-100
pub fn vramBlit() u32 {
    return @backingInt(BlitCommand{
        .cmd = 4,
    });
}

/// CPU to VRAM blitting - command 5 (101)
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#cpu-to-vram-blitting-command-5-101
pub fn vramWrite() u32 {
    return @backingInt(BlitCommand{
        .cmd = 5,
    });
}

/// VRAM to CPU blitting - command 6 (110)
/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#vram-to-cpu-blitting-command-6-110
pub fn vramRead() u32 {
    return @backingInt((BlitCommand{
        .cmd = 6,
    }));
}

/// https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#clear-cache
pub fn clearCache() u32 {
    return 0x01000000;
}

pub const UV = packed struct(u32) {
    u: u8 = 0,
    v: u8 = 0,
    clut: Clut = .{},
};

pub fn uv(args: UV) u32 {
    return @backingInt(args);
}
