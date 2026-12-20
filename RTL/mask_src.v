// mask_src.v -- PLACEHOLDER source of the fresh masking bits (1600 per cycle) used by keccak_round_m and by the initial sharing.
// 25 independent xorshift64 generators.  This is NOT a true random number generator and NOT cryptographically secure: a deployed
// design must replace it with a TRNG (plus conditioning) of sufficient throughput.  It exists so that the masked datapath can be simulated.
module mask_src (input wire clk, rst_n, output wire [1599:0] m);
    reg [63:0] g [0:24];
    integer k;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (k = 0; k < 25; k = k + 1) g[k] <= 64'h9E3779B97F4A7C15 * (k + 1) + 64'h0123456789ABCDEF;
        end else begin
            for (k = 0; k < 25; k = k + 1) g[k] <= (g[k] ^ (g[k] << 13) ^ ((g[k] ^ (g[k] << 13)) >> 7)) ^ (((g[k] ^ (g[k] << 13)) ^ ((g[k] ^ (g[k] << 13)) >> 7)) << 17);
        end
    end
    genvar i;
    generate for (i = 0; i < 25; i = i + 1) begin : G_M assign m[64*i +: 64] = g[i]; end endgenerate
endmodule
