//! Definitions for hardware registers on the PSX.
//! REF: https://psx-spx.consoledev.net/

/// This is the start of the KSEG1 region of memory, which is used for peripherals.
/// The documentation linked above gives memory locations as an offset from here.
pub const KSEG1: u32 = 0xA000_0000;

/// The frequency of the PS1's CPU in hertz
pub const F_CPU = 33868800;
