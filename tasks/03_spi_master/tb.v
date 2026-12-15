`timescale 1ns/1ps
// Silicon-Bench 03_spi_master -- 100% self-checking testbench (loopback).
// Prints PASS on success; any mismatch or timeout ends with $fatal(1, ...).
module tb;
    localparam D         = 4;          // CLK_DIV
    localparam SIM_LIMIT = 100000;     // ns watchdog

    reg         clk;
    reg         rst_n;
    reg         start;
    reg  [7:0]  tx_data;
    wire        busy;
    wire        sclk;
    wire        mosi;
    wire        miso;
    wire [7:0]  rx_data;

    spi_master #(.CLK_DIV(D)) dut (
        .clk(clk), .rst_n(rst_n), .start(start), .tx_data(tx_data),
        .busy(busy), .sclk(sclk), .mosi(mosi), .miso(miso), .rx_data(rx_data)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // free-running clk-edge counter (posedge index since reset)
    reg [31:0] cyc;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) cyc <= 32'd0;
        else        cyc <= cyc + 32'd1;

    // MOSI -> MISO loopback with one clk of delay (safe: MOSI only changes
    // on SCLK falling edges, D/2 clks before each rising-edge sample)
    reg miso_d;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) miso_d <= 1'b0;
        else        miso_d <= mosi;
    assign miso = miso_d;

    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    integer errors, h, t0c, target;

    // One transfer: walk the 16 half-period boundaries in timeline order.
    // Boundary h ends at t0+(h+1)*D: even h -> SCLK rise, odd h -> fall.
    task do_transfer(input [7:0] data, input integer tag);
        begin
            @(negedge clk); start = 1'b1; tx_data = data;
            @(negedge clk); start = 1'b0; t0c = cyc;  // t0 = posedge just before
            if (busy !== 1'b1) begin $display("ERR[%0d]: busy not set at t0", tag); errors = errors + 1; end
            if (sclk !== 1'b0) begin $display("ERR[%0d]: sclk!=0 at t0", tag); errors = errors + 1; end
            if (mosi !== data[7]) begin $display("ERR[%0d]: first MOSI bit wrong", tag); errors = errors + 1; end
            for (h = 0; h < 16; h = h + 1) begin
                target = t0c + (h + 1) * D;
                while (cyc != target) @(negedge clk);
                if (h % 2 == 0) begin
                    // SCLK rising edge: SCLK high, MOSI holds bit (7 - h/2)
                    if (sclk !== 1'b1) begin
                        $display("ERR[%0d]: sclk low at rise %0d", tag, h / 2); errors = errors + 1;
                    end
                    if (mosi !== data[7 - h / 2]) begin
                        $display("ERR[%0d]: mosi bit %0d wrong (got %b exp %b)",
                                 tag, h / 2, mosi, data[7 - h / 2]);
                        errors = errors + 1;
                    end
                end else if (h < 15) begin
                    if (sclk !== 1'b0) begin $display("ERR[%0d]: sclk high at fall %0d", tag, h); errors = errors + 1; end
                    if (busy !== 1'b1) begin $display("ERR[%0d]: busy dropped early", tag); errors = errors + 1; end
                end else begin
                    // final boundary: frame over
                    if (sclk !== 1'b0) begin $display("ERR[%0d]: sclk not idle", tag); errors = errors + 1; end
                    if (busy !== 1'b0) begin $display("ERR[%0d]: busy stuck", tag); errors = errors + 1; end
                    if (mosi !== 1'b0) begin $display("ERR[%0d]: mosi not idle", tag); errors = errors + 1; end
                    if (rx_data !== data) begin
                        $display("ERR[%0d]: rx_data got=%h exp=%h", tag, rx_data, data);
                        errors = errors + 1;
                    end
                end
                if (h == 3 && tag == 1) begin
                    // spurious start while busy must be ignored
                    start = 1'b1;
                    @(negedge clk);
                    start = 1'b0;
                    if (busy !== 1'b1) begin $display("ERR: spurious start killed frame"); errors = errors + 1; end
                end
            end
        end
    endtask

    initial begin
        errors = 0; rst_n = 1'b0; start = 1'b0; tx_data = 8'h00;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
        if (busy !== 1'b0 || sclk !== 1'b0 || mosi !== 1'b0) begin
            $display("ERR: idle outputs wrong after reset"); errors = errors + 1;
        end

        do_transfer(8'hA5, 1);   // transfer 1 (with spurious-start injection)
        do_transfer(8'h3C, 2);   // transfer 2

        if (errors == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d errors", errors);
            $fatal(1, "tb: self-check failed with %0d errors", errors);
        end
        $finish;
    end
endmodule
