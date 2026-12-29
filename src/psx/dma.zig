const common = @import("./common.zig");
const KSEG1 = common.KSEG1;

///   1F80108xh DMA0 channel 0  MDECin  (RAM to MDEC)
///   1F80109xh DMA1 channel 1  MDECout (MDEC to RAM)
///   1F8010Axh DMA2 channel 2  GPU (lists + image data)
///   1F8010Bxh DMA3 channel 3  CDROM   (CDROM to RAM)
///   1F8010Cxh DMA4 channel 4  SPU
///   1F8010Dxh DMA5 channel 5  PIO (Expansion Port)
///   1F8010Exh DMA6 channel 6  OTC (reverse clear OT) (GPU related)
pub const DmaChannel = enum(u32) {
    mdec_in = 0,
    mdec_out = 1,
    gpu = 2,
    cdrom = 3,
    spu = 4,
    pio = 5,
    otc = 6,
};

/// 1F801080h+N*10h - D#_MADR - DMA base address (Channel 0..6) (R/W)
/// REF: https://psx-spx.consoledev.net/dmachannels/#1f801080hn10h-d_madr-dma-base-address-channel-06-rw
pub fn BASE(comptime n: DmaChannel) *volatile u32 {
    return @ptrFromInt((KSEG1 + 0x1f80_1080) + (0x10 * @backingInt(n)));
}

pub const DmaBlockControl = packed struct(u32) {
    /// For SyncMode=0 (ie. for OTC and CDROM):
    ///  0-15  BC    Number of words (0001h..FFFFh) (or 0=10000h words)
    /// For SyncMode=1 (ie. for MDEC, SPU, and GPU-vram-data):
    ///  0-15  BS    Blocksize (words) ;for GPU/SPU max 10h, for MDEC max 20h
    words: u16,
    ///  16-31 BA    Amount of blocks  ;ie. total length = BS*BA words (for SyncMode=1, unused in SyncMode=0)
    blocks: u16,
};

/// 1F801084h+N*10h - D#_BCR - DMA Block Control (Channel 0..6) (R/W)
/// https://psx-spx.consoledev.net/dmachannels/#1f801084hn10h-d_bcr-dma-block-control-channel-06-rw
pub fn BLOCK(comptime n: DmaChannel) *volatile DmaBlockControl {
    return @ptrFromInt((KSEG1 + 0x1f80_1084) + (0x10 * @backingInt(n)));
}

const TransferDirection = enum(u1) {
    device_to_ram,
    ram_to_device,
};

const SyncMode = enum(u2) {
    burst,
    slice,
    linked_list,
    _,
};

pub const DmaChannelControl = packed struct(u32) {
    ///       0     Transfer direction (0=device to RAM, 1=RAM to device)
    transfer_dir: TransferDirection = .device_to_ram,
    ///   1     MADR increment per step (0=+4, 1=-4)
    backwards: bool = false,
    _: u6 = 0,
    ///   8     When 1:
    ///         -Burst mode: enable "chopping" (cycle stealing by CPU)
    ///         -Slice mode: Causes DMA to hang
    ///         -Linked-list mode: Transfer header before data?
    chopping: bool = false,
    ///   9-10  Transfer mode (SyncMode)
    ///         0=Burst (transfer data all at once after DREQ is first asserted)
    ///         1=Slice (split data into blocks, transfer next block whenever DREQ is asserted)
    ///         2=Linked-list mode
    ///         3=Reserved
    mode: SyncMode = .burst,
    _2: u5 = 0,
    ///   16-18 Chopping DMA window size (1 << N words)
    dma_window_size: u3 = 0,
    _3: u1 = 0,
    ///   20-22 Chopping CPU window size (1 << N cycles)
    cpu_window_size: u3 = 0,
    ///   23    Unused
    _4: u1 = 0,
    ///   24    Start transfer (0=stopped/completed, 1=start/busy)
    start: bool = false,
    ///   25-27 Unused
    _5: u3 = 0,
    ///   28    Force transfer start without waiting for DREQ
    force: bool = false,
    ///   29    In forced-burst mode, pauses transfer while set.
    ///         In other modes, stops bit 28 from being cleared after a slice is transferred.
    ///         No effect when transfer was caused by a DREQ.
    pause: bool = false,
    ///   30    Perform bus snooping (allows DMA to read from -nonexistent- cache?)
    snoop: bool = false,
    _6: u1 = 0,
};

/// 1F801088h+N*10h - D#_CHCR - DMA Channel Control (Channel 0..6) (R/W)
/// REF: https://psx-spx.consoledev.net/dmachannels/#1f801088hn10h-d_chcr-dma-channel-control-channel-06-rw
pub fn CHAN(comptime n: DmaChannel) *volatile DmaChannelControl {
    return @ptrFromInt((KSEG1 + 0x1f80_1088) + (0x10 * @backingInt(n)));
}

const DmaControlSegment = packed struct(u4) {
    /// 0 = highest, 7 = lowest
    priority: u3 = 0,
    enabled: bool = false,
};

pub const DmaControl = packed struct(u32) {
    mdec_in: DmaControlSegment = .{},
    mdec_out: DmaControlSegment = .{},
    gpu: DmaControlSegment = .{},
    cdrom: DmaControlSegment = .{},
    spu: DmaControlSegment = .{},
    pio: DmaControlSegment = .{},
    otc: DmaControlSegment = .{},
    cpu: DmaControlSegment = .{},
};

/// 1F8010F0h - DPCR - DMA Control Register (R/W)
/// REF: https://psx-spx.consoledev.net/dmachannels/#1f8010f0h-dpcr-dma-control-register-rw
pub const CTRL: *volatile DmaControl = @ptrFromInt(KSEG1 + 0x1f80_10f0);

pub const DmaTag = packed struct(u32) {
    ///   0-23  NPTR  Address of the next node (or end marker)
    addr: u24,
    ///   24-31 DC    Number of extra words to transfer for this node
    len: u8,

    pub fn setNext(self: *DmaTag, ptr: *DmaTag) void {
        self.addr = @truncate(@intFromPtr(ptr));
    }
};
