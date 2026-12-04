`timescale 1ns/1ps
`include "decode.vh"
//=============================================================================
// alu_baseline -- the "placeholder" style ALU, kept only for comparison.
//   ADD, SUB and SLT each have their OWN 32-bit ripple-carry chain
//   (three adders instead of one shared adder). Same ports and opcodes as
//   rtl/alu.v so the same testbench checks both.
//=============================================================================

// 32-bit ripple-carry adder: carry goes through all 32 full adders in series.
module ripple_adder32(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire        cin,
    output wire [31:0] sum,
    output wire        cout
);
    wire [32:0] c;
    assign c[0] = cin;
    genvar i;
    generate
        for (i = 0; i < 32; i = i + 1) begin : fa
            assign sum[i]   = a[i] ^ b[i] ^ c[i];
            assign c[i+1]   = (a[i] & b[i]) | (c[i] & (a[i] ^ b[i]));
        end
    endgenerate
    assign cout = c[32];
endmodule

// Baseline ADD / SUB / SLT datapath: three separate ripple adders.
module addsub_slt_base(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [1:0]  mode,      // 0 = ADD, 1 = SUB, 2/3 = SLT
    output wire [31:0] y,
    output wire        flag_e,
    output wire        flag_gt
);
    wire [31:0] add_s, sub_s, slt_s;
    wire        add_c, sub_c, slt_c;
    ripple_adder32 U_ADD(.a(a), .b(b),  .cin(1'b0), .sum(add_s), .cout(add_c));
    ripple_adder32 U_SUB(.a(a), .b(~b), .cin(1'b1), .sum(sub_s), .cout(sub_c));
    ripple_adder32 U_SLT(.a(a), .b(~b), .cin(1'b1), .sum(slt_s), .cout(slt_c));
    wire slt_ovf = (a[31] != b[31]) && (slt_s[31] != a[31]);
    wire lt      = slt_s[31] ^ slt_ovf;
    assign flag_e  = ~|sub_s;
    assign flag_gt = ~lt & ~flag_e;
    assign y = mode[1] ? {31'd0, lt} : (mode[0] ? sub_s : add_s);
endmodule

module alu_baseline(
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  op,
    output reg  [31:0] y,
    output wire        zero,
    output wire        flag_e,
    output wire        flag_gt
);
    wire [1:0]  as_mode = (op == `ALU_SLT) ? 2'd2 : (op == `ALU_SUB) ? 2'd1 : 2'd0;
    wire [31:0] as_y;
    addsub_slt_base U_AS(.a(a), .b(b), .mode(as_mode), .y(as_y), .flag_e(flag_e), .flag_gt(flag_gt));

    wire signed [31:0] sdiv = $signed(a) / $signed(b);
    wire signed [31:0] smod = $signed(a) % $signed(b);

    always @(*) begin
        case (op)
            `ALU_ADD, `ALU_SUB, `ALU_SLT: y = as_y;
            `ALU_AND:  y = a & b;
            `ALU_OR :  y = a | b;
            `ALU_XOR:  y = a ^ b;
            `ALU_SLL:  y = a << b[4:0];
            `ALU_SRL:  y = a >> b[4:0];
            `ALU_SRA:  y = $signed(a) >>> b[4:0];
            `ALU_PASS: y = b;
            `ALU_NOT:  y = ~b;
            `ALU_MUL:  y = a * b;
            `ALU_DIV:  y = (b != 32'd0) ? sdiv : 32'hFFFFFFFF;
            `ALU_MOD:  y = (b != 32'd0) ? smod : a;
            default:   y = 32'd0;
        endcase
    end
    assign zero = ~|y;
endmodule
