`timescale 1ns/1ps
// Silicon-Bench 02_uart_tx -- reference solution
module uart_tx (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        start,
    input  wire [7:0]  tx_data,
    input  wire [15:0] baud_div,
    output reg         tx_busy,
    output reg         tx_line
);
    // bit_idx: 0 = start-bit interval, 1..8 = data intervals, 9 = stop interval
    reg [3:0]  bit_idx;
    reg [15:0] bcount;
    reg [7:0]  shifter;

    wire launch = start && !tx_busy;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_busy <= 1'b0;
            tx_line <= 1'b1;
            bit_idx <= 4'd0;
            bcount  <= 16'd0;
            shifter <= 8'd0;
        end else if (launch) begin
            tx_busy <= 1'b1;
            tx_line <= 1'b0;               // start bit
            shifter <= tx_data;
            bit_idx <= 4'd0;
            bcount  <= 16'd0;
        end else if (tx_busy) begin
            if (bcount == baud_div - 16'd1) begin
                bcount <= 16'd0;
                if (bit_idx <= 4'd7) begin
                    tx_line <= shifter[0]; // data bit, LSB first
                    shifter <= {1'b0, shifter[7:1]};
                    bit_idx <= bit_idx + 4'd1;
                end else if (bit_idx == 4'd8) begin
                    tx_line <= 1'b1;       // stop-bit interval begins
                    bit_idx <= 4'd9;
                end else begin
                    tx_line <= 1'b1;
                    tx_busy <= 1'b0;       // frame end: exactly 10*H cycles
                    bit_idx <= 4'd0;
                end
            end else begin
                bcount <= bcount + 16'd1;
            end
        end
    end
endmodule
