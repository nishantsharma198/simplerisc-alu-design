`timescale 1ns/1ps
module tb_simplerisc;
    reg clk=0, rstn=0;
    simplerisc_top dut(.clk(clk), .rstn(rstn));

    always #5 clk = ~clk;

    integer i;
    initial begin
        $dumpfile("wave.vcd");
        $dumpvars(0, tb_simplerisc);

        rstn=0; repeat(5) @(posedge clk); rstn=1;

        repeat(400) @(posedge clk);

        $display("==== Final register file ====");
        for (i=0; i<16; i=i+1)
            $display("r%0d = %h (%0d)", i, dut.U_RF.rf[i], $signed(dut.U_RF.rf[i]));

        $display("==== Data memory[0] (load/store round-trip proof) ====");
        $display("dmem[0] = %h", dut.U_DMEM.ram[0]);

        $display("======================================================");
        if (dut.U_RF.rf[13] == 32'd0)
            $display("SELF-CHECK RESULT: ALL PROGRAM TESTS PASSED (r13 fail-count = 0)");
        else
            $display("SELF-CHECK RESULT: %0d TEST(S) FAILED (r13 fail-count = %0d)", dut.U_RF.rf[13], dut.U_RF.rf[13]);
        $display("======================================================");
        $finish;
    end
endmodule
