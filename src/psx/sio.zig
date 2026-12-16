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
    ///   0     TXEN    TX Enable                (0=Disable, 1=Enable)
    tx_enable: bool = false,
    ///   1     DTR     DTR Output Level         (0=Off, 1=On)
    dtr: bool = false,
    ///   2     RXEN    RX Enable                (SIO1: 0=Disable, 1=Enable)  ;Disable also clears RXFIFO
    /// (SIO0: 0=only receive when /CS low, 1=force receiving single byte)
    rx_enable: bool = false,
    ///   3     BRK     (SIO1) TX Output Level   (0=Normal, 1=Inverted, during Inactivity & Stop bits)
    invert: bool = false,
    ///   4     ERRRST  Acknowledge              (0=No change, 1=Reset SR.Bits 3,4,5,9)      (W)
    ack: bool = false,
    ///   5     RTS     (SIO1) RTS Output Level  (0=Off, 1=On)
    rts: bool = false,
    ///   6     INTRST  Reset                    (0=No change, 1=Reset most registers to zero) (W)
    reset: bool = false,
    ///   7     ?       (SIO1) unknown?          (read/write-able when FACTOR non-zero) (otherwise always zero)
    _padding: u1 = 0,
    ///   8-9   BUFSZ   RX Interrupt Mode        (0..3 = IRQ when RX FIFO contains 1,2,4,8 bytes)
    rx_irq_mode: RxInterruptMode = .bytes_1,
    ///   10    TXIEN   TX Interrupt Enable      (0=Disable, 1=Enable) ;when SR.0-or-2 ;Ready
    tx_irq_enable: bool = false,
    ///   11    RXIEN   RX Interrupt Enable      (0=Disable, 1=Enable) ;when N bytes in RX FIFO
    rx_irq_enable: bool = false,
    ///   12    DSRIEN  DSR Interrupt Enable     (0=Disable, 1=Enable) ;when SR.7  ;DSR high or /ACK low
    dsr_irq_enable: bool = false,
    ///   13    PORT?   (SIO0) Port Select       (0=port 1, 1=port 2) (/CS pulled low when bit 1 set)
    port: Sio0PortSelect = .port_1,
    ///   14-15         Not used                 (always zero)
    _padding1: u2 = 0,
};

// Note on naming conventions: anything that is memory mapped to a hardware register is getting UPPERCASE.
// This is somewhat against Zig naming convention but I think it's nice to be able to tell at a glance
// when something is a peripheral.
/// 0x1f80104a + 0x10*N: CR (control register)
/// REF: https://psx-spx.consoledev.net/serialinterfacessio/#0x1f80104a-0x10n-cr-control-register
pub fn CTRL(comptime n: u1) *volatile SerialIoControl {
    return @ptrFromInt(KSEG1 + 0x1F80_104A + (0x10 * @as(u32, n)));
}

pub const SerialIoStat = packed struct(u32) {
    ///   0     TXRDY   TX FIFO Not Full         (1=Ready for new byte)  (depends on CTS) (TX requires CTS)
    tx_ready: bool = false,
    ///   1     RXRDY   RX FIFO Not Empty        (0=Empty, 1=Data available)
    rx_data: bool = false,
    ///   2     TXU     TX Idle                  (1=Idle/Finished)       (depends on TXEN and on CTS)
    tx_idle: bool = false,
    ///   3     PERROR  RX Parity Error          (0=No, 1=Error; Wrong Parity, when enabled) (sticky)
    rx_parity_error: bool = false,
    ///   4     OE      (SIO1) RX FIFO Overrun   (0=No, 1=Error; received more than 8 bytes) (sticky)
    rx_fifo_overrun: bool = false,
    ///   5     FE      (SIO1) RX Framing Error  (0=No, 1=Error; Bad Stop Bit) (when RXEN)   (sticky)
    rx_bad_stop_bit: bool = false,
    ///   6     BRK?    (SIO1) RX Input Level    (0=Normal, 1=Inverted) ;only AFTER receiving Stop Bit
    rx_inverted: bool = false,
    ///   7     DSR     DSR Input Level          (0=Off, 1=On) (remote DTR) ;DSR not required to be on
    dsr_on: bool = false,
    ///   8     CTS     (SIO1) CTS Input Level   (0=Off, 1=On) (remote RTS) ;CTS required for TX
    cts: bool = false,
    ///   9     IRQ     Interrupt Request        (0=None, 1=IRQ) (See CR.Bit4,10-12)   (sticky)
    interrupt: bool = false,
    ///   10            Not used                 (always zero)
    unknown: bool = false,
    ///   11-31 ?       Baudrate Timer           (15-21 bit timer, decrementing at 33MHz)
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
    ///   0-1  BR     Baudrate Reload Factor  (1=MUL1, 2=MUL16, 3=MUL64) (or 0=MUL1 on SIO0, STOP on SIO1)
    baud: BaudrateReloadFactor = .stop,
    ///   2-3  CHLEN  Character Length        (0=5 bits, 1=6 bits, 2=7 bits, 3=8 bits)
    char_length: CharacterLength = .bits_5,
    ///   4    PEN    Parity Enable           (0=No, 1=Enable)
    parity_enable: bool = false,
    ///   5    P      Parity Type             (0=Odd, 1=Even)
    parity_type: ParityType = .even,
    ///   6-7  SB     (SIO1) stop bit length  (0=Reserved/1bit, 1=1bit, 2=1.5bits, 3=2bits)
    stop_bit_length: StopBitLength = .bits_1,
    ///   8    CPOL?  (SIO0) clock polarity   (0=High when idle, 1=Low when idle)
    clock_polarity: bool = false,
    ///   9-15        Not used                (always zero)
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
