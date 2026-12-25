// sha3_unit_m2.v -- hardened first-order masked SHAKE-256 engine (successor of sha3_unit_m.v).  Same function, same 48-cycle permutation.
// Changes with respect to sha3_unit_m.v:
//  (1) the seed enters as TWO Boolean shares (seed0, seed1; seed = seed0 ^ seed1): the clear seed exists neither on a port nor in a register
//      of this module; the load is  st0 = {seed0, public} ^ m,  st1 = {seed1, 0} ^ m  (m fresh, from mask_src);
//  (2) the shares are recombined only for the bytes that leave the engine, and the gating is applied to the SHARES, before the XOR
//      (nonce: 40 bytes; PRNG: the 18 bytes of the word that is served; hash to point: the squeezed rate bytes, which are public), so the
//      unmasked XOR node is constant 0 outside the cycles where a value is output.  In sha3_unit_m.v the XOR of the whole state was computed in
//      every cycle and only then ANDed with the enable: the unmasked state toggled on that node during every permutation.
// Timing: every secret-dependent duration is fixed by counters (load 1 cycle, permutation 48 cycles, refill 49 cycles).
// STILL NOT COVERED: mask_src is a placeholder (not a TRNG); the PRNG words go to an unmasked sampler; DOM order 1 only, no formal proof,
// no measured leakage; the gating relies on the synthesis tool keeping the structure (keep attributes are added, not verified).
// Previous header:
// sha3_unit_m.v -- masked variant of sha3_unit.v: same ports and same function, first-order Boolean masking of the Keccak state.
// The state is held as two shares (st0 ^ st1).  The block-mode load (seed || dom || ctr) is split with a fresh mask (mask_src), public
// bytes of the hash mode are XORed into share 0 only, and a permutation takes 2 cycles per round (48 cycles; the DOM chi needs a register
// stage).  The shares are recombined (stv) only in the output states S_SQ / S_BRDY and are forced to 0 elsewhere.
// LIMITS: the 256-bit 'seed' input and seed_r in falcon_sign are NOT shared; the PRNG output words are consumed unmasked by SamplerZ;
// mask_src is a placeholder, not a TRNG; no leakage evaluation and no formal masking proof were done (see SCA_AUDIT.md).
// Original description:
// sha3_unit.v -- shared SHAKE-256 engine (Keccak-f[1600], one round per cycle, 24 cycles per permutation).
// Three uses of the same 1600-bit state, never simultaneous:
//  (1) hash-to-point of Falcon: byte-stream absorb (any length, rate 136), then c_i = t mod q for 16-bit big-endian words t < 5q,
//      one coefficient per cycle at most (no back-pressure on out_valid);
//  (2) 'block' mode, nonce: SHAKE-256(seed || dom || ctr_le32), first 40 bytes = Falcon nonce (state bytes 0..39 after the permutation);
//  (3) 'block' mode, PRNG for SamplerZ: counter mode, block ctr = SHAKE-256(seed || 0x02 || ctr_le32); the 126 first bytes
//      of each block give 7 random words of 137 bits (word k = bytes 18k..18k+17 read big-endian, low 137 bits).
//      A block is refilled (24 cycles) as soon as its 7th word is taken; words of a partly used block are discarded at b_end.
// seed: 256 bits, byte i = seed[8*i +: 8].
module sha3_unit_m2 (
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
    input  wire [255:0] seed0, seed1,              // two Boolean shares of the 256-bit seed (seed = seed0 ^ seed1)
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

    reg  [1599:0] st0, st1;                        // two shares of the Keccak state
    reg           ph;                              // permutation sub-cycle: 0 capture (register stage), 1 write back
    reg  [3:0]    fsm;
    reg  [4:0]    rnd_c;
    reg  [1:0]    ret;                             // after the permutation: 0 absorb, 1 block ready, 2 squeeze
    reg  [7:0]    pos, bp, dom_r;
    reg  [15:0]   cnt, nco;
    reg           prng_m;
    reg  [2:0]    widx;
    wire [1599:0] mrnd;
    mask_src u_msk (.clk(clk), .rst_n(rst_n), .m(mrnd));
    wire [1599:0] ko0, ko1;
    keccak_round_m kr0 (.clk(clk), .cap((fsm == S_PERM) & ~ph), .s0(st0), .s1(st1), .r(rnd_c), .m(mrnd), .o0(ko0), .o1(ko1));
    // recombination of the shares, gated BEFORE the XOR
    wire en_h = (fsm == S_SQ);                     // hash to point: squeezed bytes are public
    wire en_n = (fsm == S_BRDY) & ~prng_m;         // nonce: 40 bytes (public once output, derived from the secret seed)
    wire en_r = (fsm == S_BRDY) &  prng_m;         // PRNG: one word of 18 bytes at a time
    (* keep = "true" *) wire [1087:0] gh0 = st0[1087:0] & {1088{en_h}};
    (* keep = "true" *) wire [1087:0] gh1 = st1[1087:0] & {1088{en_h}};
    wire [1087:0] stv_h = gh0 ^ gh1;
    (* keep = "true" *) wire [319:0]  gn0 = st0[319:0] & {320{en_n}};
    (* keep = "true" *) wire [319:0]  gn1 = st1[319:0] & {320{en_n}};
    function [1599:0] ldpub(input [7:0] dm, input [31:0] ct);       // public part of seed || dom || ctr || padding (seed field = 0)
        reg [1599:0] v;
        begin
            v = 1600'd0; v[263:256] = dm; v[295:264] = ct; v[303:296] = 8'h1F; v[8*135 +: 8] = 8'h80;
            ldpub = v;
        end
    endfunction
    wire [1599:0] sd0 = {1344'd0, seed0}, sd1 = {1344'd0, seed1};

    assign in_ready = (fsm == S_ABS);
    assign busy     = (fsm != S_IDLE);
    assign b_rdy    = (fsm == S_BRDY);
    assign nonce_o  = gn0 ^ gn1;
    assign rnd_valid = (fsm == S_BRDY) & prng_m;
    // random words: byte 18k+i is the (17-i)-th byte of word k (big-endian)
    wire [1007:0] wv0, wv1;                        // per share, same byte permutation; only the selected word is recombined
    genvar k, bi;
    generate
        for (k = 0; k < 7; k = k + 1) begin : G_W
            for (bi = 0; bi < 18; bi = bi + 1) begin : G_B
                assign wv0[144*k + 8*(17-bi) +: 8] = st0[8*(18*k+bi) +: 8];
                assign wv1[144*k + 8*(17-bi) +: 8] = st1[8*(18*k+bi) +: 8];
            end
        end
    endgenerate
    (* keep = "true" *) wire [136:0] gr0 = wv0[144*widx +: 137] & {137{en_r}};
    (* keep = "true" *) wire [136:0] gr1 = wv1[144*widx +: 137] & {137{en_r}};
    assign rnd = gr0 ^ gr1;

    wire [15:0] t  = {stv_h[8*bp +: 8], stv_h[8*(bp+8'd1) +: 8]};
    wire        ok = (t < 16'd61445);              // 5q
    wire [15:0] cr = (t >= 4*Q) ? t - 4*Q : (t >= 3*Q) ? t - 3*Q : (t >= 2*Q) ? t - 2*Q : (t >= Q) ? t - Q : t;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fsm <= S_IDLE; out_valid <= 0; out_coef <= 0; out_idx <= 0; h_done <= 0; st0 <= 1600'd0; st1 <= 1600'd0; ph <= 0; rnd_c <= 0; ret <= 0;
            pos <= 0; bp <= 0; dom_r <= 0; cnt <= 0; nco <= 0; prng_m <= 0; widx <= 0; b_ctr_o <= 0;
        end else begin
            out_valid <= 1'b0; h_done <= 1'b0;
            case (fsm)
                S_IDLE: begin
                    if (h_init) begin st0 <= 1600'd0; st1 <= 1600'd0; pos <= 0; fsm <= S_ABS; end
                    else if (b_go) begin
                        st0 <= mrnd ^ ldpub(b_dom, b_ctr) ^ sd0; st1 <= mrnd ^ sd1; dom_r <= b_dom; b_ctr_o <= b_ctr; prng_m <= b_prng; widx <= 0;
                        rnd_c <= 0; ret <= 2'd1; fsm <= S_PERM;
                    end
                end
                S_ABS: begin
                    if (in_valid) begin
                        st0[8*pos +: 8] <= st0[8*pos +: 8] ^ in_byte;
                        if (pos == 8'd135) begin pos <= 0; rnd_c <= 0; ret <= 2'd0; fsm <= S_PERM; end
                        else pos <= pos + 8'd1;
                    end else if (h_fin) begin nco <= ncoef; cnt <= 0; fsm <= S_PAD1; end
                end
                S_PAD1: begin st0[8*pos +: 8] <= st0[8*pos +: 8] ^ 8'h1F; fsm <= S_PAD2; end
                S_PAD2: begin st0[8*135 +: 8] <= st0[8*135 +: 8] ^ 8'h80; rnd_c <= 0; ret <= 2'd2; fsm <= S_PERM; end
                S_PERM: begin
                    if (!ph) ph <= 1'b1;
                    else begin
                        ph <= 1'b0; st0 <= ko0; st1 <= ko1; rnd_c <= rnd_c + 5'd1;
                        if (rnd_c == 5'd23) begin
                            bp <= 0;
                            fsm <= (ret == 2'd0) ? S_ABS : (ret == 2'd1) ? S_BRDY : S_SQ;
                        end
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
                            st0 <= mrnd ^ ldpub(dom_r, b_ctr_o + 32'd1) ^ sd0; st1 <= mrnd ^ sd1; b_ctr_o <= b_ctr_o + 32'd1; widx <= 0;
                            rnd_c <= 0; ret <= 2'd1; fsm <= S_PERM;
                        end else widx <= widx + 3'd1;
                    end
                end
                default: fsm <= S_IDLE;
            endcase
        end
    end
endmodule
