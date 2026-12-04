`timescale 1ns/1ps
module tb_div_iterative;
    reg clk = 0, rstn = 0;
    reg start;
    reg [31:0] a, b;
    wire [31:0] quotient, remainder;
    wire busy, done;

    div_iterative DUT (
        .clk(clk), .rstn(rstn), .start(start),
        .a(a), .b(b),
        .quotient(quotient), .remainder(remainder),
        .busy(busy), .done(done)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    integer checks = 0;

    task run_case;
        input [31:0] ta, tb;
        reg [31:0] exp_q, exp_r;
        reg signed [31:0] sdiv, smod;
        reg        d;
        begin
            // NOTE: computing $signed(ta)/$signed(tb) directly inside a
            // ternary alongside an unsigned literal (32'hFFFFFFFF) makes
            // Verilog's context-determined signedness rules silently
            // re-evaluate the division as UNSIGNED (the unsigned literal
            // in the other branch contaminates the whole expression's
            // sign context). Isolating the signed divide/mod into their
            // own statements first avoids that trap.
            sdiv = $signed(ta) / $signed(tb);
            smod = $signed(ta) % $signed(tb);
            exp_q = (tb != 0) ? sdiv : 32'hFFFFFFFF;
            exp_r = (tb != 0) ? smod : ta;

            @(posedge clk); #1;
            a = ta; b = tb; start = 1'b1;
            @(posedge clk); #1;
            start = 1'b0;

            d = done;
            while (!d) begin
                @(posedge clk); #1;
                d = done;
            end

            checks = checks + 1;
            if (quotient !== exp_q || remainder !== exp_r) begin
                errors = errors + 1;
                $display("FAIL a=%h b=%h  got q=%h r=%h  expected q=%h r=%h",
                          ta, tb, quotient, remainder, exp_q, exp_r);
            end else begin
                if ($test$plusargs("verbose")) $display("PASS a=%h b=%h  q=%h r=%h", ta, tb, quotient, remainder);
            end
        end
    endtask

    integer i;
    reg [31:0] ra, rb;

    initial begin
        rstn = 0; start = 0; a = 0; b = 0;
        repeat(3) @(posedge clk);
        rstn = 1;

        $display("==== directed edge cases ====");
        run_case(32'd20, 32'd3);                 // 6 r 2
        run_case(32'hFFFFFFEC, 32'd3);            // -20 / 3 = -6 r -2
        run_case(32'd20, 32'hFFFFFFFD);            // 20 / -3 = -6 r 2
        run_case(32'hFFFFFFEC, 32'hFFFFFFFD);      // -20 / -3 = 6 r -2
        run_case(32'd20, 32'd0);                   // div by zero
        run_case(32'h80000000, 32'hFFFFFFFF);      // min_int / -1 (overflow case)
        run_case(32'd0, 32'd5);
        run_case(32'd1, 32'd1);

        $display("==== randomized regression (100 vectors) ====");
        for (i = 0; i < 100; i = i + 1) begin
            ra = $random;
            rb = $random;
            run_case(ra, rb);
        end

        $display("==================================================");
        $display("DIVIDER PASS %0d/%0d", checks - errors, checks);
        if (errors == 0) $display("RESULT: ALL TESTS PASSED");
        else              $display("RESULT: %0d TESTS FAILED", errors);
        $display("==================================================");
        $finish;
    end
endmodule
