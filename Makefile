# Optional open-source simulation flow (Icarus Verilog / Verilator).
# In Vivado you don't need this: use scripts/create_project.tcl instead.
#
#   make vectors              regenerate ROMs + test vectors (Python + numpy)
#   make sim_fft              bit-exact FFT test with Icarus
#   make frame SW=8085        render one VGA frame to sim/frame.png (Verilator)
#   make frame SW=A700 MIC_HZ=1174   same, microphone input fed a test tone
#   make frame_iverilog SW=.. same with Icarus (slower, ~1 min)
#   make lint                 Verilator lint of all RTL

RTL := $(wildcard rtl/*.sv)
SW  ?= 0005
MIC_HZ ?= 1174
# behavioral XADC for the open-source flow (Vivado uses the real primitive)
SIMLIB := sim/xadc_model.sv
VFLAGS := -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-TIMESCALEMOD

.PHONY: vectors sim_fft frame frame_iverilog lint clean

vectors:
	python3 tools/gen_fft32.py

sim_fft:
	iverilog -g2012 -o sim/tb_fft32.vvp tb/tb_fft32.sv rtl/fft32.sv rtl/twiddle_rom.sv
	vvp -n sim/tb_fft32.vvp +VEC_DIR=sim/vectors/

frame:
	verilator --binary --timing $(VFLAGS) \
	    -Mdir sim/obj_dir --top-module tb_top tb/tb_top.sv $(RTL) $(SIMLIB) -o tb_top
	sim/obj_dir/tb_top +SW=$(SW) +MIC_HZ=$(MIC_HZ) +PPM=sim/frame.ppm
	python3 tools/ppm_to_png.py sim/frame.ppm sim/frame.png

frame_iverilog:
	iverilog -g2012 -o sim/tb_top.vvp tb/tb_top.sv $(RTL) $(SIMLIB)
	vvp -n sim/tb_top.vvp +SW=$(SW) +MIC_HZ=$(MIC_HZ) +PPM=sim/frame.ppm
	python3 tools/ppm_to_png.py sim/frame.ppm sim/frame.png

lint:
	verilator --lint-only -Wno-TIMESCALEMOD $(RTL) $(SIMLIB) --top-module fft32_vga_top

clean:
	rm -rf sim/obj_dir sim/*.vvp sim/*.ppm sim/*.png vivado .Xil *.jou *.log
