const std = @import("std");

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
};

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

    try expectEqual(fp_1.mul(fp_2).value(), 0x0eeee_eee);

    // overflow test
    try expectEqual(fp_2.mul(fp_2).value(), std.math.maxInt(i32));

    // overflow test the other way
    const fp_3: FixedPointA = @enumFromInt(-0x0eeee_eee);
    try expectEqual(fp_3.mul(fp_2).value(), std.math.minInt(i32));
}
