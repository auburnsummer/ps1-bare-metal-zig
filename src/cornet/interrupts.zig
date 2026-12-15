const psx = @import("psx");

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
