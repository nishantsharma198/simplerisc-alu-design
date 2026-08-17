`timescale 1ns/1ps
`include "decode.vh"

module imem(
    input  wire [31:2] addr,
    output wire [31:0] instr
);
    reg [31:0] rom [0:1023];
    initial begin
        $readmemh("program.hex", rom);
    end
    assign instr = rom[addr[11:2]];
endmodule
