This is a WIP rough port of [ps1-bare-metal](https://github.com/spicyjpeg/ps1-bare-metal) to Zig.

The primary motivation is learning low-level/embedded programming, game programming, and Zig.
This is not intended to be a primary resource for PlayStation 1 development in general.

# Running

Setup Python:

```
cd tools
python -m .venv
. .venv/bin/activate
pip install -r requirements.txt
```

Then:

`zig build`

You can also build individual examples:

`zig build 00_helloWorld`

And you can add `-Dpcsx` to automatically start the PCSX-Redux emulator:

`zig build 01_helloWorld -Dpcsx`