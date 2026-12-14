const cornet = @import("cornet");
const psx = @import("psx");
const std = @import("std");

const stdio = cornet.stdio;

pub fn main() noreturn {
    stdio.enableSio1Logging();
    while (true) {
        stdio.printSio1Character('a');
        stdio.printSio1Character('b');
        stdio.printSio1Character('c');
        stdio.printSio1Character('\n');
        std.log.info("hello", .{});
    }
}
