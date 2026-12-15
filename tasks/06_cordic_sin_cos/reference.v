`timescale 1ns/1ps
// Silicon-Bench 06_cordic_sin_cos -- reference solution.
// Rotation-mode CORDIC: 14 shift-add iterations, one per clock. Angle is
// radians*8192 (signed 16-bit); the unit vector is pre-scaled by S = 2^20 in
// a signed 24-bit datapath. Shifts are arithmetic (floor), bit-identical to
// the Python recurrence in tools/gen_golden.py. All table constants match.
module cordic_sin_cos (
    input  wire              clk,
    input  wire              rst_n,   // asynchronous active-low reset
    input  wire              start,   // pulse while idle (ignored while busy)
    input  wire signed [15:0] angle,  // target angle, radians * 8192
    output wire              busy,    // high from the launch edge until done
    output wire              done,    // single-cycle pulse, results valid
    output wire signed [23:0] x_out,  // ~ K*S*cos(angle/8192), K = 1.646760
    output wire signed [23:0] y_out   // ~ K*S*sin(angle/8192)
);
    localparam [1:0] S_IDLE = 2'd0;
    localparam [1:0] S_RUN  = 2'd1;

    reg [1:0]             state_r;
    reg signed [23:0]     x_r, y_r;
    reg signed [15:0]     z_r;
    reg [3:0]              i_r;
    reg                    done_r;

    // atan(2^-i) * 8192 table (i = 0..13), verbatim from gen_golden.py.
    reg signed [15:0] at_r;
    always @* begin
        case (i_r)
            4'd0:  at_r = 16'sd6434;
            4'd1:  at_r = 16'sd3798;
            4'd2:  at_r = 16'sd2007;
            4'd3:  at_r = 16'sd1019;
            4'd4:  at_r = 16'sd511;
            4'd5:  at_r = 16'sd256;
            4'd6:  at_r = 16'sd128;
            4'd7:  at_r = 16'sd64;
            4'd8:  at_r = 16'sd32;
            4'd9:  at_r = 16'sd16;
            4'd10: at_r = 16'sd8;
            4'd11: at_r = 16'sd4;
            4'd12: at_r = 16'sd2;
            4'd13: at_r = 16'sd1;
            default: at_r = 16'sd0;
        endcase
    end

    wire signed [23:0] x_sh = x_r >>> i_r;   // arithmetic shifts (floor)
    wire signed [23:0] y_sh = y_r >>> i_r;
    wire               pos_z = (z_r >= 16'sd0);

    assign busy  = (state_r != S_IDLE);
    assign done  = done_r;
    assign x_out = x_r;
    assign y_out = y_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= S_IDLE;
            x_r     <= 24'sd0;
            y_r     <= 24'sd0;
            z_r     <= 16'sd0;
            i_r     <= 4'd0;
            done_r  <= 1'b0;
        end else begin
            done_r <= 1'b0;                 // default: single-cycle pulse
            case (state_r)
                S_IDLE: begin
                    if (start) begin
                        x_r     <= 24'sd1048576;   // S = 2^20
                        y_r     <= 24'sd0;
                        z_r     <= angle;
                        i_r     <= 4'd0;
                        state_r <= S_RUN;
                    end
                end
                S_RUN: begin
                    if (pos_z) begin
                        x_r <= x_r - y_sh;
                        y_r <= y_r + x_sh;
                        z_r <= z_r - at_r;
                    end else begin
                        x_r <= x_r + y_sh;
                        y_r <= y_r - x_sh;
                        z_r <= z_r + at_r;
                    end
                    if (i_r == 4'd13) begin
                        i_r     <= 4'd0;
                        state_r <= S_IDLE;
                        done_r  <= 1'b1;
                    end else begin
                        i_r <= i_r + 4'd1;
                    end
                end
                default: state_r <= S_IDLE;
            endcase
        end
    end
endmodule
