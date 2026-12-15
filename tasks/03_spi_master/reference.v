`timescale 1ns/1ps
// Silicon-Bench 03_spi_master -- reference solution
module spi_master #(
    parameter integer CLK_DIV = 8
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,
    input  wire [7:0] tx_data,
    output reg        busy,
    output reg        sclk,
    output reg        mosi,
    input  wire       miso,
    output reg  [7:0] rx_data
);
    reg [31:0] divcnt;
    reg [3:0]  bitcnt;
    reg [7:0]  sh_rx;

    wire launch  = start && !busy;
    wire [31:0] divmax = CLK_DIV - 32'd1;
    wire [2:0]  nx_idx = 3'd6 - bitcnt[2:0];   // next MOSI bit index (falls 0..6)

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy    <= 1'b0;
            sclk    <= 1'b0;
            mosi    <= 1'b0;
            rx_data <= 8'd0;
            divcnt  <= 32'd0;
            bitcnt  <= 4'd0;
            sh_rx   <= 8'd0;
        end else if (launch) begin
            busy    <= 1'b1;
            mosi    <= tx_data[7];
            sclk    <= 1'b0;
            divcnt  <= 32'd0;
            bitcnt  <= 4'd0;
            sh_rx   <= 8'd0;
        end else if (busy) begin
            if (divcnt == divmax) begin
                divcnt <= 32'd0;
                if (!sclk) begin
                    // SCLK rising edge: sample MISO (CPHA=0)
                    sclk  <= 1'b1;
                    sh_rx <= {sh_rx[6:0], miso};
                end else if (bitcnt == 4'd7) begin
                    // final falling edge: frame complete, rx_data valid
                    sclk    <= 1'b0;
                    mosi    <= 1'b0;
                    busy    <= 1'b0;
                    rx_data <= sh_rx;
                end else begin
                    // falling edge: drive next MOSI bit (MSB-first)
                    sclk   <= 1'b0;
                    mosi   <= tx_data[nx_idx];
                    bitcnt <= bitcnt + 4'd1;
                end
            end else begin
                divcnt <= divcnt + 32'd1;
            end
        end
    end
endmodule
