// tb_post_timing.v -- sig_post2 (fixed-latency drain) against the original module (variable drain).
// Checks, on random s2 passes: identical compressed bytes, identical norm_ok/comp_ok/ob_cnt, and that the duration of a pass is
// constant for the new module while it varies with the data for the original one.
`timescale 1ns/1ps
module tb_post_timing;
    parameter GAP = 0;   // minimum number of cycles between two coefficients (falcon_sign fetches one coefficient per ~4 cycles)
    localparam N = 64, SC = 11, SH = 42 - SC;
    reg clk = 0, rst_n = 0; always #5 clk = ~clk;
    reg clear = 0, mode = 0; reg in_valid_n = 0, in_last_n = 0, in_valid_o = 0, in_last_o = 0; reg signed [63:0] s_raw_n = 0, s_raw_o = 0;
    wire rdy_n, rdy_o, obv_n, obv_o, pd_n, pd_o, nok_n, nok_o, cok_n, cok_o; wire [7:0] obd_n, obd_o; wire [15:0] obi_n, obi_o, cnt_n, cnt_o;
    sig_post2     #(.SH(SH)) dn (.clk(clk), .rst_n(rst_n), .clear(clear), .mode(mode), .beta2(32'd20000000), .nbytes_max(16'd625), .in_valid(in_valid_n), .s_raw(s_raw_n),
        .in_last(in_last_n), .in_ready(rdy_n), .ob_valid(obv_n), .ob_data(obd_n), .ob_idx(obi_n), .pass_done(pd_n), .norm_ok(nok_n), .comp_ok(cok_n), .ob_cnt(cnt_n));
    sig_post2_ref #(.SH(SH)) dr (.clk(clk), .rst_n(rst_n), .clear(clear), .mode(mode), .beta2(32'd20000000), .nbytes_max(16'd625), .in_valid(in_valid_o), .s_raw(s_raw_o),
        .in_last(in_last_o), .in_ready(rdy_o), .ob_valid(obv_o), .ob_data(obd_o), .ob_idx(obi_o), .pass_done(pd_o), .norm_ok(nok_o), .comp_ok(cok_o), .ob_cnt(cnt_o));
    reg [7:0] mem_n [0:1023]; reg [7:0] mem_o [0:1023];
    always @(posedge clk) begin
        if (obv_n) mem_n[obi_n] <= obd_n;
        if (obv_o) mem_o[obi_o] <= obd_o;
    end
    integer t, i, bad, dur_n, dur_o, dmin_n, dmax_n, dmin_o, dmax_o, seed, amp, v, c;
    reg done_n, done_o;
    integer vals [0:N-1]; integer in_, io_, gn, go;
    integer cmin_n [0:4], cmax_n [0:4], cmin_o [0:4], cmax_o [0:4];
    task run_pass(input integer amplitude, input integer m);
        begin
            for (i = 0; i < N; i = i + 1) begin v = ($random(seed) % (2*amplitude+1)); if (v < 0) v = v + 2*amplitude + 1; vals[i] = v - amplitude; end
            mode = m; clear = 1; @(negedge clk); clear = 0; @(negedge clk);
            dur_n = 0; dur_o = 0; done_n = 0; done_o = 0; in_ = 0; io_ = 0; gn = 0; go = 0;
            while (!(done_n && done_o)) begin
                in_valid_n = 0; in_last_n = 0; in_valid_o = 0; in_last_o = 0;
                if (gn > 0) gn = gn - 1;
                if (go > 0) go = go - 1;
                if (in_ < N && rdy_n && gn == 0) begin gn = GAP; s_raw_n = vals[in_] * (64'sd1 <<< SH); in_valid_n = 1; in_last_n = (in_ == N-1); in_ = in_ + 1; end
                if (io_ < N && rdy_o && go == 0) begin go = GAP; s_raw_o = vals[io_] * (64'sd1 <<< SH); in_valid_o = 1; in_last_o = (io_ == N-1); io_ = io_ + 1; end
                @(negedge clk);
                if (!done_n) begin dur_n = dur_n + 1; if (pd_n) done_n = 1; end
                if (!done_o) begin dur_o = dur_o + 1; if (pd_o) done_o = 1; end
            end
            in_valid_n = 0; in_valid_o = 0;
        end
    endtask
    initial begin
        seed = 12345; bad = 0; for (i = 0; i < 5; i = i + 1) begin cmin_n[i] = 1<<30; cmax_n[i] = 0; cmin_o[i] = 1<<30; cmax_o[i] = 0; end dmin_n = 1<<30; dmax_n = 0; dmin_o = 1<<30; dmax_o = 0;
        repeat (3) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
        for (t = 0; t < 400; t = t + 1) begin
            case (t % 5) 0: amp = 5; 1: amp = 60; 2: amp = 400; 3: amp = 2047; default: amp = 3000; endcase   // 3000: out of range -> comp_ok = 0
            run_pass(amp, 0);
            c = 0; for (i = 0; i < cnt_o && i < 1024; i = i + 1) if (mem_n[i] !== mem_o[i]) c = c + 1;
            if (cnt_n !== cnt_o || c != 0 || nok_n !== nok_o || cok_n !== cok_o) begin bad = bad + 1; $display("MISMATCH t=%0d amp=%0d cnt %0d/%0d bytes_bad=%0d norm %b/%b comp %b/%b", t, amp, cnt_n, cnt_o, c, nok_n, nok_o, cok_n, cok_o); end
            if (dur_n < cmin_n[t%5]) cmin_n[t%5] = dur_n; if (dur_n > cmax_n[t%5]) cmax_n[t%5] = dur_n; if (dur_o < cmin_o[t%5]) cmin_o[t%5] = dur_o; if (dur_o > cmax_o[t%5]) cmax_o[t%5] = dur_o;
            if (dur_n < dmin_n) dmin_n = dur_n; if (dur_n > dmax_n) dmax_n = dur_n;
            if (dur_o < dmin_o) dmin_o = dur_o; if (dur_o > dmax_o) dmax_o = dur_o;
            // s1-type pass (norm only)
            run_pass(amp, 1);
            if (nok_n !== nok_o || cok_n !== cok_o) begin bad = bad + 1; $display("MISMATCH mode1 t=%0d", t); end
        end
        $display("new   : pass duration min=%0d max=%0d (s2 passes, N=%0d)", dmin_n, dmax_n, N);
        $display("orig  : pass duration min=%0d max=%0d", dmin_o, dmax_o);
        for (i = 0; i < 5; i = i + 1) $display("class amp#%0d: new %0d..%0d  orig %0d..%0d", i, cmin_n[i], cmax_n[i], cmin_o[i], cmax_o[i]);
        $display("mismatches=%0d", bad);
        if (bad == 0 && dmin_n == dmax_n) $display("PASS"); else $display("FAIL");
        $finish;
    end
endmodule
