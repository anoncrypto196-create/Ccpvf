// sha3_unit.v -- shared SHAKE-256 engine (Keccak-f[1600], one round per cycle, 24 cycles per permutation).
// Three uses of the same 1600-bit state, never simultaneous:
//  (1) hash-to-point of Falcon: byte-stream absorb (any length, rate 136), then c_i = t mod q for 16-bit big-endian words t < 5q,
//      one coefficient per cycle at most (no back-pressure on out_valid);
//  (2) 'block' mode, nonce: SHAKE-256(seed || dom || ctr_le32), first 40 bytes = Falcon nonce (state bytes 0..39 after the permutation);
//  (3) 'block' mode, PRNG for SamplerZ: counter mode, block ctr = SHAKE-256(seed || 0x02 || ctr_le32); the 126 first bytes
//      of each block give 7 random words of 137 bits (word k = bytes 18k..18k+17 read big-endian, low 137 bits).
//      A block is refilled (24 cycles) as soon as its 7th word is taken; words of a partly used block are discarded at b_end.
// seed: 256 bits, byte i = seed[8*i +: 8].
module sha3_unit (
    input  wire         clk, rst_n,
    // --- hash to point
    input  wire         h_init,                    // idle: clear the sponge, enter absorb
    input  wire         in_valid,
    input  wire [7:0]   in_byte,
    output wire         in_ready,                  // absorb state (a byte is accepted when in_valid & in_ready)
    input  wire         h_fin,                     // absorb state: pad, permute, squeeze ncoef coefficients
    input  wire [15:0]  ncoef,
    output reg          out_valid,
    output reg  [13:0]  out_coef,
    output reg  [15:0]  out_idx,
    output reg          h_done,
    // --- block mode
    input  wire [255:0] seed,
    input  wire         b_go,                      // idle: load seed||dom||ctr, permute
    input  wire [7:0]   b_dom,
    input  wire [31:0]  b_ctr,
    input  wire         b_prng,                    // 1: serve random words and refill automatically
    input  wire         b_end,                     // leave block mode
    output wire         b_rdy,                     // block ready (nonce readable on nonce_o)
    output wire [319:0] nonce_o,
    output reg  [31:0]  b_ctr_o,                   // counter of the current block
    output wire         rnd_valid,
    output wire [136:0] rnd,
    input  wire         rnd_take,
    output wire         busy
);
    localparam [15:0] Q = 16'd12289;
    localparam [3:0] S_IDLE = 0, S_ABS = 1, S_PAD1 = 2, S_PAD2 = 3, S_PERM = 4, S_SQ = 5, S_HDONE = 6, S_BRDY = 7;

    reg  [1599:0] st;
    reg  [3:0]    fsm;
    reg  [4:0]    rnd_c;
    reg  [1:0]    ret;                             // after the permutation: 0 absorb, 1 block ready, 2 squeeze
    reg  [7:0]    pos, bp, dom_r;
    reg  [15:0]   cnt, nco;
    reg           prng_m;
    reg  [2:0]    widx;
    wire [1599:0] kr;
    keccak_round kr0 (.s(st), .r(rnd_c), .o(kr));

    function [1599:0] ldblk(input [255:0] sd, input [7:0] dm, input [31:0] ct);
        reg [1599:0] v;
        begin
            v = 1600'd0; v[255:0] = sd; v[263:256] = dm; v[295:264] = ct; v[303:296] = 8'h1F; v[8*135 +: 8] = 8'h80;
            ldblk = v;
        end
    endfunction

    assign in_ready = (fsm == S_ABS);
    assign busy     = (fsm != S_IDLE);
    assign b_rdy    = (fsm == S_BRDY);
    assign nonce_o  = st[319:0];
    assign rnd_valid = (fsm == S_BRDY) & prng_m;
    // random words: byte 18k+i is the (17-i)-th byte of word k (big-endian)
    wire [1007:0] wv;
    genvar k, bi;
    generate
        for (k = 0; k < 7; k = k + 1) begin : G_W
            for (bi = 0; bi < 18; bi = bi + 1) begin : G_B
                assign wv[144*k + 8*(17-bi) +: 8] = st[8*(18*k+bi) +: 8];
            end
        end
    endgenerate
    assign rnd = wv[144*widx +: 137];

    wire [15:0] t  = {st[8*bp +: 8], st[8*(bp+8'd1) +: 8]};
    wire        ok = (t < 16'd61445);              // 5q
    wire [15:0] cr = (t >= 4*Q) ? t - 4*Q : (t >= 3*Q) ? t - 3*Q : (t >= 2*Q) ? t - 2*Q : (t >= Q) ? t - Q : t;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fsm <= S_IDLE; out_valid <= 0; out_coef <= 0; out_idx <= 0; h_done <= 0; st <= 1600'd0; rnd_c <= 0; ret <= 0;
            pos <= 0; bp <= 0; dom_r <= 0; cnt <= 0; nco <= 0; prng_m <= 0; widx <= 0; b_ctr_o <= 0;
        end else begin
            out_valid <= 1'b0; h_done <= 1'b0;
            case (fsm)
                S_IDLE: begin
                    if (h_init) begin st <= 1600'd0; pos <= 0; fsm <= S_ABS; end
                    else if (b_go) begin
                        st <= ldblk(seed, b_dom, b_ctr); dom_r <= b_dom; b_ctr_o <= b_ctr; prng_m <= b_prng; widx <= 0;
                        rnd_c <= 0; ret <= 2'd1; fsm <= S_PERM;
                    end
                end
                S_ABS: begin
                    if (in_valid) begin
                        st[8*pos +: 8] <= st[8*pos +: 8] ^ in_byte;
                        if (pos == 8'd135) begin pos <= 0; rnd_c <= 0; ret <= 2'd0; fsm <= S_PERM; end
                        else pos <= pos + 8'd1;
                    end else if (h_fin) begin nco <= ncoef; cnt <= 0; fsm <= S_PAD1; end
                end
                S_PAD1: begin st[8*pos +: 8] <= st[8*pos +: 8] ^ 8'h1F; fsm <= S_PAD2; end
                S_PAD2: begin st[8*135 +: 8] <= st[8*135 +: 8] ^ 8'h80; rnd_c <= 0; ret <= 2'd2; fsm <= S_PERM; end
                S_PERM: begin
                    st <= kr; rnd_c <= rnd_c + 5'd1;
                    if (rnd_c == 5'd23) begin
                        bp <= 0;
                        fsm <= (ret == 2'd0) ? S_ABS : (ret == 2'd1) ? S_BRDY : S_SQ;
                    end
                end
                S_SQ: begin
                    if (ok) begin out_valid <= 1; out_coef <= cr[13:0]; out_idx <= cnt; cnt <= cnt + 16'd1; end
                    if (ok && (cnt + 16'd1 == nco)) fsm <= S_HDONE;
                    else if (bp == 8'd134) begin rnd_c <= 0; ret <= 2'd2; fsm <= S_PERM; end
                    bp <= bp + 8'd2;
                end
                S_HDONE: begin h_done <= 1; fsm <= S_IDLE; end
                S_BRDY: begin
                    if (b_end) fsm <= S_IDLE;
                    else if (prng_m && rnd_take) begin
                        if (widx == 3'd6) begin
                            st <= ldblk(seed, dom_r, b_ctr_o + 32'd1); b_ctr_o <= b_ctr_o + 32'd1; widx <= 0;
                            rnd_c <= 0; ret <= 2'd1; fsm <= S_PERM;
                        end else widx <= widx + 3'd1;
                    end
                end
                default: fsm <= S_IDLE;
            endcase
        end
    end
endmodule
