// /*
//  * ps1-bare-metal - (C) 2023-2025 spicyjpeg
//. * ps1-bare-metal-zig - 2026 auburnsummer
//  *
//  * Permission to use, copy, modify, and/or distribute this software for any
//  * purpose with or without fee is hereby granted, provided that the above
//  * copyright notice and this permission notice appear in all copies.
//  *
//  * THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
//  * REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY
//  * AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
//  * INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
//  * LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR
//  * OTHER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
//  * PERFORMANCE OF THIS SOFTWARE.
//  */

//
// This is the spinning cube example but _not_ using the GTE.
// It runs at [insert number here] FPS

const std = @import("std");
const gpu = @import("runtime").gpu;
const logging = @import("runtime").logging;
const gpuc = @import("ps1").gpu_cmd;
const psx = @import("ps1").registers;
const pcsx = @import("runtime").pcsx;

const fixed = @import("runtime").fixed;

const screen_width = 320;
const screen_height = 240;
const gpa_chain_buffer_size = 1024 * 4;
const ordering_table_size = 32;

var chain_1: [gpa_chain_buffer_size]u8 align(4) = undefined;
var chain_2: [gpa_chain_buffer_size]u8 align(4) = undefined;

pub const Vec2 = struct {
    x: fixed.FixedPointA,
    y: fixed.FixedPointA,

    pub const i: Vec2 = .{
        .x = .fromInt(1),
        .y = .fromInt(0),
    };

    pub const j: Vec2 = .{
        .x = .fromInt(0),
        .y = .fromInt(1),
    };

    pub fn mulMat(self: Vec2, matrix: Matrix22) Vec2 {
        const ax = self.x.mul(matrix.a);
        const by = self.y.mul(matrix.b);
        const cx = self.x.mul(matrix.c);
        const dy = self.y.mul(matrix.d);
        return .{
            .x = ax.add(by),
            .y = cx.add(dy),
        };
    }

    pub fn scale(self: Vec2, scalar: fixed.FixedPointA) Vec2 {
        return .{
            .x = self.x.mul(scalar),
            .y = self.y.mul(scalar),
        };
    }

    pub fn add(self: Vec2, other: Vec2) Vec2 {
        return .{
            .x = self.x.add(other.x),
            .y = self.y.add(other.y),
        };
    }
};

pub const Vec3 = struct {
    x: fixed.FixedPointA,
    y: fixed.FixedPointA,
    z: fixed.FixedPointA,

    /// 1 unit to the left.
    pub const i: Vec3 = .{
        .x = .fromInt(1),
        .y = .fromInt(0),
        .z = .fromInt(0),
    };

    /// 1 unit downwards.
    pub const j: Vec3 = .{
        .x = .fromInt(0),
        .y = .fromInt(1),
        .z = .fromInt(0),
    };

    /// 1 unit into the screen.
    pub const k: Vec3 = .{
        .x = .fromInt(0),
        .y = .fromInt(0),
        .z = .fromInt(1),
    };

    pub fn scale(self: Vec3, scalar: fixed.FixedPointA) Vec3 {
        return .{
            .x = self.x.mul(scalar),
            .y = self.y.mul(scalar),
            .z = self.z.mul(scalar),
        };
    }

    pub fn add(self: Vec3, other: Vec3) Vec3 {
        return .{
            .x = self.x.add(other.x),
            .y = self.y.add(other.y),
            .z = self.z.add(other.z),
        };
    }

    pub fn mulMat(self: Vec3, matrix: Matrix33) Vec3 {
        const v = self;
        const m = matrix;
        const xa = v.x.mul(m.a);
        const yb = v.y.mul(m.b);
        const zc = v.z.mul(m.c);
        const xd = v.x.mul(m.d);
        const ye = v.y.mul(m.e);
        const zf = v.z.mul(m.f);
        const xg = v.x.mul(m.g);
        const yh = v.y.mul(m.h);
        const zi = v.z.mul(m.i);
        return .{
            .x = xa.add(yb).add(zc),
            .y = xd.add(ye).add(zf),
            .z = xg.add(yh).add(zi),
        };
    }

    pub fn from2D(self: Vec2) Vec3 {
        return .{
            .x = self.x,
            .y = self.y,
            .z = .fromInt(0),
        };
    }

    pub fn to2D(self: Vec3) Vec2 {
        // the "projector screen" we'll say is the plane at z=1
        // and the "camera" is at sw/2, sh/2, 0
        // so what I want is, if I draw a line from the camera to ths point,
        // on the point where z=1, what is the x and y?
        // I guess technically this means the camera is always "pointing" towards
        // positive z. ah well good enough for now :)
        // as z moves from 0 to z, x moves from camera.x to self.x, and y moves from camera.y to self.y
        // so I want to find the difference, and add a proportion of that difference to the x and y depending on how far away z is
        const x_diff = self.x.subtract(camera.x);
        const y_diff = self.y.subtract(camera.y);
        return .{
            .x = camera.x.add(x_diff.div(self.z)),
            .y = camera.y.add(y_diff.div(self.z)),
        };
    }
};

