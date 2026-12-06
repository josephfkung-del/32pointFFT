# 32-Point FFT Spectrum Analyzer with VGA Output

A real-time 32-point FFT on an Artix-7 FPGA (Digilent **Basys 3**), written in
SystemVerilog for Vivado. An on-chip signal generator feeds the FFT, and a
640×480 VGA display shows the time-domain samples and the 32-bin magnitude
spectrum, refreshed every frame (60 Hz).

![sine at bin 5](docs/sine_bin5_linear.png)

*Simulated VGA frame (from `tb/tb_top.sv`): sine at bin 5. Top: the 32 input samples. Bottom: |X[k]|. The bar at bin 27 is the mirror image you get from a real input.*

## Highlights

* **Live microphone input** through the FPGA's on-chip ADC, with switch-selectable bin width (234.7 / 117.4 / 58.7 / 29.3 Hz). Whistle and the 7-segment display shows the pitch in Hz.
* **FFT core:** radix-2 decimation-in-time with one reused butterfly in a 4-stage pipeline, Q1.15 fixed point, **103 clocks per transform**. Bit-exact against a Python golden model on 19 test vectors; about **70–75 dB SNR** against a floating-point FFT.
* **Timing closure:** the first build missed 100 MHz by 1.3 ns on the FFT-readout/magnitude path. I pipelined that path and met timing with **+0.557 ns** worst negative slack. About 5,525 LUTs (27%), no block RAM.
* **Verification:** self-checking Vivado testbenches, a full-system testbench that checks VGA sync timing and dumps rendered frames (the screenshots below come from it), cross-checked in Icarus and Verilator, then validated on the board with notes A4–A7 read out at the right frequency.
* **Signal chain:** Hann window, alpha-max-beta-min magnitude, linear or log bars, peak detection, and an on-chip test signal generator (sine, square, saw, triangle, two-tone, impulse, noise).

---

## Quick start (Vivado)

1. Open Vivado → **Tools → Run Tcl Script…** → `scripts/create_project.tcl`
   (or `vivado -mode batch -source scripts/create_project.tcl`).
2. **Run Simulation** → runs `tb_fft32`. It should print
   `ALL 19 CASES PASSED (bit-exact)`.
3. **Generate Bitstream**, then **Open Hardware Manager → Program Device**.
   Or do it all from the command line:
   `vivado -mode batch -source scripts/build.tcl -tclargs program`
4. Plug a VGA monitor into the Basys 3, set `sw[2]` and `sw[0]` up (bin 5),
   and you should see the picture above.

## Controls

| Input | Function |
|---|---|
| `sw[4:0]`   | Tone frequency, integer bin 0–31. Microphone: `sw[1:0]` sets the bin width 234.7 / 117.4 / 58.7 / 29.3 Hz |
| `sw[7:5]`   | Fractional frequency in 1/8 bin (try 4 = +0.5 bin to see leakage) |
| `sw[10:8]`  | Source: 0 sine · 1 square · 2 sawtooth · 3 triangle · 4 two-tone (f, 3f) · 5 impulse · 6 sine + noise · **7 microphone** |
| `sw[12:11]` | Test signals: attenuation 0, −6, −12, −18 dB. Microphone: digital gain 1×, 4×, 16×, 64× |
| `sw[13]`    | Hann window on/off (purple square, top-left) |
| `sw[14]`    | Freeze display (red square) |
| `sw[15]`    | Log scale, 16 px = 6 dB (orange square); otherwise linear |
| `btnC`      | Reset |
| 7-segment   | Test signals: left two digits = frequency set on `sw[4:0]`, right two = detected peak bin (0–16). Microphone: frequency of the loudest bin in Hz |
| LEDs        | Mirror the switches |

Switch hex values used in the screenshots below (`sw[15:0]`):
`0005` sine bin 5 · `8085` bin 5.5, no window, log · `A085` same with Hann ·
`8102` square bin 2, log · `0403` two-tone bins 3 and 9.

| Bin 5.5, rectangular window (log) | Bin 5.5, Hann window (log) |
|---|---|
| ![](docs/bin5p5_no_window_log.png) | ![](docs/bin5p5_hann_log.png) |
| **Square wave, bin 2 (log): odd harmonics 2, 6, 10, 14, …** | **Two-tone: bins 3 and 9** |
| ![](docs/square_bin2_log.png) | ![](docs/two_tone_bin3.png) |

