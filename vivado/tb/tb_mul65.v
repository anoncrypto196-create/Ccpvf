`timescale 1ns/1ps
// Stand-alone test of the multiplication: mul65_groups (in fxp_butterfly_k.v)
module tb_mul65;
    reg clk = 0;
    always #5 clk = ~clk;

    reg  signed [64:0] a, b;
    wire signed [37:0] g0, g1, g2, g3, g4, g5, g6;

    mul65_groups dut (clk, a, b, g0, g1, g2, g3, g4, g5, g6);

    // recomposition: sum of g_k * 2^(16k), on 130 signed bits
    wire signed [129:0] e0 = g0, e1 = g1, e2 = g2, e3 = g3, e4 = g4, e5 = g5, e6 = g6;
    wire signed [129:0] res = e0 + (e1 <<< 16) + (e2 <<< 32) + (e3 <<< 48)
                            + (e4 <<< 64) + (e5 <<< 80) + (e6 <<< 96);

    reg signed [129:0] ref_p;
    integer i, errors = 0, total = 0;

    task check(input signed [64:0] x, input signed [64:0] y);
        begin
            @(negedge clk); a = x; b = y; ref_p = x * y;
            repeat (2) @(posedge clk);   // latency: 2 cycles
            #1;
            total = total + 1;
            if (res !== ref_p) begin
                errors = errors + 1;
                $display("ERROR a=%0d b=%0d got=%0d expected=%0d", x, y, res, ref_p);
            end
        end
    endtask

    reg signed [64:0] MAXV, MINV;

    initial begin
        MAXV = {1'b0, {64{1'b1}}};
        MINV = {1'b1, 64'b0};
        check(3, 5);
        check(-7, 9);
        check(0, MAXV);
        check(-1, -1);
        check(MAXV, MAXV);
        check(MINV, MINV);
        check(MINV, MAXV);
        for (i = 0; i < 1000; i = i + 1)
            check({$random, $random, $random}, {$random, $random, $random});
        if (errors == 0) $display("OK: %0d correct multiplications", total);
        else             $display("FAIL: %0d errors out of %0d", errors, total);
        $finish;
    end
endmodule
