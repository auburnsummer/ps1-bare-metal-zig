const psx = @import("psx");

/// Disables interrupt service routines (where an interrupt causes
/// program execution to jump to a handler).
/// We can still read interrupt status manually from registers.
/// Note: our entry point calls this by default
pub fn disableInterruptHandlers() void {
    psx.irq.MASK.* = psx.irq.Interrupts{
        .vblank = false,
        .cdrom = false,
        .dma = false,
        .gpu = false,
        .gun = false,
        .sio0 = false,
        .sio1 = false,
        .spu = false,
        .tmr0 = false,
        .tmr1 = false,
        .tmr2 = false,
    };
}
