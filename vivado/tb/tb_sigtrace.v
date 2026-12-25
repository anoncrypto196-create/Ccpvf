// tb_sign.v -- end-to-end test of falcon_sign: loads key image, message and seed from +DIR=<dir>, signs, compares with the model signature.
`timescale 1ns/1ps
module tb_sign #(parameter LOGN = 4, parameter NCOMP = 16'd32, parameter [31:0] BETA2 = 32'd0, parameter GMFILE = "gmc.hex", parameter MAXTRY = 8, parameter CT = 0, parameter NIT = 64);
    localparam N = 1 << LOGN, M = N / 2, TN = M * LOGN + N, SIGLEN = 41 + NCOMP;
    reg clk = 0, rst_n = 0; always #5 clk = ~clk;
    reg kld_en = 0; reg [2:0] kld_sel = 0; reg [LOGN-2:0] kld_addr = 0; reg [127:0] kld_data = 0;
    reg tr_ld_en = 0; reg [11:0] tr_ld_addr = 0; reg [127:0] tr_ld_data = 0;
    reg msg_ld_en = 0; reg [9:0] msg_ld_addr = 0; reg [7:0] msg_ld_byte = 0;
    reg start = 0; reg [255:0] seed = 0; reg [255:0] seed1 = 0; wire [255:0] seed0 = seed ^ seed1; reg [10:0] msg_len = 0;
    wire busy, done, ok, ovf_any; wire [7:0] sig_rd_data, attempts; wire [10:0] sig_len; reg [10:0] sig_rd_addr = 0; wire [31:0] cyc_total;
    falcon_sign #(.CT(CT), .NIT(NIT), .LOGN(LOGN), .GMFILE(GMFILE), .BETA2(BETA2), .NCOMP(NCOMP), .MAXTRY(MAXTRY)) dut (.clk(clk), .rst_n(rst_n),
        .kld_en(kld_en), .kld_sel(kld_sel), .kld_addr(kld_addr), .kld_data(kld_data), .tr_ld_en(tr_ld_en), .tr_ld_addr(tr_ld_addr), .tr_ld_data(tr_ld_data),
        .msg_ld_en(msg_ld_en), .msg_ld_addr(msg_ld_addr), .msg_ld_byte(msg_ld_byte), .start(start), .seed0(seed0), .seed1(seed1), .msg_len(msg_len),
        .busy(busy), .done(done), .ok(ok), .sig_rd_addr(sig_rd_addr), .sig_rd_data(sig_rd_data), .sig_len(sig_len),
        .attempts(attempts), .ovf_any(ovf_any), .cyc_total(cyc_total));
    // trace of each decision (end of the second post-processing pass): CT-sampler failure flag, norm test, compression test
    always @(posedge clk) if (dut.post_pass_done && dut.lc_kind) $display("DECISION ffs_fail=%b norm_ok=%b comp_ok=%b", dut.ffs_fail, dut.post_norm_ok, dut.post_comp_ok);
    // trace of the first attempt
    integer nw = 0;
    always @(posedge clk) begin
        if (dut.sha_out_valid) $display("T_HASH %0d %h", dut.sha_out_idx, dut.sha_out_coef);
        if (dut.ft_en) $display("T_FFS %b %b %0d %h", dut.ft_kind, dut.ft_z, dut.ft_addr, dut.ft_data);
        if (dut.ffs_rnd_req && dut.sha_rnd_valid) begin
            if (nw < 3) $display("T_RND %0d %h", nw, dut.sha_rnd);
            nw = nw + 1;
        end
        if (dut.ffs_done) $display("T_NW %0d", nw);
        if (dut.st == dut.T_P3_I0) $display("T_X %h %h", dut.xa, dut.xb);
        if (dut.post_in_valid) $display("T_POST %b %h %b", dut.lc_kind, dut.pre_d, dut.pre_last);
        if (dut.post_pass_done && dut.lc_kind) begin
            $display("T_NORM %h %b %b", dut.u_post.acc, dut.post_norm_ok, dut.post_comp_ok);
            $finish;
        end
    end
    reg [127:0] tree [0:TN-1]; reg [127:0] kv [0:M-1]; reg [7:0] msg [0:1023]; reg [7:0] exp_sig [0:2047]; reg [255:0] sd [0:0];
    reg [1023:0] dir, fn; reg done_l, ok_l; integer i, k, bad, wait_c, mlen, nsig; reg [31:0] seedw;
    initial begin
        if (!$value$plusargs("DIR=%s", dir)) begin $display("no +DIR"); $finish; end
        if (!$value$plusargs("MLEN=%d", mlen)) mlen = 0;
        if (!$value$plusargs("NSIG=%d", nsig)) nsig = 1;
        $sformat(fn, "%0s/tree.hex", dir); $readmemh(fn, tree);
        $sformat(fn, "%0s/seed.hex", dir); $readmemh(fn, sd);
        if (mlen > 0) begin $sformat(fn, "%0s/msg.hex", dir); $readmemh(fn, msg); end
        $sformat(fn, "%0s/sig.hex", dir); $readmemh(fn, exp_sig);
        repeat (4) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
        for (i = 0; i < TN; i = i + 1) begin tr_ld_en = 1; tr_ld_addr = i; tr_ld_data = tree[i]; @(negedge clk); end
        tr_ld_en = 0;
        for (k = 0; k < 8; k = k + 1) begin
            case (k) 0: $sformat(fn, "%0s/tau0.hex", dir); 1: $sformat(fn, "%0s/wt0.hex", dir); 2: $sformat(fn, "%0s/tau1.hex", dir); 3: $sformat(fn, "%0s/wt1.hex", dir);
                     4: $sformat(fn, "%0s/wf_min.hex", dir); 5: $sformat(fn, "%0s/wF_maj.hex", dir); 6: $sformat(fn, "%0s/wg_min.hex", dir); default: $sformat(fn, "%0s/wG_maj.hex", dir); endcase
            $readmemh(fn, kv);
            for (i = 0; i < M; i = i + 1) begin kld_en = 1; kld_sel = k; kld_addr = i; kld_data = kv[i]; @(negedge clk); end
            kld_en = 0;
        end
        for (i = 0; i < mlen; i = i + 1) begin msg_ld_en = 1; msg_ld_addr = i; msg_ld_byte = msg[i]; @(negedge clk); end
        msg_ld_en = 0;
        seed = sd[0]; seed1 = {$random,$random,$random,$random,$random,$random,$random,$random}; msg_len = mlen;
        // seed.hex holds big-endian text of the little-endian seed integer: byte i of the seed = seed[8i+:8]
        start = 1; @(negedge clk); start = 0; wait_c = 0;
        while (!done && wait_c < 40000000) begin @(negedge clk); wait_c = wait_c + 1; end
        done_l = done; ok_l = ok;
        $display("DONE ok=%0d attempts=%0d ovf=%0d cycles=%0d", ok, attempts, ovf_any, cyc_total);
        for (i = 0; i < 10; i = i + 1) $display("PHASE %0d %0d", i, dut.dur[i]);
        bad = 0;
        for (i = 0; i < SIGLEN; i = i + 1) begin
            sig_rd_addr = i; @(negedge clk); @(negedge clk);
            $display("SIG %0d %02x", i, sig_rd_data);
            if (sig_rd_data !== exp_sig[i]) bad = bad + 1;
        end
        $display("RESULT bytes_bad=%0d of %0d", bad, SIGLEN);
        if (done_l && ok_l && bad == 0) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
