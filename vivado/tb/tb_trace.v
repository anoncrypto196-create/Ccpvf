// tb_ffsampling.v -- self-checking testbench of ffsampling.v against the fixed-point Python model (gen_ffs.py).
//   iverilog -g2005 -P tb_ffsampling.LOGN=4 -P tb_ffsampling.GMFILE=\"gmc_4.hex\" -o tb tb_ffsampling.v ffsampling.v ffs_cursor.v samplerz.v fxp_butterfly_ki.v
//   vvp tb +PRE=t16_1
// Files (prefix PRE): _tree.hex _t0.hex _t1.hex _rnd.hex _exp.hex.  Checks the 2*(n/2) result words, the number of random words
// consumed (read from the .info of the model through +NW=), and the sticky overflow flag.  Reports cycles start->done.
`timescale 1ns/1ps
module tb_ffsampling #(parameter LOGN = 4, parameter GMFILE = "gmc_4.hex", parameter LSH = 58);
    localparam N = 1 << LOGN, H = N/2, TN = (N/2)*LOGN + N;
    reg clk = 0, rst_n = 0, start = 0;
    wire done, busy, ovf;
    reg  t_ld_en = 0, t_ld_kind = 0; reg [LOGN-2:0] t_ld_addr = 0; reg [127:0] t_ld_data = 0;
    reg  tr_ld_en = 0; reg [11:0] tr_ld_addr = 0; reg [127:0] tr_ld_data = 0;
    reg  z_rd_kind = 0; reg [LOGN-2:0] z_rd_addr = 0; wire [127:0] z_rd_data;
    wire rnd_req; wire rnd_valid = rnd_req;
    reg [136:0] words [0:65535]; integer widx = 0;
    wire [136:0] rnd = words[widx];
    reg [127:0] tree [0:TN-1], t0 [0:H-1], t1 [0:H-1], expv [0:N-1];
    ffsampling #(.LOGN(LOGN), .GMFILE(GMFILE), .LSH(LSH)) dut (.clk(clk), .rst_n(rst_n), .start(start), .done(done), .busy(busy),
        .t_ld_en(t_ld_en), .t_ld_kind(t_ld_kind), .t_ld_z(1'b0), .t_ld_addr(t_ld_addr), .t_ld_data(t_ld_data),
        .tr_ld_en(tr_ld_en), .tr_ld_addr(tr_ld_addr), .tr_ld_data(tr_ld_data),
        .z_rd_kind(z_rd_kind), .z_rd_t(1'b0), .z_rd_addr(z_rd_addr), .z_rd_data(z_rd_data),
        .rnd_req(rnd_req), .rnd_valid(rnd_valid), .rnd(rnd), .ovf(ovf));
    // trace between the 2nd and the 3rd draw
    integer ns = 0;
    always @(posedge clk) begin
        if (ns == 2) begin
            if (dut.wwe) $display("WR es=%0d ls=%0d mode=%0d d=%0d addr=%0d data=%h", dut.es, dut.ls, dut.jmode, dut.dd, dut.wwa, dut.wwd);
            if (dut.fire) $display("BF inv=%b cmb=%b A=%h B=%h W=%h C=%h", dut.inv_mode, dut.comb_sel, dut.ra_, dut.b_op, dut.rw_, dut.rc_);
            if (dut.bf_ov) $display("RES x=%h y=%h", {dut.xr, dut.xi}, {dut.yr, dut.yi});
            if (dut.smp_go) begin $display("MU %h", dut.smp_mu); $finish; end
        end
        if (dut.smp_dn) ns <= ns + 1;
    end
    always #5 clk = ~clk;
    always @(posedge clk) if (rnd_req && rnd_valid) widx <= widx + 1;
    integer cyc = 0, smp_cyc = 0, i, nerr = 0, nw_exp = -1;
    reg counting = 0;
    always @(posedge clk) if (counting) begin cyc <= cyc + 1; end
    reg [1023:0] pre; reg [1023:0] fn;
    initial begin
        if (!$value$plusargs("PRE=%s", pre)) begin $display("FAIL: +PRE missing"); $finish; end
        if (!$value$plusargs("NW=%d", nw_exp)) nw_exp = -1;
        $readmemh({pre, "_tree.hex"}, tree); $readmemh({pre, "_t0.hex"}, t0); $readmemh({pre, "_t1.hex"}, t1);
        $readmemh({pre, "_rnd.hex"}, words); $readmemh({pre, "_exp.hex"}, expv);
        repeat (4) @(negedge clk); rst_n = 1; repeat (2) @(negedge clk);
        for (i = 0; i < H; i = i + 1) begin
            t_ld_en = 1; t_ld_kind = 0; t_ld_addr = i; t_ld_data = t0[i]; @(negedge clk);
            t_ld_kind = 1; t_ld_data = t1[i]; @(negedge clk);
        end
        t_ld_en = 0;
        for (i = 0; i < TN; i = i + 1) begin tr_ld_en = 1; tr_ld_addr = i; tr_ld_data = tree[i]; @(negedge clk); end
        tr_ld_en = 0; @(negedge clk);
        start = 1; counting = 1; @(negedge clk); start = 0;
        while (!done && cyc < 20000000) @(negedge clk);
        counting = 0; @(negedge clk); @(negedge clk);
        if (!done && cyc >= 20000000) begin $display("FAIL: timeout"); $finish; end
        for (i = 0; i < N; i = i + 1) begin
            z_rd_kind = (i >= H); z_rd_addr = (i >= H) ? i - H : i; @(negedge clk); @(negedge clk);
            if (z_rd_data !== expv[i]) begin nerr = nerr + 1; if (nerr <= 8) $display("MISMATCH word %0d: got %h exp %h", i, z_rd_data, expv[i]); end
        end
        $display("RESULT n=%0d words_ok=%0d/%0d rnd_words=%0d (model %0d) ovf=%0d cycles=%0d sampler_cycles=%0d",
                 N, N - nerr, N, widx, nw_exp, ovf, cyc, smp_cyc);
        if (nerr == 0 && ovf == 0 && (nw_exp < 0 || nw_exp == widx)) $display("PASS");
        else $display("FAIL");
        $finish;
    end
endmodule
