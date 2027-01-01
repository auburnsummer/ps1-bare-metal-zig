pub const Rgb16 = packed struct(u16) {
    r: u5 = 0,
    g: u5 = 0,
    b: u5 = 0,
    transparent: bool = false,
};
