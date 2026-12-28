//! Definitions for hardware registers on the PSX.
//! REF: https://psx-spx.consoledev.net/

pub const common = @import("./common.zig");
pub const sio = @import("./sio.zig");
pub const gpu = @import("./gpu.zig");
pub const irq = @import("./irq.zig");
pub const gp1 = @import("./gp1.zig");
pub const gp0 = @import("./gp0.zig");
pub const dma = @import("./dma.zig");
