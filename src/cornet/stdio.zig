const psx = @import("psx");
const sio = psx.sio;

const std = @import("std");

const MAXIMUM_LOG_SIZE = 80;

const EnabledLoggers = struct {
    sio1: bool = false,
};

var enabled_loggers: EnabledLoggers = .{};

/// Enable logging to the PS1's SIO1 interface.
/// Make sure you set std_options to the one defined in here!
pub fn enableSio1Logging() void {
    // Reset the serial interface...
    sio.CTRL(1).reset = true;

    // ...and initialize it to output data with
    // 8 data bits, 1 stop bit and no parity...
    sio.MODE(1).* = sio.SerialIoMode{
        .baud = .mul1,
        .char_length = .bits_8,
        .stop_bit_length = .bits_1,
    };

    // ...at 115200bps.
    sio.BAUD(1).* = psx.common.F_CPU / 115200;

    // Turn SIO1 on.
    sio.CTRL(1).* = sio.SerialIoControl{
        .tx_enable = true,
        .rx_enable = true,
        .rts = true,
    };

    enabled_loggers.sio1 = true;
}

pub fn printSio1Character(char: u8) void {
    while (sio.STAT(1).cts and !sio.STAT(1).tx_ready) {}

    if (sio.STAT(1).cts) {
        sio.DATA(1).* = char;
    }
}

pub fn print(string: []const u8) void {
    if (enabled_loggers.sio1) {
        for (string) |char| {
            printSio1Character(char);
        }
    }
}

fn logFn(
    comptime message_level: std.log.Level,
    comptime _: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    print(comptime message_level.asText() ++ ":");

    // then print out the rest.
    var buffer: [MAXIMUM_LOG_SIZE]u8 = undefined;

    const message = std.mem.print(&buffer, format ++ "\n", args);
    if (message) |slice| {
        print(slice);
    } else |_| {
        print("[printString: Not enough space in buffer]");
    }
}

pub const std_options: std.Options = .{
    .logFn = logFn,
    .log_level = .info,
};
