/// This is the common entry point for all examples.
/// The individual example is available under the `main` import.
const main_module = @import("main");
const cornet = @import("cornet");
const std = @import("std");

const stdio = cornet.stdio;
/// Disable the default std_options_debug_io implementation.
/// in the future I could replace this with a minimal `Io` that uses SIO1 or the kernel functions.
pub const std_options_debug_io: std.Io = undefined;
/// Set std_options to the one provided by my cornet library which logs to SIO1.
pub const std_options = stdio.std_options;

// Add symbols like `memset`, `memcpy` etc.
// Normally this would be provided by Zig's `compiler-rt`, but it doesn't support MIPS-I.
// We also disable Zig's compiler-rt in our build.zig.
comptime {
    _ = @import("rt");
}

const bss_start = @extern([*]u8, .{ .name = "_bssStart" });
const bss_end = @extern([*]u8, .{ .name = "_bssEnd" });

/// The symbol Zig will use as the entry point. note the two underscores.
export fn __start() noreturn {
    // clear the bss section. global variables that are initialized to 0 tend to go here.
    const len = bss_end - bss_start;
    @memset(bss_start[0..len], 0);

    cornet.interrupts.disableInterruptHandlers();

    // Global constructors would go here. I don't believe I use anything in that atm

    main_module.main();

    // Global destructors would go here. But main() is `noreturn` so is it possible to
    // reach here?
}