## Microphone input (Adafruit MAX9814 or any analog mic module)

The mic is read by the FPGA's built-in ADC (XADC) through the **JXADC** header.
The XADC's auxiliary inputs only accept **0–1 V**, while the MAX9814 output
sits at 1.25 V and swings up to 2 Vpp (0.25–2.25 V), so it needs a voltage
divider.

```
 MAX9814            Basys 3 JXADC header
 -------            --------------------  (top row: pins 1 2 3 4 GND 3V3)
  VDD  ───────────── pin 6  (3V3)
  GND  ───────────── pin 5  (GND)
  OUT  ──[ 10 kΩ ]──┬── pin 1  (XA1_P)
                    └──[ 4.7 kΩ ]── GND
                        pin 7  (XA1_N, directly below pin 1) ── GND
  GAIN  leave unconnected (60 dB) · tie to GND for 50 dB · to VDD for 40 dB
  AR    leave unconnected
```

The divider scales 0.25–2.25 V down to 0.08–0.72 V (bias ≈ 0.40 V). Any
ratio around 1/3 works: 2.2 kΩ + 1 kΩ, or three equal resistors with two in
series on top.

**Using it:** set `sw[10:8]` = 7 (SW8, SW9, SW10 up). SW13 (Hann window)
and SW15 (log scale) help. Raise SW11/SW12 for more digital gain if bars are
small. Whistle and the 7-segment display shows the pitch in Hz.

**Signal path:** XADC single-channel continuous mode on VAUX6 at 961.5 kSPS →
average of 128, 256, 512 or 1,024 conversions (acts as an anti-alias low-pass) →
DC blocker → gain → 32-sample ring buffer. `sw[1:0]` picks the average:

| `sw[1:0]` | Average | Sample rate | Bin width | Range (bins 0–16) |
|---|---|---|---|---|
| 0 | 128 | 7512 Hz | 234.7 Hz | 0–3756 Hz |
| 1 | 256 | 3756 Hz | 117.4 Hz | 0–1878 Hz |
| 2 | 512 | 1878 Hz | 58.7 Hz | 0–939 Hz |
| 3 | 1024 | 939 Hz | 29.3 Hz | 0–470 Hz | Files: `rtl/xadc_mic.sv`, `rtl/mic_buffer.sv`.

## Architecture

```
            ┌──────────────── spectrum_engine (runs once per frame, in vblank) ─────────────────┐
 switches ─►│ signal_gen ─► Hann window ─► fft32 ─► |X| ≈ max + 3/8·min ─► bar height (lin/log)│─► bar_flat / stem_flat
            │ (sine LUT,     (hann_rom,     (radix-2 DIT,                      peak search       │    peak_bin
            │  LFSR noise)    1 DSP)         4 DSPs)                                            │
            └────────────────────────────────────────────────────────────────────────────────────┘
                                   ▲ frame_tick                                         │
 100 MHz ─► ÷4 pix_tick ─► vga_timing (640×480@60) ─────────► vga_render ─► vgaRed/Green/Blue, Hsync, Vsync
                                                                     seg7_display ─► 7-segment
```

Everything runs on the 100 MHz clock; the 25 MHz pixel rate is a clock enable,
so there is only one clock domain and no MMCM is needed.

### FFT core (`rtl/fft32.sv`)

* Radix-2 decimation-in-time, iterative, **in place**: one butterfly unit is
  reused for all 5 stages × 16 butterflies.
* Inputs are written in natural order and stored at the **bit-reversed**
  address, so outputs come out in natural order.
* Butterfly pipeline (4 stages): operand fetch → complex multiply (4 DSP48s) → round →
  add/subtract + write back. The controller drains the pipeline between
  stages so stage *s+1* never reads a value stage *s* hasn't written yet.
* **Latency: 103 clocks** (1.03 µs at 100 MHz), measured in simulation.
* Fixed point: Q1.15 data and twiddles. Every stage scales by ½, so the
  output is X[k]/32 and **cannot overflow** for any input in [−1, 1).
  Products are rounded to nearest; the sums use round-half-up before the ½.
