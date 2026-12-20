// falcon_sign.v -- complete Falcon signing datapath around the CCP fixed-point cores (end to end: message in, signature out).
//
// Flow of one attempt (n = 2^LOGN, m = n/2 complex points):
//   nonce   = SHAKE-256(seed || 0x01 || attempt)[0:40]                        (sha3_unit, block mode)
//   c       = hash_to_point(nonce || message)                                 (sha3_unit, hash mode)
//   C       = FFT(c - 6144) (c_j, c_{j+m} as re, im; x 2^42)                  (fft_core, forward)
//   t0,t1   = tau + wt * C                                                    (one forward butterfly per point and per target)
//   z0,z1   = ffSampling(t0,t1,tree)                                          (ffsampling + samplerz, randomness from sha3_unit PRNG)
//   x       = t - z ;  s2' = -(x0 f + x1 F)/2^SC ; s1' = (x0 g + x1 G)/2^SC   (two chained butterflies per output and point)
//   s2, s1  = round(iFFT(s2')), round(iFFT(s1'))                              (fft_core, inverse)
//   norm / compression                                                        (sig_post2); on failure a new attempt with a new nonce
// Only two butterflies exist in the design: the one of fft_core (also used for the point-wise steps through its ext_* port) and
// the one inside ffsampling.  One SHAKE-256 engine serves hash, nonce and PRNG (never simultaneously).
// Key material is loaded by the host while idle: tree (tr_ld_*), eight vectors of m complex points (kld_*):
//   sel 0 tau0 (Q22.42)  1 wt0 (Q2.62)  2 tau1  3 wt1  4 wf (=-FFT(f)/2^SC)  5 wF (=-FFT(F)/2^SC)  6 wg (=FFT(g)/2^SC)  7 wG (=FFT(G)/2^SC)
// Output: signature bytes (Falcon padded format: 0x30+LOGN, nonce 40 bytes, compressed s2 zero-padded to NCOMP bytes) in sigbuf.
module falcon_sign #(
    parameter LOGN   = 9,
    parameter CT     = 0,                 // constant-iteration sampler (see samplerz_ct.v)
    parameter NIT    = 64,
    parameter GMFILE = "gmc.hex",
    parameter [31:0] BETA2 = 32'd34034726,
    parameter [15:0] NCOMP = 16'd625,
    parameter SC     = 11,
    parameter MSGAW  = 10,
    parameter MAXTRY = 8,
    parameter [63:0] SIGMIN62 = 64'd5892967794330279211,
    parameter LSH    = 58
)(
    input  wire                clk, rst_n,
    // key / tree loading (idle only)
    input  wire                kld_en,
    input  wire [2:0]          kld_sel,
    input  wire [LOGN-2:0]     kld_addr,
    input  wire [127:0]        kld_data,
    input  wire                tr_ld_en,
    input  wire [11:0]         tr_ld_addr,
    input  wire [127:0]        tr_ld_data,
    // message buffer (idle only)
    input  wire                msg_ld_en,
    input  wire [MSGAW-1:0]    msg_ld_addr,
    input  wire [7:0]          msg_ld_byte,
    // command
    input  wire                start,
    input  wire [255:0]        seed0, seed1,       // two Boolean shares of the seed (seed = seed0 ^ seed1)
    input  wire [MSGAW:0]      msg_len,
    output wire                busy,
    output reg                 done,
    output reg                 ok,                 // valid with done: 1 = signature produced, 0 = MAXTRY attempts failed
    // signature read-out (idle only), one cycle latency
    input  wire [10:0]         sig_rd_addr,
    output reg  [7:0]          sig_rd_data,
    output wire [10:0]         sig_len,
    // status
    output reg  [7:0]          attempts,
    output reg                 ovf_any,
    output reg  [31:0]         cyc_total
);
    localparam M   = 1 << (LOGN - 1);
    localparam AW  = LOGN - 1;                      // address width of a vector of m points
    localparam [10:0] SIGLEN = 11'd41 + NCOMP[10:0];
    assign sig_len = SIGLEN;

    // ------------------------------------------------------------------ state
    localparam [5:0]
        T_IDLE = 0,  T_INIT = 1,  T_NONCE_GO = 2, T_NONCE_WT = 3, T_H_INIT = 4, T_H_NB = 5,  T_H_MA = 6,  T_H_MD = 7,
        T_H_FIN = 8, T_H_RUN = 9, T_CL = 10,      T_FF_GO = 11,   T_FF_WT = 12,  T_P1_RD = 13, T_P1_CAP = 14, T_P1_I0 = 15,
        T_P1_I1 = 16, T_P1_W = 17, T_P1_W0 = 18,  T_P1_W1 = 19,   T_PR_GO = 20,  T_PR_WT = 21, T_FS_GO = 22, T_FS_WT = 23,
        T_P3_R0 = 24, T_P3_R1 = 25, T_P3_R2 = 26, T_P3_R3 = 27,   T_P3_X = 28,   T_P3_I0 = 29, T_P3_I1 = 30, T_P3_W1 = 31,
        T_P3_I2 = 32, T_P3_I3 = 33, T_P3_W2 = 34, T_P3_W0 = 35,   T_P3_W3 = 36,  T_LC = 37,    T_IF_GO = 38, T_IF_WT = 39,
        T_PO = 40,    T_DEC = 41, T_ZF = 42,      T_FIN = 43;
    reg [5:0] st;
    assign busy = (st != T_IDLE);

    reg [255:0]      seed0_r, seed1_r;
    reg [MSGAW:0]    mlen_r, mj;
    reg [31:0]       pctr;
    reg [319:0]      nonce_r;
    reg [5:0]        fi;
    reg [LOGN-1:0]   cj;                            // loop counter up to M
    reg [AW-1:0]     j;
    reg              ext_en, fft_inv, lc_kind, pmode;
    reg              ovf_f_en, ovf_s_en;
    reg [1:0]        rc;

    // ------------------------------------------------------------------ SHAKE-256 engine
    wire        sha_busy, sha_in_ready, sha_out_valid, sha_h_done, sha_b_rdy, sha_rnd_valid;
    wire [13:0] sha_out_coef; wire [15:0] sha_out_idx; wire [319:0] sha_nonce; wire [31:0] sha_ctr_o; wire [136:0] sha_rnd;
    reg         sha_h_init, sha_in_valid, sha_h_fin, sha_b_go, sha_b_end, sha_b_prng;
    reg  [7:0]  sha_in_byte, sha_dom; reg [31:0] sha_ctr;
    wire        ffs_rnd_req;
    wire        sha_rnd_take = ffs_rnd_req & sha_rnd_valid;
    sha3_unit_m2 u_sha (.clk(clk), .rst_n(rst_n), .h_init(sha_h_init), .in_valid(sha_in_valid), .in_byte(sha_in_byte), .in_ready(sha_in_ready),
        .h_fin(sha_h_fin), .ncoef(16'd1 << LOGN), .out_valid(sha_out_valid), .out_coef(sha_out_coef), .out_idx(sha_out_idx), .h_done(sha_h_done),
        .seed0(seed0_r), .seed1(seed1_r), .b_go(sha_b_go), .b_dom(sha_dom), .b_ctr(sha_ctr), .b_prng(sha_b_prng), .b_end(sha_b_end), .b_rdy(sha_b_rdy),
        .nonce_o(sha_nonce), .b_ctr_o(sha_ctr_o), .rnd_valid(sha_rnd_valid), .rnd(sha_rnd), .rnd_take(sha_rnd_take), .busy(sha_busy));

    // ------------------------------------------------------------------ memories
    // key vectors: 8 memories of M x 128 bits, same read address j (the read data stay valid while j is held)
    wire [1023:0] kq;
    genvar gi;
    generate
        for (gi = 0; gi < 8; gi = gi + 1) begin : G_KM
            reg [127:0] mem [0:M-1];
            reg [127:0] q;
            always @(posedge clk) begin
                if (kld_en && (kld_sel == gi)) mem[kld_addr] <= kld_data;
                q <= mem[j];
            end
            assign kq[128*gi +: 128] = q;
        end
    endgenerate
    wire [127:0] k_tau0 = kq[127:0],   k_wt0 = kq[255:128], k_tau1 = kq[383:256], k_wt1 = kq[511:384];
    wire [127:0] k_wf   = kq[639:512], k_wF  = kq[767:640], k_wg   = kq[895:768], k_wG  = kq[1023:896];

    // hash coefficients (two halves: c_j and c_{j+m})
    reg [13:0] clo [0:M-1];
    reg [13:0] chi [0:M-1];
    reg [13:0] clo_q, chi_q;
    always @(posedge clk) begin
        if (sha_out_valid && !sha_out_idx[LOGN-1]) clo[sha_out_idx[AW-1:0]] <= sha_out_coef;
        if (sha_out_valid &&  sha_out_idx[LOGN-1]) chi[sha_out_idx[AW-1:0]] <= sha_out_coef;
        clo_q <= clo[cj[AW-1:0]];
        chi_q <= chi[cj[AW-1:0]];
    end
    wire signed [14:0] cs_lo = $signed({1'b0, clo_q}) - 15'sd6144;
    wire signed [14:0] cs_hi = $signed({1'b0, chi_q}) - 15'sd6144;
    wire [63:0] c64_lo = {{49{cs_lo[14]}}, cs_lo} << 42;
    wire [63:0] c64_hi = {{49{cs_hi[14]}}, cs_hi} << 42;

    // message buffer
    reg [7:0] msg_mem [0:(1<<MSGAW)-1];
    reg [7:0] msg_q;
    always @(posedge clk) begin
        if (msg_ld_en) msg_mem[msg_ld_addr] <= msg_ld_byte;
        msg_q <= msg_mem[mj[MSGAW-1:0]];
    end

    // signature buffer
    reg [7:0] sig_mem [0:2047];
    reg        sb_we; reg [10:0] sb_wa; reg [7:0] sb_wd;
    always @(posedge clk) begin
        if (sb_we) sig_mem[sb_wa] <= sb_wd;
        sig_rd_data <= sig_mem[sig_rd_addr];
    end

    // ------------------------------------------------------------------ FFT core (+ ext port) and ffSampling
    reg                fft_start, ffs_start;
    wire               fft_done, fft_busy, fft_ovf, fft_ext_ov;
    reg                fft_ld_en; reg [AW-1:0] fft_ld_addr; reg [127:0] fft_ld_data;
    wire [AW-1:0]      fft_rd_addr;
    wire [127:0]       fft_rd_data, fft_ext_x, fft_ext_y;
    wire               ext_valid;
    reg  [127:0]       ext_a, ext_b, ext_w;
    fft_core #(.W(64), .TF(62), .LOGP(LOGN-1), .VAR(3), .GMFILE(GMFILE)) u_fft (
        .clk(clk), .rst_n(rst_n), .start(fft_start), .inv(fft_inv), .done(fft_done), .busy(fft_busy),
        .ld_en(fft_ld_en), .ld_addr(fft_ld_addr), .ld_data(fft_ld_data), .rd_addr(fft_rd_addr), .rd_data(fft_rd_data), .ovf(fft_ovf),
        .ext_en(ext_en), .ext_valid(ext_valid), .ext_a(ext_a), .ext_b(ext_b), .ext_w(ext_w),
        .ext_ov(fft_ext_ov), .ext_x(fft_ext_x), .ext_y(fft_ext_y));

    wire               ffs_done, ffs_busy, ffs_ovf, ffs_fail;
    reg                ft_en, ft_kind, ft_z; reg [AW-1:0] ft_addr; reg [127:0] ft_data;
    reg                zr_kind, zr_t;       wire [AW-1:0] zr_addr; wire [127:0] zr_data;
    ffsampling #(.LOGN(LOGN), .SIGMIN62(SIGMIN62), .GMFILE(GMFILE), .LSH(LSH), .CT(CT), .NIT(NIT)) u_ffs (
        .clk(clk), .rst_n(rst_n), .start(ffs_start), .done(ffs_done), .busy(ffs_busy),
        .t_ld_en(ft_en), .t_ld_kind(ft_kind), .t_ld_z(ft_z), .t_ld_addr(ft_addr), .t_ld_data(ft_data),
        .tr_ld_en(tr_ld_en), .tr_ld_addr(tr_ld_addr), .tr_ld_data(tr_ld_data),
        .z_rd_kind(zr_kind), .z_rd_t(zr_t), .z_rd_addr(zr_addr), .z_rd_data(zr_data),
        .rnd_req(ffs_rnd_req), .rnd_valid(sha_rnd_valid), .rnd(sha_rnd), .ovf(ffs_ovf), .fail(ffs_fail));

    // ------------------------------------------------------------------ post-processing
    wire        post_in_ready, post_ob_valid, post_pass_done, post_norm_ok, post_comp_ok;
    wire [7:0]  post_ob_data; wire [15:0] post_ob_idx, post_ob_cnt;
    reg         post_clear;
    reg  [63:0] pre_d; reg pre_v, pre_last;
    wire        post_in_valid = (st == T_PO) & pre_v & post_in_ready;
    sig_post2 #(.SH(42-SC)) u_post (.clk(clk), .rst_n(rst_n), .clear(post_clear), .mode(lc_kind), .beta2(BETA2), .nbytes_max(NCOMP),
        .in_valid(post_in_valid), .s_raw(pre_d), .in_last(pre_last), .in_ready(post_in_ready),
        .ob_valid(post_ob_valid), .ob_data(post_ob_data), .ob_idx(post_ob_idx), .pass_done(post_pass_done),
        .norm_ok(post_norm_ok), .comp_ok(post_comp_ok), .ob_cnt(post_ob_cnt));

    // ------------------------------------------------------------------ datapath registers
    reg [127:0] rg0, rg1, xa, xb;                    // butterfly results / differences x0, x1
    reg [10:0]  zi;
    reg [AW-1:0] rj; reg rh, rdone; reg [1:0] rs;

    function [127:0] sub128(input [127:0] a, input [127:0] b);
        sub128 = {a[127:64] - b[127:64], a[63:0] - b[63:0]};
    endfunction

    // ------------------------------------------------------------------ combinational control
    assign ext_valid = (st == T_P1_I0) | (st == T_P1_I1) | (st == T_P3_I0) | (st == T_P3_I1) | (st == T_P3_I2) | (st == T_P3_I3);
    always @(*) begin
        ext_a = 128'd0; ext_b = 128'd0; ext_w = 128'd0;
        case (st)
            T_P1_I0: begin ext_a = k_tau0; ext_b = fft_rd_data; ext_w = k_wt0; end
            T_P1_I1: begin ext_a = k_tau1; ext_b = fft_rd_data; ext_w = k_wt1; end
            T_P3_I0: begin ext_a = 128'd0; ext_b = xa; ext_w = k_wf; end
            T_P3_I1: begin ext_a = 128'd0; ext_b = xa; ext_w = k_wg; end
            T_P3_I2: begin ext_a = rg0;    ext_b = xb; ext_w = k_wF; end
            T_P3_I3: begin ext_a = rg1;    ext_b = xb; ext_w = k_wG; end
            default: ;
        endcase
    end
    assign fft_rd_addr = (st == T_PO) ? rj : j;
    assign zr_addr     = (st == T_LC) ? cj[AW-1:0] : j;

    always @(*) begin
        // defaults
        sha_h_init = 0; sha_in_valid = 0; sha_in_byte = 8'd0; sha_h_fin = 0; sha_b_go = 0; sha_b_end = 0; sha_b_prng = 0;
        sha_dom = 8'd1; sha_ctr = {24'd0, attempts};
        fft_start = 0; ffs_start = 0; post_clear = 0;
        fft_ld_en = 0; fft_ld_addr = j; fft_ld_data = rg0;
        ft_en = 0; ft_kind = 0; ft_z = 0; ft_addr = j; ft_data = rg0;
        zr_kind = 0; zr_t = 0;
        sb_we = 0; sb_wa = 11'd0; sb_wd = 8'd0;
        case (st)
            T_INIT:      begin sb_we = 1; sb_wa = 11'd0; sb_wd = 8'h30 + LOGN; end
            T_NONCE_GO:  begin post_clear = 1; if (!sha_busy) sha_b_go = 1; end
            T_NONCE_WT:  begin if (sha_b_rdy) sha_b_end = 1; end
            T_H_INIT:    begin if (!sha_busy) sha_h_init = 1; end
            T_H_NB:      begin
                sha_in_byte = nonce_r[8*fi +: 8];
                if (sha_in_ready) begin sha_in_valid = 1; sb_we = 1; sb_wa = 11'd1 + fi; sb_wd = nonce_r[8*fi +: 8]; end
            end
            T_H_MD:      begin sha_in_byte = msg_q; if (sha_in_ready) sha_in_valid = 1; end
            T_H_FIN:     begin if (sha_in_ready) sha_h_fin = 1; end
            T_CL:        begin
                fft_ld_en = (cj != 0); fft_ld_addr = cj[AW-1:0] - 1'b1; fft_ld_data = {c64_lo, c64_hi};
            end
            T_FF_GO:     fft_start = 1;
            T_P1_W0:     begin
                fft_ld_en = 1; fft_ld_addr = j; fft_ld_data = rg0;
                ft_en = 1; ft_kind = 0; ft_z = 0; ft_addr = j; ft_data = rg0;
            end
            T_P1_W1:     begin ft_en = 1; ft_kind = 1; ft_z = 0; ft_addr = j; ft_data = rg1; end
            T_PR_GO:     begin sha_dom = 8'd2; sha_ctr = pctr; sha_b_prng = 1; if (!sha_busy) sha_b_go = 1; end
            T_FS_GO:     ffs_start = 1;
            T_FS_WT:     begin if (ffs_done) sha_b_end = 1; end
            T_P3_R0:     begin zr_t = 1; zr_kind = 1; end              // T1[0][j]
            T_P3_R1:     begin zr_t = 0; zr_kind = 1; end              // Z1[0][j]
            T_P3_R2:     begin zr_t = 0; zr_kind = 0; end              // Z0[0][j]
            T_P3_W0:     begin ft_en = 1; ft_kind = 0; ft_z = 1; ft_addr = j; ft_data = rg0; end
            T_P3_W3:     begin ft_en = 1; ft_kind = 1; ft_z = 1; ft_addr = j; ft_data = rg1; end
            T_LC:        begin
                zr_t = 0; zr_kind = lc_kind;
                fft_ld_en = (cj != 0); fft_ld_addr = cj[AW-1:0] - 1'b1; fft_ld_data = zr_data;
            end
            T_IF_GO:     fft_start = 1;
            T_ZF:        begin sb_we = 1; sb_wa = zi; sb_wd = 8'd0; end
            default: ;
        endcase
        if (post_ob_valid) begin sb_we = 1; sb_wa = 11'd41 + post_ob_idx[10:0]; sb_wd = post_ob_data; end
    end

    // ------------------------------------------------------------------ sequencer
    reg fs_a;
    wire [AW-1:0] jlast = M - 1;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st <= T_IDLE; done <= 0; ok <= 0; attempts <= 0; ovf_any <= 0; cyc_total <= 0; seed0_r <= 0; seed1_r <= 0; mlen_r <= 0; mj <= 0; pctr <= 0;
            nonce_r <= 0; fi <= 0; cj <= 0; j <= 0; ext_en <= 0; fft_inv <= 0; lc_kind <= 0; pmode <= 0; ovf_f_en <= 0; ovf_s_en <= 0;
            rc <= 0; rg0 <= 0; rg1 <= 0; xa <= 0; xb <= 0; zi <= 0; rj <= 0; rh <= 0; rdone <= 0; rs <= 0; pre_d <= 0; pre_v <= 0;
            pre_last <= 0; fs_a <= 0;
        end else begin
            done <= 1'b0;
            if (st != T_IDLE) cyc_total <= cyc_total + 32'd1;
            // sticky overflow flags of the two butterfly users
            if (ovf_f_en & fft_ovf) ovf_any <= 1'b1;
            if (ovf_s_en & ffs_ovf) ovf_any <= 1'b1;
            if (st == T_FS_WT) begin fs_a <= 1'b1; if (fs_a) ovf_s_en <= 1'b1; end else fs_a <= 1'b0;
            case (st)
                T_IDLE: if (start) begin
                    seed0_r <= seed0; seed1_r <= seed1; mlen_r <= msg_len; attempts <= 0; pctr <= 0; ovf_any <= 0; ovf_f_en <= 0; ovf_s_en <= 0; fs_a <= 0;
                    cyc_total <= 32'd1; ext_en <= 0; st <= T_INIT;
                end
                T_INIT: st <= T_NONCE_GO;
                T_NONCE_GO: if (!sha_busy) st <= T_NONCE_WT;
                T_NONCE_WT: if (sha_b_rdy) begin nonce_r <= sha_nonce; st <= T_H_INIT; end
                T_H_INIT: if (!sha_busy) begin fi <= 0; st <= T_H_NB; end
                T_H_NB: if (sha_in_ready) begin
                    fi <= fi + 6'd1;
                    if (fi == 6'd39) begin mj <= 0; st <= T_H_MA; end
                end
                T_H_MA: begin
                    if (mj == mlen_r) st <= T_H_FIN; else st <= T_H_MD;      // address mj is presented now, data valid in T_H_MD
                end
                T_H_MD: if (sha_in_ready) begin mj <= mj + 1'b1; st <= T_H_MA; end
                T_H_FIN: if (sha_in_ready) st <= T_H_RUN;
                T_H_RUN: if (sha_h_done) begin cj <= 0; st <= T_CL; end
                T_CL: begin
                    cj <= cj + 1'b1;
                    if (cj == M) begin fft_inv <= 1'b0; st <= T_FF_GO; end
                end
                T_FF_GO: begin ovf_f_en <= 1'b1; st <= T_FF_WT; end
                T_FF_WT: if (fft_done) begin j <= 0; ext_en <= 1'b1; st <= T_P1_RD; end
                // ---------------- pass 1: targets
                T_P1_RD: st <= T_P1_I0;
                T_P1_I0: st <= T_P1_I1;
                T_P1_I1: begin rc <= 0; st <= T_P1_W; end
                T_P1_W: if (fft_ext_ov) begin
                    if (rc == 2'd0) begin rg0 <= fft_ext_x; rc <= 2'd1; end
                    else begin rg1 <= fft_ext_x; rc <= 2'd0; st <= T_P1_W0; end
                end
                T_P1_W0: st <= T_P1_W1;
                T_P1_W1: begin
                    if (j == jlast) begin j <= 0; ext_en <= 1'b0; st <= T_PR_GO; end
                    else begin j <= j + 1'b1; st <= T_P1_RD; end
                end
                // ---------------- ffSampling
                T_PR_GO: if (!sha_busy) st <= T_PR_WT;
                T_PR_WT: if (sha_b_rdy) st <= T_FS_GO;
                T_FS_GO: st <= T_FS_WT;
                T_FS_WT: if (ffs_done) begin pctr <= sha_ctr_o + 32'd1; j <= 0; ext_en <= 1'b1; st <= T_P3_R0; end
                // ---------------- pass 3: x = t - z, s2' and s1'
                T_P3_R0: st <= T_P3_R1;
                T_P3_R1: begin rg0 <= zr_data; st <= T_P3_R2; end                   // T1[0][j]
                T_P3_R2: begin xb <= sub128(rg0, zr_data); st <= T_P3_R3; end       // x1 = t1 - z1
                T_P3_R3: begin xa <= sub128(fft_rd_data, zr_data); st <= T_P3_I0; end   // x0 = t0 - z0
                T_P3_I0: st <= T_P3_I1;
                T_P3_I1: begin rc <= 0; st <= T_P3_W1; end
                T_P3_W1: if (fft_ext_ov) begin
                    if (rc == 2'd0) begin rg0 <= fft_ext_x; rc <= 2'd1; end
                    else begin rg1 <= fft_ext_x; rc <= 2'd0; st <= T_P3_I2; end
                end
                T_P3_I2: st <= T_P3_I3;
                T_P3_I3: begin rc <= 0; st <= T_P3_W2; end
                T_P3_W2: if (fft_ext_ov) begin
                    if (rc == 2'd0) begin rg0 <= fft_ext_x; rc <= 2'd1; end
                    else begin rg1 <= fft_ext_x; rc <= 2'd0; st <= T_P3_W0; end
                end
                T_P3_W0: st <= T_P3_W3;
                T_P3_W3: begin
                    if (j == jlast) begin j <= 0; ext_en <= 1'b0; lc_kind <= 1'b0; cj <= 0; st <= T_LC; end
                    else begin j <= j + 1'b1; st <= T_P3_R0; end
                end
                // ---------------- copy s2'/s1' into the FFT memory, inverse FFT, post-processing
                T_LC: begin
                    cj <= cj + 1'b1;
                    if (cj == M) begin fft_inv <= 1'b1; st <= T_IF_GO; end
                end
                T_IF_GO: st <= T_IF_WT;
                T_IF_WT: if (fft_done) begin rs <= 0; rj <= 0; rh <= 0; rdone <= 0; pre_v <= 0; st <= T_PO; end
                T_PO: begin
                    if (post_in_valid) pre_v <= 1'b0;
                    case (rs)
                        2'd0: rs <= 2'd1;
                        2'd1: begin
                            pre_d <= rh ? fft_rd_data[63:0] : fft_rd_data[127:64];
                            pre_last <= rh & (rj == jlast); pre_v <= 1'b1; rs <= 2'd2;
                            if (rj == jlast) begin rj <= 0; if (rh) rdone <= 1'b1; rh <= 1'b1; end else rj <= rj + 1'b1;
                        end
                        default: if (!pre_v && !rdone) rs <= 2'd0;
                    endcase
                    if (post_pass_done) begin
                        if (!lc_kind) begin lc_kind <= 1'b1; cj <= 0; st <= T_LC; end
                        else st <= T_DEC;
                    end
                end
                // ---------------- decision
                T_DEC: begin
                    attempts <= attempts + 8'd1;
                    if (post_norm_ok && post_comp_ok && !ffs_fail) begin   // ffs_fail: a CT-sampler call found no accepted candidate (2^-79 per call for NIT = 64): discard the attempt
                        zi <= 11'd41 + post_ob_cnt[10:0]; ok <= 1'b1;
                        st <= (11'd41 + post_ob_cnt[10:0] >= SIGLEN) ? T_FIN : T_ZF;
                    end
                    else if (attempts + 8'd1 >= MAXTRY) begin ok <= 1'b0; st <= T_FIN; end
                    else st <= T_NONCE_GO;
                end
                T_ZF: begin
                    if (zi == SIGLEN - 11'd1) st <= T_FIN;
                    zi <= zi + 11'd1;
                end
                T_FIN: begin done <= 1'b1; st <= T_IDLE; end
                default: st <= T_IDLE;
            endcase
        end
    end

    // ------------------------------------------------------------------ simulation-only phase counters (removed by synthesis: no output)
    reg [23:0] dur [0:9];
    integer di;
    initial for (di = 0; di < 10; di = di + 1) dur[di] = 0;
    reg [3:0] ph;
    always @(*) begin
        case (st)
            T_NONCE_GO, T_NONCE_WT: ph = 0;
            T_H_INIT, T_H_NB, T_H_MA, T_H_MD, T_H_FIN, T_H_RUN: ph = 1;
            T_CL: ph = 2;
            T_FF_GO, T_FF_WT: ph = 3;
            T_P1_RD, T_P1_I0, T_P1_I1, T_P1_W, T_P1_W0, T_P1_W1: ph = 4;
            T_PR_GO, T_PR_WT, T_FS_GO, T_FS_WT: ph = 5;
            T_P3_R0, T_P3_R1, T_P3_R2, T_P3_R3, T_P3_I0, T_P3_I1, T_P3_W1, T_P3_I2, T_P3_I3, T_P3_W2, T_P3_W0, T_P3_W3: ph = 6;
            T_LC, T_IF_GO, T_IF_WT: ph = 7;
            T_PO: ph = 8;
            default: ph = 9;
        endcase
    end
    always @(posedge clk) if (st != T_IDLE && st != T_INIT) dur[ph] <= dur[ph] + 24'd1;
endmodule
