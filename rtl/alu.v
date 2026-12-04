`timescale 1ns/1ps
`include "decode.vh"

//=============================================================================
// barrel_shifter
//   Logarithmic (5-stage) shifter used for SLL / SRL / SRA.
//   Each stage is a 32-bit 2:1 mux controlled by one bit of the shift amount,
//   giving a fixed logic depth of 5 mux levels regardless of shift amount
//   (O(log2 N) delay vs. O(N) for a naive shift-register style shifter).
//=============================================================================
module barrel_shifter(
    input  wire [31:0] din,
    input  wire [4:0]  shamt,
    input  wire        left,   // 1 = shift left, 0 = shift right
    input  wire        arith,  // 1 = arithmetic (sign-extending) right shift
    output wire [31:0] dout
);
    wire fill_bit = arith & din[31] & ~left;

    wire [31:0] s0 = shamt[4] ? (left ? {din[15:0], 16'b0}
                                       : {{16{fill_bit}}, din[31:16]})
                               : din;

    wire [31:0] s1 = shamt[3] ? (left ? {s0[23:0], 8'b0}
                                       : {{8{fill_bit}}, s0[31:8]})
                               : s0;

    wire [31:0] s2 = shamt[2] ? (left ? {s1[27:0], 4'b0}
                                       : {{4{fill_bit}}, s1[31:4]})
                               : s1;

    wire [31:0] s3 = shamt[1] ? (left ? {s2[29:0], 2'b0}
                                       : {{2{fill_bit}}, s2[31:2]})
                               : s2;

    wire [31:0] s4 = shamt[0] ? (left ? {s3[30:0], 1'b0}
                                       : {{1{fill_bit}}, s3[31:1]})
                               : s3;

    assign dout = s4;
endmodule


//=============================================================================
// cs_adder32
//   32-bit carry-select adder/subtractor.
//   The 32-bit sum is split into four 8-bit blocks. Block 0 (bits [7:0]) is
//   computed once (its carry-in is the real cin). Blocks 1-3 are each
//   computed TWICE in parallel -- once assuming a carry-in of 0 and once
//   assuming a carry-in of 1 -- and the correct half is selected with a
//   single mux once the true carry-out of the previous block resolves.
//   This removes the 32-bit-long ripple-carry chain from the critical path:
//   the delay becomes (one 8-bit add) + (3 mux levels) instead of a full
//   32-bit ripple, which is the classic technique for closing timing on a
//   wide adder at high frequency.
//=============================================================================
module cs_adder32(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire        sub,       // 1 = compute a - b
    output wire [31:0] sum,
    output wire         cout,
    output wire         overflow  // signed overflow of (a +/- b)
);
    wire [31:0] b_eff = {32{sub}} ^ b;   // b, or its bitwise complement for subtraction
    wire        cin0  = sub;             // +1 via carry-in completes two's complement

    // ---- Block 0 : bits [7:0], carry-in known (cin0) ----
    wire [7:0] sum0;
    wire       c0;
    assign {c0, sum0} = a[7:0] + b_eff[7:0] + cin0;

    // ---- Block 1 : bits [15:8], speculate both carries ----
    wire [7:0] sum1_0, sum1_1;
    wire       c1_0,   c1_1;
    assign {c1_0, sum1_0} = a[15:8] + b_eff[15:8] + 1'b0;
    assign {c1_1, sum1_1} = a[15:8] + b_eff[15:8] + 1'b1;
    wire [7:0] sum1 = c0 ? sum1_1 : sum1_0;
    wire       c1   = c0 ? c1_1   : c1_0;

    // ---- Block 2 : bits [23:16] ----
    wire [7:0] sum2_0, sum2_1;
    wire       c2_0,   c2_1;
    assign {c2_0, sum2_0} = a[23:16] + b_eff[23:16] + 1'b0;
    assign {c2_1, sum2_1} = a[23:16] + b_eff[23:16] + 1'b1;
    wire [7:0] sum2 = c1 ? sum2_1 : sum2_0;
    wire       c2   = c1 ? c2_1   : c2_0;

    // ---- Block 3 : bits [31:24] ----
    wire [7:0] sum3_0, sum3_1;
    wire       c3_0,   c3_1;
    assign {c3_0, sum3_0} = a[31:24] + b_eff[31:24] + 1'b0;
    assign {c3_1, sum3_1} = a[31:24] + b_eff[31:24] + 1'b1;
    wire [7:0] sum3 = c2 ? sum3_1 : sum3_0;
    wire       c3   = c2 ? c3_1   : c3_0;

    assign sum  = {sum3, sum2, sum1, sum0};
    assign cout = c3;
    // Signed overflow: operands share a sign that differs from the result's sign.
    assign overflow = (a[31] == b_eff[31]) && (sum[31] != a[31]);
endmodule


//=============================================================================
// addsub_slt_cs
//   The shared ADD / SUB / SLT datapath: ONE carry-select adder serves all
//   three ops. SUB = a + ~b + 1. SLT = N xor V of (a - b). It also gives the
//   cmp flags: E = (a - b == 0), GT = signed(a) > signed(b) = ~(N^V) & ~E.
//   This is the exact block synthesized in synth/ for the area/depth numbers.
//   mode: 2'd0 = ADD, 2'd1 = SUB, 2'd2 = SLT (2'd3 also subtracts).
//=============================================================================
module addsub_slt_cs(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [1:0]  mode,
    output wire [31:0] y,
    output wire        flag_e,
    output wire        flag_gt
);
    wire        do_sub = |mode;           // SUB and SLT both compute a - b
    wire [31:0] sum;
    wire        cout, ovf;
    cs_adder32 U_CSA(.a(a), .b(b), .sub(do_sub), .sum(sum), .cout(cout), .overflow(ovf));

    wire lt = sum[31] ^ ovf;              // signed a < b  (N xor V)
    assign flag_e  = ~|sum;               // meaningful when do_sub = 1
    assign flag_gt = ~lt & ~flag_e;
    assign y = mode[1] ? {31'd0, lt} : sum;
endmodule


//=============================================================================
// alu
//   All operands for every operation are computed in parallel from shared
//   sub-blocks (one adder/subtractor, one shifter) and the final result is
//   chosen by a single one-hot mux on `op`. This keeps the critical path to
//   (operand generation) + (one N:1 mux) instead of a long op-dependent
//   chain, and lets independent operations (e.g. AND and SLL) be selected
//   with equal, minimal delay.
//=============================================================================
module alu(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  op,
    output reg  [31:0] y,
    output wire         zero,
    output wire         flag_e,   // cmp: a == b   (valid when op = SUB)
    output wire         flag_gt   // cmp: signed a > b (valid when op = SUB)
);
    // ---------------- shared adder/subtractor ----------------
    // ONE carry-select adder for ADD, SUB, SLT and the cmp flags.
    wire [1:0]  as_mode = (op == `ALU_SLT) ? 2'd2 :
                          (op == `ALU_SUB) ? 2'd1 : 2'd0;
    wire [31:0] add_sub_slt;
    addsub_slt_cs U_ADDSUB(.a(a), .b(b), .mode(as_mode),
                           .y(add_sub_slt), .flag_e(flag_e), .flag_gt(flag_gt));

    // ---------------- shared barrel shifter ----------------
    wire        shift_left  = (op == `ALU_SLL);
    wire        shift_arith = (op == `ALU_SRA);
    wire [31:0] shift_result;

    barrel_shifter U_SHIFT (
        .din(a), .shamt(b[4:0]),
        .left(shift_left), .arith(shift_arith),
        .dout(shift_result)
    );

    // ---------------- logic ops (trivially fast, run in parallel) --------
    wire [31:0] and_result = a & b;
    wire [31:0] or_result  = a | b;
    wire [31:0] xor_result = a ^ b;
    wire [31:0] not_result = ~b;

    // ---------------- MUL / DIV / MOD ----------------
    // Left as behavioral operators on purpose: on both ASIC and FPGA flows
    // the synthesis tool maps '*' to a dedicated hardware multiplier macro
    // (DSP48 block / Booth-encoded multiplier cell) that already implements
    // fast partial-product reduction internally -- hand-rolling one in RTL
    // typically only makes QoR worse. See the design report for the
    // discussion of MUL/DIV/MOD as the actual 250 MHz risk (division in
    // particular) and the proposed multi-cycle divider used for that path.
    wire [31:0] mul_result = a * b;   // low 32 bits identical for signed/unsigned
    // NOTE: $signed(a)/$signed(b) must NOT be written directly inside a
    // ternary next to an unsigned literal (e.g. 32'hFFFFFFFF) -- Verilog's
    // context-determined signedness rules silently re-evaluate such a
    // division as UNSIGNED in that context, contradicting the spec's
    // "signed division" requirement. The signed divide/mod are isolated
    // into their own wires below so the $signed() casts actually apply.
    wire signed [31:0] sdiv = $signed(a) / $signed(b);
    wire signed [31:0] smod = $signed(a) % $signed(b);
    wire [31:0] div_result = (b != 32'd0) ? sdiv : 32'hFFFFFFFF;
    wire [31:0] mod_result = (b != 32'd0) ? smod : a;

    // ---------------- final result mux ----------------
    always @(*) begin
        case (op)
            `ALU_ADD:  y = add_sub_slt;
            `ALU_SUB:  y = add_sub_slt;
            `ALU_AND:  y = and_result;
            `ALU_OR :  y = or_result;
            `ALU_XOR:  y = xor_result;
            `ALU_SLT:  y = add_sub_slt;
            `ALU_SLL:  y = shift_result;
            `ALU_SRL:  y = shift_result;
            `ALU_SRA:  y = shift_result;
            `ALU_PASS: y = b;
            `ALU_NOT:  y = not_result;
            `ALU_MUL:  y = mul_result;
            `ALU_DIV:  y = div_result;
            `ALU_MOD:  y = mod_result;
            default:   y = 32'd0;
        endcase
    end

    assign zero = ~|y;
endmodule