pub const Matrix22 = struct {
    a: fixed.FixedPointA,
    b: fixed.FixedPointA,

    c: fixed.FixedPointA,
    d: fixed.FixedPointA,
};

/// this is laid out row-wise (a b c is a row, d e f is a row)
pub const Matrix33 = struct {
    a: fixed.FixedPointA,
    b: fixed.FixedPointA,
    c: fixed.FixedPointA,

    d: fixed.FixedPointA,
    e: fixed.FixedPointA,
    f: fixed.FixedPointA,

    g: fixed.FixedPointA,
    h: fixed.FixedPointA,
    i: fixed.FixedPointA,

    /// Return a matrix that rolls a vector (rotation around z axis)
    pub fn roll(angle: i32) Matrix33 {
        // i [1 0 0] becomes [cos sin 0]
        // j [0 1 0] becomes [-sin cos 0]
        // z [0 0 1] stays [0 0 1]

        const cos = fixed.cos(angle);
        const sin = fixed.sin(angle);
        const nsin = sin.mul(.fromInt(-1));
        const zero: fixed.FixedPointA = .fromInt(0);
        const one: fixed.FixedPointA = .fromInt(1);

        return .{
            .a = cos,
            .b = nsin,
            .c = zero,
            .d = sin,
            .e = cos,
            .f = zero,
            .g = zero,
            .h = zero,
            .i = one,
        };
    }

    /// Return a matrix that pitches a vector (rotation around x axis)
    pub fn pitch(angle: i32) Matrix33 {
        // i [1 0 0] stays [1 0 0]
        // j [0 1 0] becomes [0 cos -sin]
        // z [0 0 1] becomes [0 sin cos]
        const cos = fixed.cos(angle);
        const sin = fixed.sin(angle);
        const nsin = sin.mul(.fromInt(-1));
        const zero: fixed.FixedPointA = .fromInt(0);
        const one: fixed.FixedPointA = .fromInt(1);
        return .{
            .a = one,
            .b = zero,
            .c = zero,
            .d = zero,
            .e = cos,
            .f = sin,
            .g = zero,
            .h = nsin,
            .i = cos,
        };
    }

    /// return a matrix that yaws a vector (rotation around y axis)
    pub fn yaw(angle: i32) Matrix33 {
        // i [1 0 0] becomes [cos 0 sin]
        // j [0 1 0] stays [0 1 0]
        // z [0 0 1] becomes [-sin 0 cos]
        const cos = fixed.cos(angle);
        const sin = fixed.sin(angle);
        const nsin = sin.mul(.fromInt(-1));
        const zero: fixed.FixedPointA = .fromInt(0);
        const one: fixed.FixedPointA = .fromInt(1);
        return .{
            .a = cos,
            .b = zero,
            .c = nsin,
            .d = zero,
            .e = one,
            .f = zero,
            .g = sin,
            .h = zero,
            .i = cos,
        };
    }
};

fn fpToU16(fp: fixed.FixedPointA) u16 {
    const a = fp.int();
    const a2 = @abs(a);
    return @truncate(a2);
}

const radius: fixed.FixedPointA = .fromInt(200);

const centre: Vec3 = .{
    .x = .fromInt(screen_width / 2),
    .y = .fromInt(screen_height / 2),
    .z = .fromInt(10),
};

const camera: Vec3 = .{
    .x = .fromInt(screen_width / 2),
    .y = .fromInt(screen_height / 2),
    .z = .fromInt(0),
};

const ONE_TWENTY_DEGREES = (1 << 15) / 3;

const init_rotation: Matrix33 = .roll(ONE_TWENTY_DEGREES);

