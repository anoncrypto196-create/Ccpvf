// keccak_round.v -- one round of Keccak-f[1600], combinational (theta, rho, pi, chi, iota).
// s: state, lane i = s[64*i +: 64] with i = x + 5*y, little-endian bytes (byte b = s[8*b +: 8]).  r: round index 0..23.
module keccak_round (
    input  wire [1599:0] s,
    input  wire [4:0]    r,
    output wire [1599:0] o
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
    // rotation offset of lane x+5y
    function integer rho(input integer i);
        case (i)
            0: rho=0;  1: rho=1;  2: rho=62; 3: rho=28; 4: rho=27;
            5: rho=36; 6: rho=44; 7: rho=6;  8: rho=55; 9: rho=20;
            10: rho=3; 11: rho=10; 12: rho=43; 13: rho=25; 14: rho=39;
            15: rho=41; 16: rho=45; 17: rho=15; 18: rho=21; 19: rho=8;
            20: rho=18; 21: rho=2; 22: rho=61; 23: rho=56; 24: rho=14;
            default: rho=0;
        endcase
    endfunction

    wire [319:0]  c, d;           // column parities and theta offsets
    wire [1599:0] t, b, ch;       // after theta, after rho/pi, after chi
    genvar x, y, i;
    generate
        for (x = 0; x < 5; x = x + 1) begin : G_C
            assign c[64*x +: 64] = s[64*x +: 64] ^ s[64*(x+5) +: 64] ^ s[64*(x+10) +: 64] ^ s[64*(x+15) +: 64] ^ s[64*(x+20) +: 64];
        end
        for (x = 0; x < 5; x = x + 1) begin : G_D
            wire [63:0] cp = c[64*((x+1)%5) +: 64];
            assign d[64*x +: 64] = c[64*((x+4)%5) +: 64] ^ {cp[62:0], cp[63]};
        end
        for (i = 0; i < 25; i = i + 1) begin : G_T
            assign t[64*i +: 64] = s[64*i +: 64] ^ d[64*(i%5) +: 64];
        end
        for (x = 0; x < 5; x = x + 1) begin : G_RX
            for (y = 0; y < 5; y = y + 1) begin : G_RY
                localparam integer RR = rho(x + 5*y);
                wire [63:0] a = t[64*(x+5*y) +: 64];
                if (RR == 0) begin : G_Z
                    assign b[64*(y + 5*((2*x+3*y)%5)) +: 64] = a;
                end else begin : G_NZ
                    assign b[64*(y + 5*((2*x+3*y)%5)) +: 64] = {a[63-RR:0], a[63:64-RR]};
                end
            end
        end
        for (y = 0; y < 5; y = y + 1) begin : G_CY
            for (x = 0; x < 5; x = x + 1) begin : G_CX
                assign ch[64*(x+5*y) +: 64] = b[64*(x+5*y) +: 64] ^ (~b[64*((x+1)%5+5*y) +: 64] & b[64*((x+2)%5+5*y) +: 64]);
            end
        end
    endgenerate
    assign o = {ch[1599:64], ch[63:0] ^ rc(r)};
endmodule
