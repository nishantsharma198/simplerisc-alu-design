`timescale 1ns/1ps
//=============================================================================
// Full-core testbench. program.asm has 11 test groups (17 individual checks).
// Each check is "cmp ...; beq tN_ok; add r13, r13, #1". The testbench:
//   * counts every executed BEQ  -> number of checks actually run
//   * counts every executed "add r13, r13, #1" -> failed checks
//   * maps checks to their test group (group sizes from program.asm)
// A group passes only if all its checks ran and none failed. If program.hex
// is missing or the program stops early, the run is reported as FAIL
// (the old version passed vacuously because r13 starts at 0).
//=============================================================================
module tb_simplerisc;
    reg clk=0, rstn=0;
    simplerisc_top dut(.clk(clk), .rstn(rstn));
    always #5 clk = ~clk;

    localparam NGROUPS = 11, NCHECKS = 17;
    // checks per group, in program order (Test 1 .. Test 11 in program.asm)
    integer gsize [0:NGROUPS-1];
    integer gfail [0:NGROUPS-1];
    integer checks_run = 0, fails = 0, g = 0, in_g = 0, groups_pass = 0, i;

    wire [31:0] ins = dut.instr;
    wire is_beq_ins  = (ins[31:27] == 5'b10000);
    wire is_fail_ins = (ins[31:27] == 5'b00000) && ins[26] && (ins[25:22] == 4'd13)
                       && (ins[21:18] == 4'd13) && (ins[17:0] == 18'd1);

    initial begin
        gsize[0]=1; gsize[1]=1; gsize[2]=1; gsize[3]=2; gsize[4]=3; gsize[5]=3;
        gsize[6]=1; gsize[7]=1; gsize[8]=1; gsize[9]=1; gsize[10]=2;
        for (i=0;i<NGROUPS;i=i+1) gfail[i]=0;
    end

    // sample each instruction once per cycle, just before it retires
    always @(negedge clk) if (rstn && checks_run <= NCHECKS) begin
        if (is_fail_ins && g < NGROUPS) begin fails = fails + 1; gfail[g] = gfail[g] + 1; end
        if (is_beq_ins) begin
            // a fail-add belongs to the check whose beq ran just before it,
            // so advance the group counter when a new check starts
            if (checks_run > 0) begin
                in_g = in_g + 1;
                if (in_g == gsize[g]) begin g = g + 1; in_g = 0; end
            end
            checks_run = checks_run + 1;
        end
    end

    initial begin
        $dumpfile("wave.vcd");
        $dumpvars(0, tb_simplerisc);
        rstn=0; repeat(5) @(posedge clk); rstn=1;
        repeat(400) @(posedge clk);

        if (checks_run != NCHECKS)
            $display("WARNING: expected %0d checks to run, saw %0d (program.hex missing or program stopped early)",
                     NCHECKS, checks_run);
        // groups that never ran count as failed
        for (i=0;i<NGROUPS;i=i+1) begin
            if (gfail[i]==0 && (i < g || (i == g && in_g == gsize[i]-1 && checks_run == NCHECKS)))
                groups_pass = groups_pass + 1;
            else
                $display("FAIL  test group %0d", i+1);
        end
        $display("r13 (program's own fail counter) = %0d", dut.U_RF.rf[13]);
        $display("dmem[0] = %h (load/store round trip)", dut.U_DMEM.ram[0]);
        $display("CORE CHECKS PASS %0d/%0d", (checks_run==NCHECKS) ? NCHECKS - fails : checks_run - fails, NCHECKS);
        $display("CORE PASS %0d/%0d", groups_pass, NGROUPS);
        $finish;
    end
endmodule
