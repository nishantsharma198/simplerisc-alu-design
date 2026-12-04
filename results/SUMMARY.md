# Results summary: resume claims vs measured values

Every number below comes from `make test` and `make synth`. They were run on
2026-12-04 with Icarus Verilog 12.0 and Yosys 0.71. Raw logs are in `results/`.

| # | Resume claim | Measured | Verdict |
|---|---|---|---|
| 1 | 14-operation synthesizable ALU, integrated into single-cycle core | 14 ALU opcodes: ADD SUB AND OR XOR SLT LSL LSR ASR MOV NOT MUL DIV MOD. `cmp` uses the SUB opcode and takes E/GT from the shared adder. The ALU drives the core's datapath and flags. | **Holds.** Note: `cmp` is not its own ALU opcode. XOR is the 14th. |
| 2 | Shared carry-select adder + log-depth barrel shifter | `cs_adder32`: four 8-bit blocks, upper three computed for cin=0 and cin=1, then muxed. One instance serves ADD/SUB/SLT/cmp. `barrel_shifter`: 5 mux stages (16, 8, 4, 2, 1). | **Holds.** |
| 3a | 12% fewer cells, ADD/SUB/SLT datapath | New 774 cells vs ripple baseline 800 → **3.3% fewer**. Vs behavioral `a+b / a-b / <` placeholder (561 cells) the new design is **38% larger**. | **Does not hold as stated.** |
| 3b | 24% lower critical-path depth | New depth 53 vs ripple baseline 68 → **22% lower**. Vs behavioral placeholder (67) → **21% lower**. | **Close (22%, not 24%).** |
| 4a | 531/531 ALU tests | `ALU PASS 531/531` (31 directed + 500 random; value, zero flag, and cmp E/GT flags checked). The baseline ALU also gets 531/531. | **Holds.** |
| 4b | 108/108 divider tests | `DIVIDER PASS 108/108` (8 directed + 100 random) on `rtl/div_iterative.v`. | **Holds, with a caveat.** The divider is a stand-alone 32-cycle unit. The ALU/core does div/mod with Verilog `/` and `%`. The divider is **not wired into the core** because that needs stall logic. |
| 4c | 11/11 full-core tests | `CORE PASS 11/11` test groups (`17/17` individual checks) from `program.asm`. | **Holds.** |

## Where the old 12% / 24% came from
`synthesis_logs/` (older, Yosys 0.33) compares `cs_adder32` **alone** (659 cells, depth 51)
against an "orig_addsub" probe (749 cells, depth 67). That gives 12% and 24%. But the probe's
source file is not in this repo, so it cannot be reproduced. Also, the adder alone leaves out
the SLT logic and result mux that the baseline includes, so the comparison is not fair. The
apples-to-apples numbers in this table come from the same module boundary on both sides
(`addsub_slt_cs` vs `addsub_slt_base`).

## Why the area saving is small
Yosys merges the baseline's SUB and SLT ripple chains because they have identical inputs.
So "three adders" becomes about two after optimization. The carry-select adder also
duplicates its upper three blocks, which costs area. Carry-select trades area for speed,
so a large cell reduction is not expected.

## Verification is not vacuous (checked)
- If `program.hex` is missing, the core testbench prints `CORE PASS 0/11` (the old testbench reported a pass).
- Mutation: dropping V from SLT (`lt = N`) gives `ALU PASS 522/531`.
- Mutation: ASR filling with 0 gives `ALU PASS 512/531` and `CORE PASS 10/11`.

## Suggested interview wording
"Shared carry-select ADD/SUB/SLT datapath cut logic depth by about 22% versus a ripple-carry
baseline in Yosys generic-gate synthesis. Area was roughly the same (about 3% fewer cells).
Carry-select trades area for speed."
