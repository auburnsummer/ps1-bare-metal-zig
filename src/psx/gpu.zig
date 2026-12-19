const common = @import("./common.zig");
const KSEG1 = common.KSEG1;

const gp0 = @import("./gp0.zig");

pub const DmaDirection = enum(u2) {
    /// DMA is off.
    off,
    /// not sure what these mean yet.
    wfnf,
    wfep,
    rffl,
};

pub const ColorDepth = enum(u1) {
    bits_15,
    bits_24,
};

pub const VideoMode = enum(u1) {
    ntsc,
    pal,
};

pub const HorizontalResolution = enum(u3) {
    res_256 = 0b000,
    res_368 = 0b001,
    res_320 = 0b010,
    res_512 = 0b100,
    res_640 = 0b110,
};

pub const VerticalResolution = enum(u1) {
    /// 256 on PAL
    res_240,
    /// 512 on PAL
    res_480,
};

pub const BlendMode = enum(u2) {
    /// B/2 + F/2
    avg,
    /// B+F
    add,
    /// B-F
    subtract,
    /// B+(F/4)
    add_quarter,
};

pub const TexpageColors = enum(u2) {
    bits_4,
    bits_8,
    bits_15,
    _,
};

pub const GpuStat = packed struct(u32) {
    ///   0-3   TBX   Texture page X Base   (N*64)                              ;GP0(E1h).0-3
    texpage_x: u4 = 0,
    ///   4     TBY   Texture page Y Base 1 (N*256) (ie. 0, 256, 512 or 768)    ;GP0(E1h).4
    texpage_y: u1 = 0,
    ///   5-6   ABR   Semi-transparency     (0=B/2+F/2, 1=B+F, 2=B-F, 3=B+F/4)  ;GP0(E1h).5-6
    transparency: BlendMode = .avg,
    ///   7-8   TPF   Texture page colors   (0=4bit, 1=8bit, 2=15bit, 3=Reserved)GP0(E1h).7-8
    texpage_colors: TexpageColors = .bits_4,
    ///   9     DTD   Dither 24bit to 15bit (0=Off/strip LSBs, 1=Dither Enabled);GP0(E1h).9
    dither: bool = false,
    ///   10    DFE   Drawing to display area (0=Prohibited, 1=Allowed)         ;GP0(E1h).10
    unlock_fb: bool = false,
    ///   11    PBW   Set Mask-bit when drawing pixels (0=No, 1=Yes/Mask)       ;GP0(E6h).0
    set_mask: bool = false,
    ///   12    PBC   Draw Pixels           (0=Always, 1=Not to Masked areas)   ;GP0(E6h).1
    use_mask: bool = false,
    ///   13    ODE2  Interlace Field       (or, always 1 when GP1(08h).5=0)
    interlace_field: u1 = 0,
    ///   14    REV?  Flip screen horizontally (0=Off, 1=On, v1 only)           ;GP1(08h).7
    flip_horiz: bool = false,
    ///   15    TBY2  Texture page Y Base 2 (N*512) (only for 2 MB VRAM)        ;GP0(E1h).11
    texpage_y2: u1 = 0,
    ///   16    HDS2  Horizontal Resolution 2     (0=256/320/512/640, 1=368)    ;GP1(08h).6
    ///   17-18 HDS   Horizontal Resolution 1     (0=256, 1=320, 2=512, 3=640)  ;GP1(08h).0-1
    horiz_res: HorizontalResolution = .res_256,
    ///   19    VDS   Vertical Resolution         (0=240, 1=480, when Bit22=1)  ;GP1(08h).2
    vert_res: VerticalResolution = .res_240,
    ///   20    NPB   Video Mode                  (0=NTSC/60Hz, 1=PAL/50Hz)     ;GP1(08h).3
    mode: VideoMode = .ntsc,
    ///   21    LBS   Display Area Color Depth    (0=15bit, 1=24bit)            ;GP1(08h).4
    color_depth: ColorDepth = .bits_15,
    ///   22    IRS   Vertical Interlace          (0=Off, 1=On)                 ;GP1(08h).5
    vert_interlace: bool = false,
    ///   23    DMSK  Display Enable              (0=Enabled, 1=Disabled)       ;GP1(03h).0
    display_mask: bool = false,
    ///   24    IRQ   Interrupt Request (IRQ1)    (0=Off, 1=IRQ)       ;GP0(1Fh)/GP1(02h)
    irq: bool = false,
    ///   25    DREQ  DMA / Data Request, meaning depends on GP1(04h) DMA Direction:
    ///             When GP1(04h)=0 ---> Always zero (0)
    ///             When GP1(04h)=1 ---> GP0 write FIFO not full (0=Full, 1=Not Full)
    ///             When GP1(04h)=2 ---> Same as WFEP
    ///             When GP1(04h)=3 ---> Same as RFFL
    dreq: u1 = 0,
    ///   26    IDLE  Ready to receive Cmd Word   (0=No, 1=Ready)  ;GP0(...) ;via GP0 write
    idle: bool = false,
    ///   27    RFFL  GP0 read FIFO full          (0=No, 1=Full)   ;GP0(C0h) ;via GP0 read
    read_fifo_full: bool = false,
    ///   28    WFEP  GP0 write FIFO empty        (0=No, 1=Empty)  ;GP0(...) ;via GP0 write
    write_fifo_empty: bool = false,
    ///   29-30 DMD   DMA Direction               (0=Off, 1=WFNF, 2=WFEP, 3=RFFL)    ;GP1(04h).0-1
    dma_direction: DmaDirection = .off,
    ///   31    ODE   Drawing even/odd lines in interlace mode (0=Even or Vblank, 1=Odd)
    interlace_odd: bool = false,
};

/// 0x1f801814: GP1 (GPU status register, when read)
/// REF: https://psx-spx.consoledev.net/graphicsprocessingunitgpu/#gpu-status-register
pub const STAT: *volatile GpuStat = @ptrFromInt(KSEG1 + 0x1f80_1814);

///   0x1f801814  GP1   Write  Send GP1 Commands (Display Control) (and DMA Control)
pub const GP1: *volatile u32 = @ptrFromInt(KSEG1 + 0x1f80_1814);

pub const GP0: *volatile u32 = @ptrFromInt(KSEG1 + 0x1f80_1810);
