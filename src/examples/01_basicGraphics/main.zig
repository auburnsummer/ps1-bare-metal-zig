// ps1-bare-metal - (C) 2023-2025 spicyjpeg
// ps1-bare-metal-zig - (C) 2026 auburnsummer

// Permission to use, copy, modify, and/or distribute this software for any
// purpose with or without fee is hereby granted, provided that the above
// copyright notice and this permission notice appear in all copies.

// THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES WITH
// REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY
// AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY SPECIAL, DIRECT,
// INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES WHATSOEVER RESULTING FROM
// LOSS OF USE, DATA OR PROFITS, WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR
// THER TORTIOUS ACTION, ARISING OUT OF OR IN CONNECTION WITH THE USE OR
// PERFORMANCE OF THIS SOFTWARE.

// In this tutorial we're going to initialize the GPU, set it up and display
// some simple hardware-rendered graphics (namely, a shaded triangle).

// While the PS1's GPU may appear complicated and daunting, its principle of
// operation is in actual fact very simple. At a high level it is simply a
// "rasterization machine" capable of drawing triangles, quads, rectangles and
// lines in 2D space (with 3D transformations being entirely the CPU's
// responsibility) and of displaying a rectangular cutout of its 1024x512x16bpp
// framebuffer, which resides in dedicated memory (VRAM). It is controlled using
// only two registers, one (GP0) for drawing commands and the other (GP1) for
// display control and other commands; we're going to see how to configure the
// video output and draw our triangle by writing the right commands to these
// registers.

// This tutorial will use the ps1/gpu_cmd.zig file I wrote, which contains
// functions for commands supported by the GPU. If you wish to write such a
// file yourself, you'll want to check out the GPU register and command documentation
// at:
//     https://psx-spx.consoledev.net/graphicsprocessingunitgpu

export fn __start() noreturn {}
