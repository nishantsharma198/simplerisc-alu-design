`timescale 1ns/1ps
//=============================================================================
// div_iterative
//   32-cycle restoring shift-subtract divider producing both the truncated
//   signed quotient and remainder ($signed(a)/$signed(b) and
//   $signed(a)%$signed(b) semantics -- matches the combinational ALU's
//   DIV/MOD so it is a drop-in functional replacement).
//
//   Why this exists: gate-level synthesis of the combinational `a/b` and
//   `a%b` operators used in alu.v showed a critical path around 20x longer
//   than every other ALU operation (see the design report) -- long enough
//   that DIV/MOD alone would cap the whole core well under 250 MHz. Each
//   iteration here does exactly one 32-bit subtract-and-compare, which is
//   roughly the same depth as the shared adder in alu.v, so this unit's
//   per-cycle logic meets the 250 MHz target with room to spare; the cost
//   is that a divide now takes 32 cycles of latency instead of 1.
//
//   This module is verified stand-alone (tb/tb_div_iterative.v) but is NOT
//   wired into simplerisc_top.v: doing so needs the core to support
//   multi-cycle instructions (stall PC / freeze writeback while busy),
//   which is a control-path change outside this ALU-design assignment's
//   scope. It is included as the concrete fix for future integration.
//=============================================================================
module div_iterative(
    input  wire        clk,
    input  wire        rstn,
    input  wire        start,      // pulse for 1 cycle to begin a divide
    input  wire [31:0] a,          // dividend
    input  wire [31:0] b,          // divisor
    output reg  [31:0] quotient,
    output reg  [31:0] remainder,
    output reg          busy,
    output reg          done       // pulses for 1 cycle when result is valid
);
    reg [31:0] a_mag, b_mag;
    reg        q_neg, r_neg;
    reg [5:0]  count;

    reg [31:0] rem_acc;
    reg [31:0] quo_acc;
    reg [31:0] div_reg;

    localparam IDLE = 2'd0, RUN = 2'd1, FINISH = 2'd2;
    reg [1:0] state;

    wire [31:0] a_abs = a[31] ? (~a + 32'd1) : a;
    wire [31:0] b_abs = b[31] ? (~b + 32'd1) : b;

    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            state <= IDLE; busy <= 1'b0; done <= 1'b0;
            quotient <= 32'd0; remainder <= 32'd0;
        end else begin
            done <= 1'b0;
            case (state)
                IDLE: begin
                    if (start) begin
                        if (b == 32'd0) begin
                            // match the combinational ALU's div/mod-by-zero convention
                            quotient  <= 32'hFFFFFFFF;
                            remainder <= a;
                            done      <= 1'b1;
                            busy      <= 1'b0;
                        end else begin
                            a_mag   <= a_abs;
                            b_mag   <= b_abs;
                            q_neg   <= a[31] ^ b[31];
                            r_neg   <= a[31];
                            rem_acc <= 32'd0;
                            quo_acc <= 32'd0;
                            div_reg <= a_abs;
                            count   <= 6'd0;
                            busy    <= 1'b1;
                            state   <= RUN;
                        end
                    end
                end

                RUN: begin
                    // one restoring-division bit per cycle
                    begin : step
                        reg [32:0] shifted_rem;
                        reg [31:0] next_rem;
                        reg        qbit;
                        shifted_rem = {rem_acc, div_reg[31]}; // 33 bits: old remainder shifted left, new dividend bit in
                        if (shifted_rem >= {1'b0, b_mag}) begin
                            next_rem = shifted_rem - {1'b0, b_mag};
                            qbit = 1'b1;
                        end else begin
                            next_rem = shifted_rem[31:0];
                            qbit = 1'b0;
                        end
                        rem_acc <= next_rem;
                        quo_acc <= {quo_acc[30:0], qbit};
                        div_reg <= {div_reg[30:0], 1'b0};
                    end
                    if (count == 6'd31) state <= FINISH;
                    count <= count + 6'd1;
                end

                FINISH: begin
                    quotient  <= q_neg ? (~quo_acc + 32'd1) : quo_acc;
                    remainder <= r_neg ? (~rem_acc + 32'd1) : rem_acc;
                    busy      <= 1'b0;
                    done      <= 1'b1;
                    state     <= IDLE;
                end

                default: state <= IDLE;
            endcase
        end
    end
endmodule
