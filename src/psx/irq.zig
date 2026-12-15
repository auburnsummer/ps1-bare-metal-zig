//! The interrupt request bits in STAT are edge-triggered, ie. they are set ONLY if the corresponding interrupt source changes from "false to true".
//! To acknowledge an interrupt, write a "0" to the corresponding bit in STAT. Most interrupts (except IRQ0,4,5,6) must be additionally acknowledged at the I/O port that has caused them (eg. SIO0_CR.bit4).
//! "Proper" interrupts (that jump to a handler) are supported, but not recommended for use; it seemed
//! Sony tended to just disable them.

const common = @import("./common.zig");
const KSEG1 = common.KSEG1;

pub const Interrupts = packed struct(u32) {
    vblank: bool = false,
    gpu: bool = false,
    cdrom: bool = false,
    dma: bool = false,
    tmr0: bool = false,
    tmr1: bool = false,
    tmr2: bool = false,
    sio0: bool = false,
    sio1: bool = false,
    spu: bool = false,
    gun: bool = false,
    _padding: u21 = 0,
};

/// 1F801070h I_STAT - Interrupt status register (R=Status, W=Acknowledge)
/// REF: https://psx-spx.consoledev.net/interrupts/#1f801070h-i_stat-interrupt-status-register-rstatus-wacknowledge
pub const STAT: *volatile Interrupts = @ptrFromInt(KSEG1 + 0x1f80_1070);

/// 1F801074h I_MASK - Interrupt mask register (R/W)
/// REF: https://psx-spx.consoledev.net/interrupts/#1f801074h-i_mask-interrupt-mask-register-rw
pub const MASK: *volatile Interrupts = @ptrFromInt(KSEG1 + 0x1f80_1074);
