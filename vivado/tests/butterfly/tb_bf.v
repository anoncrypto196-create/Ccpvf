`timescale 1ns/1ps
// Stand-alone test of fxp_butterfly_ki (forward, inverse, combination)
module tb_bf;
    reg clk = 0; always #5 clk = ~clk;
    reg rst_n = 0, in_valid = 0, inv = 0, cmb = 0;
    reg signed [63:0] ar, ai, br, bi, wr, wi;
    wire ov, ovf;
    wire signed [63:0] xr, xi, yr, yi;

    fxp_butterfly_ki dut (.clk(clk), .rst_n(rst_n), .clr_ovf(1'b0), .in_valid(in_valid), .inv(inv), .cmb(cmb),
        .a_re(ar), .a_im(ai), .b_re(br), .b_im(bi), .w_re(wr), .w_im(wi),
        .out_valid(ov), .x_re(xr), .x_im(xi), .y_re(yr), .y_im(yi), .ovf(ovf));

    reg [639:0] vec [0:599];
    integer mode, i, n_out, errors, total = 0;

    initial begin
        $readmemh("bf_vec.hex", vec);
        for (mode = 0; mode < 3; mode = mode + 1) begin
            @(negedge clk); rst_n = 0; in_valid = 0; inv = (mode == 1); cmb = (mode == 2);
            repeat (4) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
            n_out = 0; errors = 0;
            for (i = 0; i < 230; i = i + 1) begin
                if (i < 200) begin {ar, ai, br, bi, wr, wi} = vec[200*mode + i][639:256]; in_valid = 1; end
                else in_valid = 0;
                @(negedge clk);
                if (ov === 1'b1) begin
                    if ({xr, xi, yr, yi} !== vec[200*mode + n_out][255:0]) begin
                        errors = errors + 1;
                        if (errors <= 3) $display("ERROR mode %0d vector %0d\n  got      %h\n  expected %h",
                                                  mode, n_out, {xr, xi, yr, yi}, vec[200*mode + n_out][255:0]);
                    end
                    n_out = n_out + 1;
                end
            end
            $display("MODE %0d: %0d outputs, %0d errors, ovf=%b", mode, n_out, errors, ovf);
            total = total + errors + (n_out != 200);
        end
        if (total == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