const p1: Vec3 = .from2D(.i);

const p2: Vec3 = p1.mulMat(init_rotation);

const p3: Vec3 = p2.mulMat(init_rotation);

pub fn main() noreturn {
    logging.initSerialIo();

    if (psx.GPU_STAT.video_mode == .pal) {
        std.log.info("Using PAL mode", .{});
        gpu.setupGpu(.pal, screen_width, screen_height);
    } else {
        std.log.info("Using NTSC mode", .{});
        gpu.setupGpu(.ntsc, screen_width, screen_height);
    }

    var using_second_frame: bool = false;

    var roll_angle: i32 = 100;
    // const roll_angle: i32 = 0;

    while (true) {
        const frame_x: u10 = if (using_second_frame) screen_width else 0;
        const frame_y = 0;

        psx.GPU_GP1.* = gpuc.gp1FbOffset(frame_x, frame_y);

        var fba: std.heap.FixedBufferAllocator = if (using_second_frame) .init(&chain_1) else .init(&chain_2);
        const allocator = fba.allocator();
        using_second_frame = !using_second_frame;

        const mat: Matrix33 = .pitch(roll_angle);

        std.log.info("{x}", .{roll_angle});
        std.log.info("{x} {x} {x}", .{ mat.a, mat.b, mat.c });
        std.log.info("{x} {x} {x}", .{ mat.d, mat.e, mat.f });
        std.log.info("{x} {x} {x}", .{ mat.g, mat.h, mat.i });

        const p1_3 = p1.mulMat(mat).scale(radius).add(centre);
        const p2_3 = p2.mulMat(mat).scale(radius).add(centre);
        const p3_3 = p3.mulMat(mat).scale(radius).add(centre);

        std.log.info("{x} {x} {x}", .{ p1_3.x, p1_3.y, p1_3.z });
        std.log.info("{x} {x} {x}", .{ p2_3.x, p2_3.y, p2_3.z });
        std.log.info("{x} {x} {x}", .{ p3_3.x, p3_3.y, p3_3.z });

        const p1_t = p1_3.to2D();
        const p2_t = p2_3.to2D();
        const p3_t = p3_3.to2D();

        var table: gpu.DmaTable = .init(allocator, ordering_table_size);
        var packet = table.newPacket(6, 1);
        packet.data[0] = gpuc.gp0ShadedTriangle(.{ .r = 255, .g = 0, .b = 0 }, true, false, false);

        packet.data[1] = gpuc.gp0XY(
            fpToU16(p1_t.x),
            fpToU16(p1_t.y),
        );
        packet.data[2] = gpuc.gp0Rgb(.{ .r = 0, .g = 0, .b = 255 });
        packet.data[3] = gpuc.gp0XY(
            fpToU16(p2_t.x),
            fpToU16(p2_t.y),
        );
        packet.data[4] = gpuc.gp0Rgb(.{ .r = 0, .g = 255, .b = 0 });

        packet.data[5] = gpuc.gp0XY(
            fpToU16(p3_t.x),
            fpToU16(p3_t.y),
        );

        // Place the framebuffer offset and screen clearing commands last, as
        // the "furthest away" items in the table. Since the ordering table is
        // reversed (see the allocateGP0Packet() note), this ensures they'll be
        // executed first.
        packet = table.newPacket(4, ordering_table_size - 1);
        packet.data[0] = gpuc.gp0SetPage(.{}, true, false);
        packet.data[1] = gpuc.gp0FbOffset1(frame_x, frame_y);
        packet.data[2] = gpuc.gp0FbOffset2(
            frame_x + screen_width - 1,
            frame_y + screen_height - 1,
        );
        packet.data[3] = gpuc.gp0FbOrigin(frame_x, frame_y);

        packet = table.newPacket(3, ordering_table_size - 2);
        packet.data[0] = gpuc.gp0VramFill(.{ .r = 64, .g = 64, .b = 64 });
        packet.data[1] = gpuc.gp0XY(frame_x, frame_y);
        packet.data[2] = gpuc.gp0WidthHeight(screen_width, screen_height);

        gpu.waitForGp0Ready();
        gpu.waitForVSync();

        gpu.sendGpuLinkedList(@ptrCast(&table.anchors[table.anchors.len - 1]));

        roll_angle = roll_angle + 1;
        if (roll_angle > (200)) {
            roll_angle = 0;
        }
    }
}
