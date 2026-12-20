// keccak_lin.v -- linear layers of one Keccak-f[1600] round (theta, rho, pi), combinational.  Same lane convention as keccak_round.v.
// Linear, hence applied independently to each share of a masked state.
module keccak_lin (
    input  wire [1599:0] s,
    output wire [1599:0] b
);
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

    wire [319:0]  c, d;
    wire [1599:0] t;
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
    endgenerate
endmodule
