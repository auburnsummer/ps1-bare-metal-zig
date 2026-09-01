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

fn fpToU16(fp: fixed.FixedPointA) u16 {
    const a = fp.int();
    const a2 = @abs(a);
    return @truncate(a2);
}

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

    var angle: i32 = 0;
    const radius: fixed.FixedPointA = .fromInt(50);
    const centre_x: fixed.FixedPointA = .fromInt(screen_width / 2);
    const centre_y: fixed.FixedPointA = .fromInt(screen_height / 2);

    const ONE_TWENTY_DEGREES = (1 << 15) / 3;

    while (true) {
        const frame_x: u10 = if (using_second_frame) screen_width else 0;
        const frame_y = 0;

        psx.GPU_GP1.* = gpuc.gp1FbOffset(frame_x, frame_y);

        var fba: std.heap.FixedBufferAllocator = if (using_second_frame) .init(&chain_1) else .init(&chain_2);
        const allocator = fba.allocator();
        using_second_frame = !using_second_frame;

        var table: gpu.DmaTable = .init(allocator, ordering_table_size);
        var packet = table.newPacket(6, 1);
        packet.data[0] = gpuc.gp0ShadedTriangle(.{ .r = 255, .g = 0, .b = 0 }, true, false, false);

        packet.data[1] = gpuc.gp0XY(
            fpToU16(centre_x.add(fixed.cos(angle).mul(radius))),
            fpToU16(centre_y.add(fixed.sin(angle).mul(radius))),
        );
        packet.data[2] = gpuc.gp0Rgb(.{ .r = 0, .g = 0, .b = 255 });

        const angle2 = angle +% ONE_TWENTY_DEGREES;
        packet.data[3] = gpuc.gp0XY(
            fpToU16(centre_x.add(fixed.cos(angle2).mul(radius))),
            fpToU16(centre_y.add(fixed.sin(angle2).mul(radius))),
        );
        packet.data[4] = gpuc.gp0Rgb(.{ .r = 0, .g = 255, .b = 0 });

        const angle3 = angle2 +% ONE_TWENTY_DEGREES;
        packet.data[5] = gpuc.gp0XY(
            fpToU16(centre_x.add(fixed.cos(angle3).mul(radius))),
            fpToU16(centre_y.add(fixed.sin(angle3).mul(radius))),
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

        angle = angle + 200;
        if (angle > (1 << 15)) {
            angle = 0;
        }
    }
}
