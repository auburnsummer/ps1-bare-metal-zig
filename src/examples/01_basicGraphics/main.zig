const cornet = @import("cornet");
const psx = @import("psx");
const std = @import("std");

const stdio = cornet.stdio;

pub fn main() noreturn {
    // This sets up SIO1 in the same way as 00_helloWorld does.
    // After this is called, we may use `std.log.info` etc to print to SIO1.
    stdio.enableSio1Logging();
    std.log.info("Hello World!", .{});

    while (true) {}
}
