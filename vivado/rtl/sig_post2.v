// sig_post2.v -- signature post-processing: rounding of the iFFT outputs, squared norm, Falcon compression of s2.
// One value per accepted input cycle (in_valid & in_ready).  Two passes per attempt, mode static during a pass:
//   mode 0: s2 (coefficients 0..n-1 in order): range check |s2| <= 2047, Falcon compression (sign, 7 low bits, unary high part), norm
//   mode 1: s1 (any order): norm only
// Timing hardening: the drain of the bit buffer takes exactly DRN = 4 cycles per coefficient (3 byte slots + 1 exit slot), whatever the
// value, so that the duration of a pass does not depend on the coefficients of s2, including those of rejected attempts (never published).
// The bit buffer holds < 8 bits before a coefficient and a code word has at most 24 bits, hence at most 3 bytes leave per coefficient.
// s_raw = Q.(42-SC) fixed-point word of the iFFT; integer value = (s_raw + 2^(SH-1)) >>> SH, SH = 42 - SC.
// pass_done pulses at the end of each pass (in_last accepted and, for mode 0, the last byte flushed).
// After the s1 pass: norm_ok = (sum of both squared norms <= beta2) and no |value| >= 2^14; comp_ok = no range / length violation.
// ob_* : compressed bytes (byte index ob_idx, first byte = index 0); the consumer memory must be zero-filled from ob_cnt on.
module sig_post2 #(parameter SH = 31)(
    input  wire        clk, rst_n,
    input  wire        clear,
    input  wire        mode,
    input  wire [31:0] beta2,
    input  wire [15:0] nbytes_max,
    input  wire        in_valid,
    input  wire signed [63:0] s_raw,
    input  wire        in_last,
    output wire        in_ready,
    output reg         ob_valid,
    output reg  [7:0]  ob_data,
    output reg  [15:0] ob_idx,
    output reg         pass_done, norm_ok, comp_ok,
    output wire [15:0] ob_cnt
);
    localparam [1:0] S_IN = 0, S_DR = 1, S_FL = 2, S_FIN = 3;
    reg [1:0]  fsm;
    assign in_ready = (fsm == S_IN);

    wire signed [64:0] r  = {s_raw[63], s_raw} + (65'sd1 <<< (SH-1));
    wire signed [64:0] v  = r >>> SH;
    wire big = (v > 65'sd16383) || (v < -65'sd16383);
    wire signed [15:0] w  = v[15:0];
    wire [15:0] a   = (w < 0) ? -w : w;
    wire        sg  = (w < 0);
    wire        c_ok = ~big && (a <= 16'd2047);
    wire [3:0]  kk  = a[10:7];
    wire [6:0]  lo  = a[6:0];
    wire [4:0]  cl  = 5'd9 + kk;
    wire [23:0] cw  = ({23'd0, sg} << (8 + kk)) | ({17'd0, lo} << (1 + kk)) | 24'd1;
    wire [31:0] sq  = w * w;

    reg [47:0] buf_r;  reg [6:0] bl;  reg [15:0] cnt;  reg [47:0] acc;
    assign ob_cnt   = cnt;
    reg big_seen, comp_bad, pend_last;
    reg [1:0] dc;                                           // drain slot counter (fixed latency)
    wire [47:0] buf_n = (buf_r << cl) | {24'd0, cw};

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            fsm <= S_IN; ob_valid <= 0; ob_data <= 0; ob_idx <= 0; pass_done <= 0; norm_ok <= 0; comp_ok <= 0;
            buf_r <= 0; bl <= 0; cnt <= 0; acc <= 0; big_seen <= 0; comp_bad <= 0; pend_last <= 0; dc <= 0;
        end else begin
            ob_valid <= 0; pass_done <= 0;
            if (clear) begin
                fsm <= S_IN; buf_r <= 0; bl <= 0; cnt <= 0; acc <= 0; big_seen <= 0; comp_bad <= 0; pend_last <= 0; dc <= 0;
            end else case (fsm)
                S_IN: if (in_valid) begin
                    acc      <= acc + {16'd0, sq};
                    big_seen <= big_seen | big;
                    pend_last <= in_last;
                    if (!mode) begin
                        comp_bad <= comp_bad | ~c_ok;
                        buf_r    <= buf_n;
                        bl       <= bl + {2'd0, cl};
                        fsm      <= S_DR;
                    end else if (in_last) fsm <= S_FIN;
                end
                S_DR: begin
                    dc <= dc + 2'd1;
                    if (dc == 2'd3) begin                           // exit slot: always taken after exactly 4 cycles
                        dc  <= 2'd0;
                        fsm <= pend_last ? S_FL : S_IN;
                    end else if (bl >= 7'd8) begin                  // byte slot (idle when nothing to emit)
                        if (cnt < nbytes_max) begin ob_valid <= 1; ob_data <= buf_r[bl-7'd8 +: 8]; ob_idx <= cnt; end
                        else comp_bad <= 1;
                        cnt <= cnt + 16'd1; bl <= bl - 7'd8;
                    end
                end
                S_FL: begin                                         // flush the last partial byte, zero-padded on the right
                    if (bl != 0) begin
                        if (cnt < nbytes_max) begin ob_valid <= 1; ob_data <= (buf_r << (7'd8 - bl)); ob_idx <= cnt; end
                        else comp_bad <= 1;
                        cnt <= cnt + 16'd1;
                    end
                    fsm <= S_FIN;
                end
                S_FIN: begin
                    norm_ok   <= ~big_seen & (acc <= {16'd0, beta2});
                    comp_ok   <= ~comp_bad;
                    pass_done <= 1;
                    fsm       <= S_IN;
                end
            endcase
        end
    end
endmodule
