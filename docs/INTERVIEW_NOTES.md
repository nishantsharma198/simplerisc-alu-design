# SimpleRISC ALU: interview notes

## Modules (rtl/)
- **alu.v**: the ALU. A 4-bit `op` selects 14 ops. All units compute in parallel and one case-mux picks the result. Outputs: `y`, `zero`, and cmp flags `flag_e` and `flag_gt`. Contains:
  - **cs_adder32**: 32-bit carry-select adder (four 8-bit blocks).
  - **addsub_slt_cs**: the one shared adder used for ADD, SUB, SLT and cmp flags.
  - **barrel_shifter**: 5-stage log shifter for LSL/LSR/ASR.
  - MUL uses `*` (the tool maps it to a multiplier). DIV/MOD use `/` and `%`. Divide-by-zero gives quotient `0xFFFFFFFF` and remainder `a`.
- **div_iterative.v**: 32-cycle restoring divider (start/busy/done). It is tested on its own and **not wired into the core** (that needs stall logic).
- **alu_baseline.v**: comparison design with separate ripple adders for ADD, SUB and SLT.
- **simplerisc_top.v, control_unit.v, regfile.v, imem/dmem, immu.v**: the single-cycle core. `cmp` sends SUB to the ALU and latches E/GT.

## Why these designs shorten the critical path
- **Ripple carry**: the carry passes through all 32 bits one after another, so delay grows with N.
- **Carry-select**: each upper 8-bit block computes two sums at once, one for carry-in 0 and one for carry-in 1. When the real carry arrives, a mux picks one. Delay ≈ one 8-bit add plus 3 muxes. Cost: the upper blocks are built twice, so it uses more area.
- **Barrel shifter**: stage k shifts by 2^k when bit k of `shamt` is 1. That is always 5 mux levels (log2 32) for any shift amount. ASR fills with `a[31]`.
- **Measured** (Yosys, generic gates, ADD/SUB/SLT only): logic depth 53 vs 68 for the ripple baseline (22% lower). Cells 774 vs 800 (about the same). See results/SUMMARY.md.

## How SUB and SLT reuse the adder
- SUB: `a - b = a + ~b + 1`. XOR `b` with the sub signal, and feed 1 as carry-in.
- Overflow `V`: both operands (after inverting b) have the same sign, but the sum has a different sign.
- SLT: `a < b` (signed) = `N xor V`, where N = sign bit of a-b. Using N alone is wrong when the subtraction overflows, e.g. INT_MIN < INT_MAX.
- cmp: E = (a-b == 0). GT = not(N xor V) and not E.

## How the tests work
- **tb_alu.v**: a behavioral reference model (`+ - << >>> / %`). 31 directed edge cases (0, 1, -1, INT_MAX, INT_MIN, overflow, shift by 0/31, div by 0) and 500 random vectors. It checks y, the zero flag, and E/GT. Prints `ALU PASS 531/531`. With `-DBASELINE` the same testbench checks the baseline.
- **tb_div_iterative.v**: 8 directed cases (signs, /0, INT_MIN/-1) and 100 random. Prints `DIVIDER PASS 108/108`.
- **tb_simplerisc.v**: runs `program.asm` (11 groups, 17 checks). It counts executed `beq` checks and executed fail-increments. Prints `CORE PASS 11/11`, and reports a failure if the program never ran.
- Mutation tests (deliberately breaking SLT or ASR) make the tests fail, so they catch real bugs.

## Likely questions
1. **Blocking vs non-blocking?** `=` updates immediately, in order. Use it in combinational `always @(*)`. `<=` updates at the end of the time step. Use it in clocked blocks so flip-flops all sample at the same time, with no race.
2. **How do latches get inferred?** A combinational block that does not assign an output on every path (missing `default` or `else`). My ALU's case has a `default`, so there is no latch.
3. **Ripple vs carry-select vs carry-lookahead?** Ripple: O(N) delay, smallest area. Carry-select: about O(N/k + k), duplicates blocks. CLA (or prefix adders like Kogge-Stone and Brent-Kung): computes generate/propagate in a tree, O(log N) delay, more wiring.
4. **How do you detect overflow?** Signed: the inputs have the same sign and the result has a different sign (or carry into MSB xor carry out). Unsigned: the carry-out.
5. **What makes code synthesizable?** No `#delays`, no `initial` for logic, no unbounded loops, full sensitivity lists (`@(*)`), and no file I/O. (`$readmemh` in imem is for simulation/ROM init only.)
6. **What sets the single-cycle clock period?** The slowest instruction path: PC → imem → regfile → ALU → dmem → writeback. Here it is the combinational divider (Yosys depth about 1000 vs about 50 for add), so a real design would make DIV multi-cycle (that is what div_iterative is for) or pipeline the core.
7. **Why one shared adder?** Less area than three adders, and one well-optimized critical path. SUB, SLT and cmp all come from the same `a - b`.
8. **Why is the barrel shifter log-depth?** 32 possible shift amounts are decoded as 5 binary stages, so depth is log2(32)=5 muxes. A naive 32:1 mux per bit also works but has much higher fan-in and area.
