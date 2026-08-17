`timescale 1ns/1ps
`include "decode.vh"

// Simple synchronous data memory (1024 x 32-bit words).
module dmem(
    input  wire        clk,
    input  wire        re,
    input  wire        we,
    input  wire [31:0] addr,
    input  wire [31:0] wdata,
    output wire [31:0] rdata
);
    reg [31:0] ram [0:1023];
    wire [9:0] idx = addr[11:2];

    // Combinational read: required for a single-cycle datapath, where a
    // load's result must reach the writeback mux in the same cycle the
    // load instruction executes (mirrors imem.v's combinational read).
    assign rdata = ram[idx];

    always @(posedge clk) begin
        if (we) ram[idx] <= wdata;
    end
endmodule
