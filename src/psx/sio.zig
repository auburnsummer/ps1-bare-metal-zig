//! The PS1 has two serial interfaces:
//!  - SIO0 is connected to the controller and memory card ports and is
//!    hardwired to run in synchronous master mode.
//!  - SIO1 is connected to the serial port and is hardwired to run in
//!    async mode (UART).

const common = @import("./common.zig");
const KSEG1 = common.KSEG1;

pub const SerialIoControl = packed struct(u16) {
    pub const RxInterruptMode = enum(u2) {
        bytes_1,
        bytes_2,
        bytes_4,
        bytes_8,
    };
    pub const Sio0PortSelect = enum(u1) {
        port_1,
        port_2,
    };
    tx_enable: bool = false,
    dtr: bool = false,
    rx_enable: bool = false,
    invert: bool = false,
    acknowledge: bool = false,
    rts: bool = false,
    reset: bool = false,
    _padding: u1 = 0,
    rx_irq_mode: RxInterruptMode = .bytes_1,
    tx_irq_enable: bool = false,
    rx_irq_enable: bool = false,
    dsr_irq_enable: bool = false,
    port: Sio0PortSelect = .port_1,
    _padding1: u2 = 0,
};

// Note on naming conventions: anything that is memory mapped to a hardware register is getting LOUD_YELLING_CASE.
// This is somewhat against Zig naming convention but I think it's nice to be able to tell at a glance
// when something is a peripheral.
/// 0x1f80104a + 0x10*N: CR (control register)
/// REF: https://psx-spx.consoledev.net/serialinterfacessio/#0x1f80104a-0x10n-cr-control-register
pub fn CTRL(comptime n: u1) *volatile SerialIoControl {
    return @ptrFromInt(KSEG1 + 0x1F80_104A + (0x10 * @as(u32, n)));
}

pub const SerialIoStat = packed struct(u32) {
    tx_ready: bool = false,
    rx_data: bool = false,
    tx_idle: bool = false,
    rx_parity_error: bool = false,
    rx_fifo_overrun: bool = false,
    rx_bad_stop_bit: bool = false,
    rx_inverted: bool = false,
    dsr_on: bool = false,
    cts: bool = false,
    interrupt: bool = false,
    unknown: bool = false,
    baudrate_timer: u21 = 0,
};

/// 0x1f801044 + 0x10*N: SR (status register, read-only)
/// REF: https://psx-spx.consoledev.net/serialinterfacessio/#0x1f801044-0x10n-sr-status-register-read-only
pub fn STAT(comptime n: u1) *volatile SerialIoStat {
    return @ptrFromInt((KSEG1 + 0x1F80_1044) + (0x10 * @as(u32, n)));
}

pub const SerialIoMode = packed struct(u16) {
    pub const BaudrateReloadFactor = enum(u2) {
        /// On SIO1 = STOP, on SIO0, equivalent to mul1.
        stop,
        mul1,
        mul16,
        mul64,
    };
    pub const CharacterLength = enum(u2) {
        bits_5,
        bits_6,
        bits_7,
        bits_8,
    };
    pub const StopBitLength = enum(u2) {
        reserved,
        bits_1,
        bits_1_half,
        bits_2,
    };
    pub const ParityType = enum(u1) {
        even,
        odd,
    };
    baud: BaudrateReloadFactor = .stop,
    char_length: CharacterLength = .bits_5,
    parity_enable: bool = false,
    parity_type: ParityType = .even,
    stop_bit_length: StopBitLength = .bits_1,
    clock_polarity: bool = false,
    _padding: u7 = 0,
};

/// 0x1f801048 + 0x10*N: MR (mode register)
/// REF: https://psx-spx.consoledev.net/serialinterfacessio/#0x1f801048-0x10n-mr-mode-register
pub fn MODE(comptime n: u1) *volatile SerialIoMode {
    return @ptrFromInt((KSEG1 + 0x1F80_1048) + (0x10 * @as(u32, n)));
}

/// 0x1f80104e + 0x10*N: BR (baud rate register)
/// REF: https://psx-spx.consoledev.net/serialinterfacessio/#0x1f80104e-0x10n-br-baud-rate-register
pub fn BAUD(comptime n: u1) *volatile u16 {
    return @ptrFromInt((KSEG1 + 0x1F80_104E) + (0x10 * @as(u32, n)));
}

/// 0x1f801040 + 0x10*N: DR (data register)
/// REF: https://psx-spx.consoledev.net/serialinterfacessio/#0x1f801040-0x10n-dr-data-register
pub fn DATA(comptime n: u1) *volatile u8 {
    return @ptrFromInt((KSEG1 + 0x1F80_1040) + (0x10 * @as(u32, n)));
}
