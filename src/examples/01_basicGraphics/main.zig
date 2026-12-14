const cornet = @import("cornet");
const psx = @import("psx");
const std = @import("std");

const stdio = cornet.stdio;
pub const std_options_debug_io: std.Io = undefined;
pub const std_options = stdio.std_options;

comptime {
    _ = @import("rt");
}

export fn __start() noreturn {
    stdio.enableSio1Logging();
    while (true) {
        stdio.printSio1Character('a');
        stdio.printSio1Character('b');
        stdio.printSio1Character('c');
        stdio.printSio1Character('\n');
        std.log.info("hello", .{});
    }
}