* Accuracy vs. a floating-point FFT: about **70–75 dB SNR**, max error ≈ 2 LSB
  (printed by `tools/gen_fft32.py`).

Butterfly address generation for butterfly `j` of stage `s`:

```
half = 2^s,  pos = j mod half,  top = (j / half)·2·half + pos,  bot = top + half
twiddle W32^k with k = pos · 16/half
X[top] = (A + B·W)/2,   X[bot] = (A − B·W)/2
```

### Display (`rtl/vga_render.sv`)

Each bin gets a 20-pixel column. `x/20` is computed as `(x·205) >> 12`, which
is exact for 0 ≤ x < 640 (checked exhaustively), so no divider is needed.
The spectrum is rendered only from registers written during vertical blanking,
so the picture never tears.

## Files

```
rtl/
  fft32_vga_top.sv     top level: Basys 3 ports, reset/switch sync, 7-seg BCD
  spectrum_engine.sv   per-frame sequencer: generate → window → FFT → magnitude → bars
  fft32.sv             32-point FFT core
  signal_gen.sv        test signal source (7 waveforms + DC)
  xadc_mic.sv          XADC on JXADC pin 1: analog mic, 128–1024x averaged, 7.5 kHz down to 939 Hz
  mic_buffer.sv        DC blocker, gain, 32-sample ring buffer
  vga_timing.sv        640×480@60 Hz sync generator
  vga_render.sv        draws stems, bars, grid, markers
  seg7_display.sv      4-digit multiplexed 7-segment driver
  twiddle_rom.sv       ┐
  sine_lut.sv          ├ generated by tools/gen_fft32.py (don't edit by hand)
  hann_rom.sv          ┘
tb/
  tb_fft32.sv          self-checking, bit-exact FFT test (19 vectors)
  tb_top.sv            full system: checks hsync/vsync timing, dumps a frame as PPM
constraints/basys3.xdc pin map + 100 MHz clock
scripts/
  create_project.tcl   builds the Vivado project
  build.tcl            synth → impl → bitstream (→ optional program)
tools/
  gen_fft32.py         ROM generator + bit-exact Python golden model + test vectors
  ppm_to_png.py        converts tb_top's frame dump to PNG
sim/vectors/           fft_in.hex, fft_expected.hex, case_names.txt
sim/xadc_stim.txt      analog stimulus for Vivado's XADC model (1174 Hz tone)
sim/xadc_model.sv      XADC stand-in for Icarus/Verilator only (not for Vivado)
docs/                  simulated screenshots
Makefile               optional open-source flow (Icarus / Verilator)
```

## Simulating a full VGA frame

In Vivado: in the Sources pane, right-click `tb_top` under *Simulation Sources*
→ **Set as Top**, then Run Simulation (it runs ≈ 50 ms of sim time). To pick
a switch setting, set *Simulation Settings → xsim.simulate.xsim.more_options*
to `-testplusarg SW=8085`. The frame is written to `frame.ppm` in the xsim run
directory (`vivado/fft32_vga.sim/sim_1/behav/xsim/`). Convert with
`python3 tools/ppm_to_png.py frame.ppm`.

With open-source tools: `make frame SW=8085` (Verilator, ~2 s), or
`make frame SW=A700 MIC_HZ=1174` to feed a tone into the microphone path, or
`make frame_iverilog SW=8085` (~30 s). Icarus prints a few
"constant selects in always_* processes" notes. They're harmless, and both
simulators produce identical frames.

## Changing things

* **Regenerating ROMs / vectors:** `python3 tools/gen_fft32.py` (needs numpy).
  If you change the number of test cases, update `NUM_CASES` in `tb/tb_fft32.sv`.
* **Other boards:** Only `constraints/basys3.xdc` and the part number in
  `scripts/create_project.tcl` are board-specific. For a **Nexys A7-100T** use
  part `xc7a100tcsg324-1`, its master XDC pin names, and an active-low
  `CPU_RESETN` (invert it into `btnC`). The Nexys A7 has 8 seven-segment
  digits, so tie `AN[7:4]` high.
* **Bigger FFTs:** the address generator and twiddle ROM generalize to
  N = 2^m by widening `stage`/`bf` and regenerating the ROM. Swap the register
  array for a block RAM (two-port, ping-pong) once N grows past ~128.
