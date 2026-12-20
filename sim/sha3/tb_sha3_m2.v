// tb_sha3.v -- tests of sha3_unit against hashlib (see check_sha3.py).  +MSG=<file of hex bytes> +NC=<ncoef> ; prints results.
`timescale 1ns/1ps
module tb_sha3;
    reg clk = 0, rst_n = 0;
    reg h_init = 0, in_valid = 0, h_fin = 0; reg [7:0] in_byte = 0; reg [15:0] ncoef = 0;
    wire in_ready, out_valid, h_done; wire [13:0] out_coef; wire [15:0] out_idx;
    reg [255:0] seed = 0, seed0 = 0, seed1 = 0; reg b_go = 0, b_prng = 0, b_end = 0; reg [7:0] b_dom = 0; reg [31:0] b_ctr = 0;
    wire b_rdy, rnd_valid, busy; wire [319:0] nonce_o; wire [31:0] b_ctr_o; wire [136:0] rnd; reg rnd_take = 0;
    sha3_unit_m2 dut (.clk(clk), .rst_n(rst_n), .h_init(h_init), .in_valid(in_valid), .in_byte(in_byte), .in_ready(in_ready), .h_fin(h_fin),
        .ncoef(ncoef), .out_valid(out_valid), .out_coef(out_coef), .out_idx(out_idx), .h_done(h_done), .seed0(seed0), .seed1(seed1), .b_go(b_go),
        .b_dom(b_dom), .b_ctr(b_ctr), .b_prng(b_prng), .b_end(b_end), .b_rdy(b_rdy), .nonce_o(nonce_o), .b_ctr_o(b_ctr_o),
        .rnd_valid(rnd_valid), .rnd(rnd), .rnd_take(rnd_take), .busy(busy));
    always #5 clk = ~clk;
    reg [7:0] msg [0:4095]; integer len, i, nc, cyc, stall;
    reg [1023:0] fn;
    always @(posedge clk) if (out_valid) $display("COEF %0d %0d", out_idx, out_coef);
    initial begin
        if (!$value$plusargs("MSG=%s", fn)) $finish;
        if (!$value$plusargs("LEN=%d", len)) len = 0;
        if (!$value$plusargs("NC=%d", nc)) nc = 16;
        if (len > 0) $readmemh(fn, msg);
        if (!$value$plusargs("SEED=%h", seed)) seed = 256'h0123456789abcdef;
        if (!$value$plusargs("SEED0=%h", seed0)) seed0 = 256'h5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a5a;
        seed1 = seed ^ seed0;
        repeat (4) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
        // hash to point
        h_init = 1; @(negedge clk); h_init = 0;
        for (i = 0; i < len; i = i + 1) begin while (!in_ready) @(negedge clk); in_valid = 1; in_byte = msg[i]; @(negedge clk); in_valid = 0; end
        while (!in_ready) @(negedge clk);
        ncoef = nc; h_fin = 1; @(negedge clk); h_fin = 0; cyc = 0;
        while (!h_done) begin @(negedge clk); cyc = cyc + 1; end
        $display("HCYC %0d", cyc);
        repeat (3) @(negedge clk);
        // nonce block
        b_dom = 8'd1; b_ctr = 32'd5; b_prng = 0; b_go = 1; @(negedge clk); b_go = 0;
        while (!b_rdy) @(negedge clk);
        $display("NONCE %h", nonce_o); b_end = 1; @(negedge clk); b_end = 0; repeat (3) @(negedge clk);
        // prng: 20 words, with stall counting
        b_dom = 8'd2; b_ctr = 32'd7; b_prng = 1; b_go = 1; @(negedge clk); b_go = 0; stall = 0;
        for (i = 0; i < 20; i = i + 1) begin
            while (!rnd_valid) begin @(negedge clk); stall = stall + 1; end
            $display("RND %0d %h", i, rnd); rnd_take = 1; @(negedge clk); rnd_take = 0;
        end
        $display("STALL %0d CTR %0d", stall, b_ctr_o);
        b_end = 1; @(negedge clk); b_end = 0; repeat (3) @(negedge clk);
        $display("DONE"); $finish;
    end
endmodule
