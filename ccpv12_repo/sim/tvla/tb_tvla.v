// tb_tvla.v -- value-level first-order leakage test (zero-delay RTL simulation, NO glitches, NO noise) of the SHAKE-256 engines in block mode.
// Fixed seed (class 0) versus random seeds (class 1), interleaved; per cycle after b_go the testbench logs, for each run:
//   hw0 = HW of share 0 (or of the whole state for the unmasked engine), hw1 = HW of share 1, hd0/hd1 = Hamming distance of each between two cycles,
//   hx  = HW of the 'recombined' nodes (unmasked state node of the old engine; stv_h/nonce/rnd nodes of the new one).
// Compile with -DUNMASKED, -DOLD or -DNEW.  Output: one line per (run, cycle): run class cycle hw0 hw1 hd0 hd1 hx
`timescale 1ns/1ps
module tb_tvla #(parameter NRUN = 400);
    reg clk = 0, rst_n = 0; always #5 clk = ~clk;
    reg h_init = 0, in_valid = 0, h_fin = 0; reg [7:0] in_byte = 0; reg [15:0] ncoef = 0;
    wire in_ready, out_valid, h_done; wire [13:0] out_coef; wire [15:0] out_idx;
    reg [255:0] seed = 0, seed0 = 0, seed1 = 0; reg b_go = 0, b_prng = 0, b_end = 0; reg [7:0] b_dom = 0; reg [31:0] b_ctr = 0;
    wire b_rdy, rnd_valid, busy; wire [319:0] nonce_o; wire [31:0] b_ctr_o; wire [136:0] rnd; reg rnd_take = 0;
`ifdef UNMASKED
    sha3_unit dut (.clk(clk), .rst_n(rst_n), .h_init(h_init), .in_valid(in_valid), .in_byte(in_byte), .in_ready(in_ready), .h_fin(h_fin),
        .ncoef(ncoef), .out_valid(out_valid), .out_coef(out_coef), .out_idx(out_idx), .h_done(h_done), .seed(seed), .b_go(b_go),
`elsif OLD
    sha3_unit_m dut (.clk(clk), .rst_n(rst_n), .h_init(h_init), .in_valid(in_valid), .in_byte(in_byte), .in_ready(in_ready), .h_fin(h_fin),
        .ncoef(ncoef), .out_valid(out_valid), .out_coef(out_coef), .out_idx(out_idx), .h_done(h_done), .seed(seed), .b_go(b_go),
`else
    sha3_unit_m2 dut (.clk(clk), .rst_n(rst_n), .h_init(h_init), .in_valid(in_valid), .in_byte(in_byte), .in_ready(in_ready), .h_fin(h_fin),
        .ncoef(ncoef), .out_valid(out_valid), .out_coef(out_coef), .out_idx(out_idx), .h_done(h_done), .seed0(seed0), .seed1(seed1), .b_go(b_go),
`endif
        .b_dom(b_dom), .b_ctr(b_ctr), .b_prng(b_prng), .b_end(b_end), .b_rdy(b_rdy), .nonce_o(nonce_o), .b_ctr_o(b_ctr_o),
        .rnd_valid(rnd_valid), .rnd(rnd), .rnd_take(rnd_take), .busy(busy));
    reg [1599:0] p0, p1, c0, c1; integer run, cyc, hx, k2; reg [255:0] fixed_seed; integer fd; reg done;
    function integer pc(input [1599:0] v); integer k; begin pc = 0; for (k = 0; k < 1600; k = k + 1) pc = pc + v[k]; end endfunction
    function [255:0] r256(input dummy); begin r256 = {$urandom, $urandom, $urandom, $urandom, $urandom, $urandom, $urandom, $urandom}; end endfunction
    task probe; begin
`ifdef UNMASKED
        c0 = dut.st; c1 = 0; hx = pc(dut.st);
`elsif OLD
        c0 = dut.st0; c1 = dut.st1; hx = pc(dut.st0 ^ dut.st1);
`else
        c0 = dut.st0; c1 = dut.st1; hx = pc({512'd0, dut.stv_h}) + pc({1280'd0, nonce_o}) + pc({1463'd0, rnd});
`endif
    end endtask
    initial begin
        fd = $fopen("tvla_trace.txt", "w"); fixed_seed = 256'hDEADBEEF0123456789ABCDEF00112233445566778899AABBCCDDEEFF0F1E2D3C;
        repeat (4) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
        for (run = 0; run < 2*NRUN; run = run + 1) begin
            seed = (run % 2 == 0) ? fixed_seed : r256(0); seed0 = r256(0); seed1 = seed ^ seed0;
            probe; p0 = c0; p1 = c1;
            b_dom = 8'd1; b_ctr = run; b_prng = 0; b_go = 1; @(negedge clk); b_go = 0;
            cyc = 0; done = 0;
            while (!done) begin
                probe;
                $fdisplay(fd, "%0d %0d %0d %0d %0d %0d %0d %0d", run, run % 2, cyc, pc(c0), pc(c1), pc(c0 ^ p0), pc(c1 ^ p1), hx);
                p0 = c0; p1 = c1;
                if (b_rdy) begin b_end = 1; @(negedge clk); b_end = 0; done = 1; end
                else begin @(negedge clk); cyc = cyc + 1; end
            end
            repeat (3) @(negedge clk);
        end
        $fclose(fd); $finish;
    end
endmodule
