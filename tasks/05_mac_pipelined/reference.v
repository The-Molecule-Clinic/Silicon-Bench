`timescale 1ns/1ps
// Silicon-Bench 05_mac_pipelined -- reference solution
// Stage 1 registers the sign-extended 20x20 product plus v/c; stage 2
// accumulates with clear-priority and a sticky out-of-range flag. sat is a
// pure combinational clamp of acc. All constants match tools/gen_golden.py.
module mac_pipelined (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [19:0]  a,
    input  wire [19:0]  b,
    input  wire         v,
    input  wire         c,
    output wire [39:0]  acc,
    output wire [19:0]  sat,
    output wire         ovf,
    output wire         vld
);
    // ---- stage 1: product + control registers ----
    wire signed [39:0] a_s    = {{20{a[19]}}, a};   // sign-extend to 40 bits
    wire signed [39:0] b_s    = {{20{b[19]}}, b};
    wire signed [39:0] prod_w = a_s * b_s;          // exact for 20x20 signed

    reg signed [39:0] p_r;
    reg               v1_r;
    reg               c1_r;

    // ---- stage 2: accumulator + sticky overflow ----
    reg signed [39:0] acc_r;
    reg               ovf_r;

    wire signed [39:0] lim_hi = 40'sd524287;
    wire signed [39:0] lim_lo = ~lim_hi;            // -524288 (bit complement)
    wire signed [39:0] sum_n  = acc_r + p_r;        // wraps modulo 2^40
    wire               oor_n  = (sum_n > lim_hi) || (sum_n < lim_lo);

    assign acc = acc_r;
    assign sat = (acc_r > lim_hi) ? 20'd524287 :
                 ((acc_r < lim_lo) ? lim_lo[19:0] : acc_r[19:0]);
    assign ovf = ovf_r;
    assign vld = v1_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            p_r  <= 40'sd0;
            v1_r <= 1'b0;
            c1_r <= 1'b0;
        end else begin
            p_r  <= prod_w;
            v1_r <= v;
            c1_r <= c;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            acc_r <= 40'sd0;
            ovf_r <= 1'b0;
        end else if (c1_r) begin
            acc_r <= 40'sd0;
            ovf_r <= 1'b0;
        end else if (v1_r) begin
            acc_r <= sum_n;
            ovf_r <= ovf_r | oor_n;
        end
    end
endmodule
