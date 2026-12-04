`timescale 1ns/1ps
`include "decode.vh"

module tb_alu;
    reg  [31:0] a, b;
    reg  [3:0]  op;
    wire [31:0] y;
    wire        zero, flag_e, flag_gt;

    integer errors = 0;   // number of failing vectors
    reg     verbose;
    integer checks = 0;   // number of vectors run

    // Same testbench checks the new ALU (default) or the baseline (-DBASELINE).
`ifdef BASELINE
    alu_baseline DUT (.a(a), .b(b), .op(op), .y(y), .zero(zero), .flag_e(flag_e), .flag_gt(flag_gt));
`else
    alu          DUT (.a(a), .b(b), .op(op), .y(y), .zero(zero), .flag_e(flag_e), .flag_gt(flag_gt));
`endif

    // ---------------- reference (behavioral) model ----------------
    function [31:0] ref_model;
        input [31:0] ra, rb;
        input [3:0]  rop;
        reg signed [31:0] sdiv, smod;
        begin
            sdiv = $signed(ra) / $signed(rb);
            smod = $signed(ra) % $signed(rb);
            case (rop)
                `ALU_ADD:  ref_model = ra + rb;
                `ALU_SUB:  ref_model = ra - rb;
                `ALU_AND:  ref_model = ra & rb;
                `ALU_OR :  ref_model = ra | rb;
                `ALU_XOR:  ref_model = ra ^ rb;
                `ALU_SLT:  ref_model = ($signed(ra) < $signed(rb)) ? 32'd1 : 32'd0;
                `ALU_SLL:  ref_model = ra << rb[4:0];
                `ALU_SRL:  ref_model = ra >> rb[4:0];
                `ALU_SRA:  ref_model = $signed(ra) >>> rb[4:0];
                `ALU_PASS: ref_model = rb;
                `ALU_NOT:  ref_model = ~rb;
                `ALU_MUL:  ref_model = ra * rb;
                `ALU_DIV:  ref_model = (rb != 0) ? sdiv : 32'hFFFFFFFF;
                `ALU_MOD:  ref_model = (rb != 0) ? smod : ra;
                default:   ref_model = 32'd0;
            endcase
        end
    endfunction

    task check;
        input [3:0]  t_op;
        input [31:0] t_a, t_b;
        reg [31:0] expected;
        reg        ok;
        begin
            a = t_a; b = t_b; op = t_op;
            #1;
            expected = ref_model(t_a, t_b, t_op);
            checks = checks + 1;
            ok = 1'b1;
            if (y !== expected) begin
                ok = 1'b0;
                $display("FAIL  op=%0d a=%h b=%h  got=%h expected=%h", t_op, t_a, t_b, y, expected);
            end
            if ((y == 32'd0) !== zero) begin
                ok = 1'b0;
                $display("FAIL  zero flag wrong for op=%0d a=%h b=%h y=%h zero=%b", t_op, t_a, t_b, y, zero);
            end
            // cmp flags (E, GT) are produced by the shared adder whenever it subtracts
            if (t_op == `ALU_SUB &&
                (flag_e !== (t_a == t_b) || flag_gt !== ($signed(t_a) > $signed(t_b)))) begin
                ok = 1'b0;
                $display("FAIL  cmp flags wrong a=%h b=%h E=%b GT=%b", t_a, t_b, flag_e, flag_gt);
            end
            if (!ok) errors = errors + 1;
            else if (verbose) $display("PASS  op=%0d a=%h b=%h  y=%h", t_op, t_a, t_b, y);
        end
    endtask

    integer i;
    reg [31:0] ra, rb;
    reg [3:0]  rop;

    initial begin
        verbose = $test$plusargs("verbose");
        $display("==== ALU directed edge-case tests ====");

        // ADD
        check(`ALU_ADD, 32'd10, 32'd20);
        check(`ALU_ADD, 32'hFFFFFFFF, 32'd1);                 // wraps to 0
        check(`ALU_ADD, 32'h7FFFFFFF, 32'd1);                 // signed overflow (max_int + 1)

        // SUB
        check(`ALU_SUB, 32'd5, 32'd20);                       // negative result
        check(`ALU_SUB, 32'h80000000, 32'd1);                 // signed overflow (min_int - 1)
        check(`ALU_SUB, 32'd0, 32'd0);

        // AND / OR / XOR / NOT
        check(`ALU_AND, 32'hFF00FF00, 32'h0F0F0F0F);
        check(`ALU_OR,  32'hFF00FF00, 32'h0F0F0F0F);
        check(`ALU_XOR, 32'hAAAAAAAA, 32'h55555555);
        check(`ALU_NOT, 32'd0, 32'h0000FFFF);

        // SLT (signed)
        check(`ALU_SLT, 32'd5, 32'd10);                       // 5 < 10  -> 1
        check(`ALU_SLT, 32'd10, 32'd5);                       // 10 < 5  -> 0
        check(`ALU_SLT, 32'hFFFFFFFF, 32'd0);                 // -1 < 0  -> 1
        check(`ALU_SLT, 32'h80000000, 32'h7FFFFFFF);          // min < max, forces internal overflow path -> 1

        // Shifts
        check(`ALU_SLL, 32'h00000001, 32'd31);
        check(`ALU_SLL, 32'h0000FFFF, 32'd4);
        check(`ALU_SRL, 32'h80000000, 32'd31);
        check(`ALU_SRL, 32'hFFFFFFFF, 32'd4);
        check(`ALU_SRA, 32'h80000000, 32'd31);                // sign-extends to all 1s
        check(`ALU_SRA, 32'h80000000, 32'd4);
        check(`ALU_SLL, 32'hFFFFFFFF, 32'd0);                 // shift by 0 = passthrough

        // PASS / MOV
        check(`ALU_PASS, 32'hDEADBEEF, 32'h12345678);

        // MUL
        check(`ALU_MUL, 32'd6, 32'd7);
        check(`ALU_MUL, 32'hFFFFFFFF, 32'hFFFFFFFF);          // (-1)*(-1) = 1
        check(`ALU_MUL, 32'h80000000, 32'd2);                 // overflow wraps, low 32 bits still defined

        // DIV (signed, truncating toward zero) + div-by-zero
        check(`ALU_DIV, 32'd20, 32'd3);
        check(`ALU_DIV, 32'hFFFFFFEC, 32'd3);                 // -20 / 3 = -6 (truncation)
        check(`ALU_DIV, 32'd20, 32'd0);                       // div by zero -> 0xFFFFFFFF

        // MOD (signed) + mod-by-zero
        check(`ALU_MOD, 32'd20, 32'd3);
        check(`ALU_MOD, 32'hFFFFFFEC, 32'd3);                 // -20 % 3 = -2
        check(`ALU_MOD, 32'd20, 32'd0);                       // mod by zero -> a

        $display("==== ALU randomized regression (500 vectors) ====");
        for (i = 0; i < 500; i = i + 1) begin
            ra  = $random;
            rb  = $random;
            rop = $random % 14;   // covers all 14 defined opcodes (0000-1101)
            check(rop, ra, rb);
        end

        $display("==================================================");
        $display("ALU PASS %0d/%0d", checks - errors, checks);
        if (errors == 0) $display("RESULT: ALL TESTS PASSED");
        else              $display("RESULT: %0d TESTS FAILED", errors);
        $display("==================================================");
        $finish;
    end
endmodule
