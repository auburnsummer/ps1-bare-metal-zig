const std = @import("std");

comptime {
    _ = @import("./math.zig");
}

// there are two types of fixed point numbers used in the ps1:
// 20.12 (which we'll call "A")
// 16.16 (which we'll call "B")

/// A 20.12 fixed point number.
pub const FixedPointA = enum(i32) {
    unit = 1 << 12,
    _,

    /// the internal layout. there's some helper functions for moving back and forth.
    pub const Layout = packed struct(i32) {
        frac: u12,
        int: i20,
        pub fn to(self: Layout) i32 {
            return @as(i32, @bitCast(self));
        }
        pub fn from(n: i32) Layout {
            return @as(Layout, @bitCast(n));
        }
    };

    /// return a fixed point number representing the integer with a 0 fraction
    pub fn fromInt(num: i20) FixedPointA {
        const s: Layout = .{ .frac = 0, .int = num };
        return @enumFromInt(s.to());
    }

    /// get the backing integer.
    pub fn value(self: FixedPointA) i32 {
        return @intFromEnum(self);
    }

    /// get the integer part
    pub fn int(self: FixedPointA) i20 {
        const s: Layout = .from(self.value());
        return s.int;
    }

    /// add two fixed point numbers.
    pub fn add(a: FixedPointA, b: FixedPointA) FixedPointA {
        const c: i32 = a.value() + b.value();
        return @enumFromInt(c);
    }

    pub fn subtract(a: FixedPointA, b: FixedPointA) FixedPointA {
        const c: i32 = a.value() - b.value();
        return @enumFromInt(c);
    }

    pub fn abs(a: FixedPointA) FixedPointA {
        if (a.value() < 0) {
            return a.mul(@enumFromInt(-1));
        }
        return a;
    }

    pub fn mul(a: FixedPointA, b: FixedPointA) FixedPointA {
        // fixed point numbers are basically fractions. so to use base 10 as an example:
        // 2/10 * 4/10 = 8/100.
        // the denominator of the result is the product of the denominators of the input.
        // for this, the denominator is "12 bits" (2^12). 12 bits * 12 bits = 24 bits (2^24)
        // so to convert it back from a 24 bit denominator to a 12 bit denominator, we divide by 2^12 (right shift 12)
        const c: i64 = std.math.mulWide(i32, a.value(), b.value());
        const d = c >> 12;
        if (d > std.math.maxInt(i32)) {
            return @enumFromInt(std.math.maxInt(i32));
        }
        if (d < std.math.minInt(i32)) {
            return @enumFromInt(std.math.minInt(i32));
        }
        return @enumFromInt(@as(i32, @truncate(d)));
    }

    pub fn div(n: FixedPointA, d: FixedPointA) FixedPointA {
        if (d.value() == 0) {
            // dividing by 0 saturates
            return @enumFromInt(std.math.maxInt(i32));
        }
        // shift numerator by 12
        const n_s: i64 = @as(i64, @intCast(n.value())) << 12;
        // divide by denominator as is. the result returns to 12 fraction bits already.
        const result_s: i64 = @divFloor(n_s, @as(i64, @intCast(d.value())));

        return @enumFromInt(@as(i32, @truncate(result_s)));
    }
};

// angle (with 2^15 units/circle)
pub fn sin(angle: i32) FixedPointA {
    var x: i32 = angle;
    const qN: i32 = 13;
    const qA: i32 = 12;
    const B: i32 = 19900;
    const C: i32 = 3516;

    const c = x << (30 - qN);
    x -= 1 << qN;

    x = x << (31 - qN);
    x = x >> (31 - qN);
    x = x * x >> (2 * qN - 14);

    var y = B - (x * C >> 14);
    y = (1 << qA) - (x * y >> 16);

    if (c >= 0) {
        return @enumFromInt(y);
    } else {
        return @enumFromInt(-y);
    }
}

pub fn cos(angle: i32) FixedPointA {
    const angle2 = angle + ((1 << 15) / 4);
    return sin(angle2);
}

test "sin" {
    const expectEqual = std.testing.expectEqual;

    const FULL_CIRCLE = 1 << 15;
    const NINETY_DEGREES = FULL_CIRCLE / 4;
    const FOURTY_FIVE_DEGREES = NINETY_DEGREES / 2;

    try expectEqual(sin(0).value(), 0);
    try expectEqual(sin(FULL_CIRCLE).value(), 0);
    try expectEqual(sin(NINETY_DEGREES).value(), 0x00001_000);
    try expectEqual(sin(FOURTY_FIVE_DEGREES).value(), 0x00000_b5c);
}

test "20.12 fixed point int" {
    const expectEqual = std.testing.expectEqual;
    const fp: FixedPointA = @enumFromInt(0x00001_000);
    try expectEqual(fp.int(), 1);
    const fp2: FixedPointA = .fromInt(1);
    try expectEqual(fp.value(), fp2.value());
    // let's try some negative ones
    const nfp: FixedPointA = .fromInt(-234);
    try expectEqual(nfp.int(), -234);
}

test "20.12 fixed point add" {
    const expectEqual = std.testing.expectEqual;

    const fp_1: FixedPointA = @enumFromInt(0x00001_000);
    const fp_2: FixedPointA = @enumFromInt(0x0eeee_eee);

    try expectEqual(fp_1.add(fp_2).value(), 0x0eeef_eee);
    // let's try a negative
    const fp_3: FixedPointA = @enumFromInt(-0xabcd_eff);

    try expectEqual(fp_3.add(fp_1).value(), -0xabcc_eff);
    try expectEqual(fp_1.add(fp_3).value(), -0xabcc_eff);
}

test "20.12 fixed point mul" {
    const expectEqual = std.testing.expectEqual;

    const fp_1: FixedPointA = @enumFromInt(0x00001_000);
    const fp_2: FixedPointA = @enumFromInt(0x0eeee_eee);

    try expectEqual(
        0x0eeee_eee,
        fp_1.mul(fp_2).value(),
    );

    // overflow test
    try expectEqual(
        std.math.maxInt(i32),
        fp_2.mul(fp_2).value(),
    );

    // overflow test the other way
    const fp_3: FixedPointA = @enumFromInt(-0x0eeee_eee);
    try expectEqual(
        std.math.minInt(i32),
        fp_3.mul(fp_2).value(),
    );
}

test "20.12 fixed point div" {
    const expectEqual = std.testing.expectEqual;
    const one: FixedPointA = @enumFromInt(0x00001_000);
    const insect: FixedPointA = @enumFromInt(0x0beee_eee);
    try expectEqual(
        0x0beee_eee,
        insect.div(one).value(),
    );

    // divide by 2
    const two: FixedPointA = @enumFromInt(0x00002_000);
    try expectEqual(
        0x05f77_777,
        insect.div(two).value(),
    );

    // divide by 0.5 (multiply by 2)
    const half: FixedPointA = @enumFromInt(0x00000_800);
    try expectEqual(
        0x17ddd_ddc,
        insect.div(half).value(),
    );

    // saturates on 0
    const zero: FixedPointA = @enumFromInt(0x00000_000);
    try expectEqual(
        std.math.maxInt(i32),
        insect.div(zero).value(),
    );
}
