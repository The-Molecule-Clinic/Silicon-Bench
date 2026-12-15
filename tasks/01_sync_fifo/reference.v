`timescale 1ns/1ps
// Silicon-Bench 01_sync_fifo -- reference solution
module sync_fifo #(
    parameter DATA_W = 8,
    parameter ADDR_W = 4
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire              wr_en,
    input  wire [DATA_W-1:0] wr_data,
    input  wire              rd_en,
    output reg  [DATA_W-1:0] rd_data,
    output wire              full,
    output wire              empty,
    output wire [ADDR_W:0]   level
);
    localparam [ADDR_W:0] DEPTH = {1'b1, {ADDR_W{1'b0}}}; // 2**ADDR_W

    reg [DATA_W-1:0] mem [0:DEPTH-1];
    reg [ADDR_W-1:0] wptr;
    reg [ADDR_W-1:0] rptr;
    reg [ADDR_W:0]   count;

    wire do_write = wr_en && !full;
    wire do_read  = rd_en && !empty;

    assign full  = (count == DEPTH);
    assign empty = (count == {(ADDR_W + 1){1'b0}});
    assign level = count;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wptr    <= {ADDR_W{1'b0}};
            rptr    <= {ADDR_W{1'b0}};
            count   <= {(ADDR_W + 1){1'b0}};
            rd_data <= {DATA_W{1'b0}};
        end else begin
            if (do_write) begin
                mem[wptr] <= wr_data;
                wptr      <= wptr + 1'b1; // wraps naturally at 2**ADDR_W
            end
            if (do_read) begin
                rd_data <= mem[rptr];
                rptr    <= rptr + 1'b1;
            end
            if (do_write && !do_read)
                count <= count + 1'b1;
            else if (!do_write && do_read)
                count <= count - 1'b1;
        end
    end
endmodule
