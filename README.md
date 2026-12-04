# SimpleRISC High-Performance ALU — Deliverable Package

## Contents
- `report/ALU_Design_Report.docx` — the design report (start here).
- `rtl/alu.v` — the new optimized ALU (deliverable RTL).
- `rtl/div_iterative.v` — bonus/appendix: verified 32-cycle multi-cycle
  divider proposed as the fix for the DIV/MOD timing bottleneck discussed
  in the report (Section 5). Not wired into the core by default.
- `rtl/*.v`, `rtl/*.vh` — full core RTL (includes 3 pre-existing bugs found
  and fixed in the provided skeleton: missing `dmem.v`, a duplicate-driver
  bug on `wb_data`, and a synchronous dmem read port; see report Section 1).
- `tools/asm.py` — full two-pass SimpleRISC assembler (the original
  `tools/asm.py` in the assignment zip was an empty stub).
- `program.asm` / `program.hex` — 102-instruction self-checking test
  program covering every ALU op plus load/store/branch/call-ret (11 test
  groups; far exceeds the "5 custom test cases" requirement).
- `tb/tb_alu.v` — ALU unit testbench: 531 directed + randomized vectors.
- `tb/tb_div_iterative.v` — divider unit testbench: 108 vectors.
- `tb/tb_simplerisc.v` — full-core testbench, self-checks via register r13.
- `proof/` — saved simulation console logs and the core's waveform (`.vcd`,
  open with GTKWave) as required "Simulation Proof" / "Test Cases" proof.
- `synthesis_logs/` — raw Yosys synthesis logs backing every number in the
  report's timing/area tables, including a side-by-side baseline synthesis
  of the original placeholder ALU for comparison.

## Quick start (current flow)

```bash
make test    # ALU 531/531, ALU baseline, divider 108/108, core 11/11
make synth   # ADD/SUB/SLT datapath: new vs ripple baseline -> results/
```

Honest claim-vs-measured table: `results/SUMMARY.md`. Interview prep:
`docs/INTERVIEW_NOTES.md`. Note: `synthesis_logs/` is an older run (Yosys 0.33)
whose probe sources are not in this repo; use `results/` instead.

## How to reproduce every result (older manual flow)

Requires `iverilog` and `yosys` (both open-source, `apt install iverilog
yosys` on Debian/Ubuntu).

```bash
# 1. Assemble the test program (only needed if you edit program.asm)
python3 tools/asm.py program.asm program.hex

# 2. ALU unit testbench (531 vectors)
iverilog -g2012 -o sim_alu.vvp tb/tb_alu.v rtl/alu.v -I rtl
vvp sim_alu.vvp

# 3. Iterative divider unit testbench (108 vectors)
iverilog -g2012 -o sim_div.vvp tb/tb_div_iterative.v rtl/div_iterative.v
vvp sim_div.vvp

# 4. Full core simulation (self-checks via r13; also emits wave.vcd)
iverilog -g2012 -o sim.vvp tb/tb_simplerisc.v rtl/simplerisc_top.v \
    rtl/decode.vh rtl/immu.v rtl/alu.v rtl/regfile.v rtl/control_unit.v \
    rtl/imem.v rtl/dmem.v -I rtl
vvp sim.vvp

# 5. Synthesis / logic-depth analysis (matches synthesis_logs/synth_alu_new.log)
yosys -p "read_verilog -I rtl rtl/alu.v; hierarchy -top alu; proc; opt; \
    techmap; opt; abc -g cmos2; opt; stat; ltp -noff"
```

All of the above passed with **zero errors** when this package was built
(see `proof/*.txt` for the exact transcripts).

## Notes for anyone extending this

- `rtl/alu.v` is the only file required to satisfy "replace the placeholder
  ALU by swapping `alu.v`" — everything else is either a fix to get the
  provided skeleton compiling/simulating at all, or additional verification
  infrastructure.
- If you want DIV/MOD to actually hit 250 MHz on silicon/FPGA (not just the
  rest of the ALU), you need `div_iterative.v` wired into a stall-capable
  version of `simplerisc_top.v` — see report Section 5 for the exact
  interface it exposes (`start` / `busy` / `done`).
