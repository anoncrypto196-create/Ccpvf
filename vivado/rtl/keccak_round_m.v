// keccak_round_m.v -- one round of Keccak-f[1600] on a 2-share Boolean-masked state (first-order, domain-oriented masking).
// state = s0 ^ s1.  theta/rho/pi are linear and act on each share; chi uses one DOM-independent AND per output bit with a fresh
// random bit (m, 1600 bits per round); iota is added to share 0 only.
// Two cycles per round:  cap = 1 : the linearly transformed shares L0, L1 and the cross-domain terms C0, C1 (each XORed with the
// fresh mask m before the register) are registered;  cap = 0 : o0, o1 = chi output from the registers (inner-domain terms use one share only).
// Security note: first-order DOM argument only; no formal verification and no leakage evaluation were done (see SCA_AUDIT.md).
module keccak_round_m (
    input  wire          clk,
    input  wire          cap,
    input  wire [1599:0] s0, s1,
    input  wire [4:0]    r,
    input  wire [1599:0] m,
    output wire [1599:0] o0, o1
);
    function [63:0] rc(input [4:0] rr);
        case (rr)
            5'd0:  rc = 64'h0000000000000001; 5'd1:  rc = 64'h0000000000008082;
            5'd2:  rc = 64'h800000000000808A; 5'd3:  rc = 64'h8000000080008000;
            5'd4:  rc = 64'h000000000000808B; 5'd5:  rc = 64'h0000000080000001;
            5'd6:  rc = 64'h8000000080008081; 5'd7:  rc = 64'h8000000000008009;
            5'd8:  rc = 64'h000000000000008A; 5'd9:  rc = 64'h0000000000000088;
            5'd10: rc = 64'h0000000080008009; 5'd11: rc = 64'h000000008000000A;
            5'd12: rc = 64'h000000008000808B; 5'd13: rc = 64'h800000000000008B;
            5'd14: rc = 64'h8000000000008089; 5'd15: rc = 64'h8000000000008003;
            5'd16: rc = 64'h8000000000008002; 5'd17: rc = 64'h8000000000000080;
            5'd18: rc = 64'h000000000000800A; 5'd19: rc = 64'h800000008000000A;
            5'd20: rc = 64'h8000000080008081; 5'd21: rc = 64'h8000000000008080;
            5'd22: rc = 64'h0000000080000001; 5'd23: rc = 64'h8000000080008008;
            default: rc = 64'h0;
        endcase
    endfunction
    wire [1599:0] b0, b1;
    keccak_lin u_l0 (.s(s0), .b(b0));
    keccak_lin u_l1 (.s(s1), .b(b1));
    reg [1599:0] L0, L1, C0, C1;
    wire [1599:0] x0, x1;     // cross-domain terms before the register
    wire [1599:0] ch0, ch1;
    genvar x, y;
    generate
        for (y = 0; y < 5; y = y + 1) begin : G_Y
            for (x = 0; x < 5; x = x + 1) begin : G_X
                localparam integer I0 = x + 5*y, I1 = (x+1)%5 + 5*y, I2 = (x+2)%5 + 5*y;
                assign x0[64*I0 +: 64] = (~b0[64*I1 +: 64]) & b1[64*I2 +: 64] ^ m[64*I0 +: 64];
                assign x1[64*I0 +: 64] =   b1[64*I1 +: 64]  & b0[64*I2 +: 64] ^ m[64*I0 +: 64];
                assign ch0[64*I0 +: 64] = L0[64*I0 +: 64] ^ ((~L0[64*I1 +: 64]) & L0[64*I2 +: 64]) ^ C0[64*I0 +: 64];
                assign ch1[64*I0 +: 64] = L1[64*I0 +: 64] ^ (  L1[64*I1 +: 64]  & L1[64*I2 +: 64]) ^ C1[64*I0 +: 64];
            end
        end
    endgenerate
    always @(posedge clk) if (cap) begin L0 <= b0; L1 <= b1; C0 <= x0; C1 <= x1; end
    assign o0 = {ch0[1599:64], ch0[63:0] ^ rc(r)};
    assign o1 = ch1;
endmodule
