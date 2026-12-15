`timescale 1ns/1ps
// Silicon-Bench 08_axi4_lite_slave -- 100% self-checking testbench.
// Protocol-level shadow model: directed transactions (full/partial/zero
// strobes, split AW/W ordering, unmapped and unaligned accesses) are checked
// against an embedded expected-value model and full channel handshakes.
// Prints PASS on success; any mismatch or timeout ends with $fatal(1, ...).
module tb;
    localparam SIM_LIMIT = 200000; // ns watchdog

    reg         clk;
    reg         rst_n;
    reg  [7:0]  awaddr, araddr;
    reg         awvalid, wvalid, bready, arvalid, rready;
    reg  [31:0] wdata;
    reg  [3:0]  wstrb;
    wire        awready, wready;
    wire [1:0]  bresp;
    wire        bvalid;
    wire        arready;
    wire [31:0] rdata;
    wire [1:0]  rresp;
    wire        rvalid;

    axi4_lite_slave dut (
        .clk(clk), .rst_n(rst_n),
        .awaddr(awaddr), .awvalid(awvalid), .awready(awready),
        .wdata(wdata), .wstrb(wstrb), .wvalid(wvalid), .wready(wready),
        .bresp(bresp), .bvalid(bvalid), .bready(bready),
        .araddr(araddr), .arvalid(arvalid), .arready(arready),
        .rdata(rdata), .rresp(rresp), .rvalid(rvalid), .rready(rready)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    integer errors;
    reg [31:0] shadow [0:3];
    reg [31:0] rd;      // last read data
    reg [1:0]  rrsp;    // last read response
    reg [1:0]  wrsp;    // last write response

    function [31:0] merge_b(input [31:0] cur, input [31:0] data,
                            input [3:0] strb);
        begin
            merge_b = { (strb[3] ? data[31:24] : cur[31:24]),
                        (strb[2] ? data[23:16] : cur[23:16]),
                        (strb[1] ? data[15:8]  : cur[15:8]),
                        (strb[0] ? data[7:0]   : cur[7:0]) };
        end
    endfunction

    task chk(input [31:0] got, input [31:0] exp, input integer id);
        begin
            if (got !== exp) begin
                $display("ERR check%0d: got %h expected %h", id, got, exp);
                errors = errors + 1;
            end
        end
    endtask

    task chk2(input [1:0] got, input [1:0] exp, input integer id);
        begin
            if (got !== exp) begin
                $display("ERR check%0d: resp=%b expected %b", id, got, exp);
                errors = errors + 1;
            end
        end
    endtask

    // Simultaneous AW+W write with full channel handshakes.
    task axi_write(input [7:0] addr, input [31:0] data, input [3:0] strb);
        begin
            awaddr = addr; awvalid = 1'b1;
            wdata  = data; wstrb   = strb; wvalid = 1'b1;
            @(posedge clk); #1;            // AW accepted on this edge
            awvalid = 1'b0;                // W beat still pending
            if (wready !== 1'b1) begin     // W channel armed after AW latch
                $display("ERR write %h: wready low after AW accept", addr);
                errors = errors + 1;
            end
            @(posedge clk); #1;            // W consumed, B registered
            wvalid = 1'b0; wstrb = 4'h0; wdata = 32'd0;
            if (bvalid !== 1'b1) begin
                $display("ERR write %h: bvalid missing after W beat", addr);
                errors = errors + 1;
            end
            wrsp = bresp;
            bready = 1'b1;
            @(posedge clk); #1;            // B handshake completes
            bready = 1'b0;
            if (bvalid !== 1'b0) begin
                $display("ERR write %h: bvalid stuck after handshake", addr);
                errors = errors + 1;
            end
        end
    endtask

    // Split ordering: AW first, idle gap, then W.
    task axi_write_split(input [7:0] addr, input [31:0] data,
                         input [3:0] strb);
        begin
            awaddr = addr; awvalid = 1'b1;
            @(posedge clk); #1;            // AW accepted
            awvalid = 1'b0;
            if (wready !== 1'b1) begin     // W channel armed, AW latched
                $display("ERR split write %h: wready low after AW accept", addr);
                errors = errors + 1;
            end
            repeat (2) begin @(posedge clk); #1; end   // W not yet present
            wdata = data; wstrb = strb; wvalid = 1'b1;
            @(posedge clk); #1;            // W consumed, B registered
            wvalid = 1'b0; wstrb = 4'h0; wdata = 32'd0;
            if (bvalid !== 1'b1) begin
                $display("ERR split write %h: bvalid missing", addr);
                errors = errors + 1;
            end
            wrsp = bresp;
            bready = 1'b1;
            @(posedge clk); #1;            // B handshake completes
            bready = 1'b0;
            if (bvalid !== 1'b0) begin
                $display("ERR split write %h: bvalid stuck", addr);
                errors = errors + 1;
            end
        end
    endtask

    task axi_read(input [7:0] addr);
        begin
            araddr = addr; arvalid = 1'b1;
            @(posedge clk); #1;            // AR accepted
            arvalid = 1'b0;
            @(posedge clk); #1;            // R data registered
            if (rvalid !== 1'b1) begin
                $display("ERR read %h: rvalid missing", addr);
                errors = errors + 1;
            end
            rd   = rdata;
            rrsp = rresp;
            rready = 1'b1;
            @(posedge clk); #1;            // R handshake completes
            rready = 1'b0;
            if (rvalid !== 1'b0) begin
                $display("ERR read %h: rvalid stuck after handshake", addr);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 1'b0;
        awvalid = 1'b0; wvalid = 1'b0; bready = 1'b0;
        arvalid = 1'b0; rready = 1'b0;
        awaddr = 8'd0; araddr = 8'd0; wdata = 32'd0; wstrb = 4'd0;
        shadow[0] = 32'h00000000;
        shadow[1] = 32'hFFFFFFFF;
        shadow[2] = 32'h12345678;
        shadow[3] = 32'h9ABCDEF0;
        repeat (3) @(posedge clk);
        #1;
        if (awready !== 1'b1 || arready !== 1'b1 ||
            bvalid !== 1'b0 || rvalid !== 1'b0) begin
            $display("ERR: idle channel handshakes wrong after reset");
            errors = errors + 1;
        end
        rst_n = 1'b1;                      // released just after an edge

        // 1. reset-value readback of the whole map
        axi_read(8'h00); chk(rd, shadow[0], 1); chk2(rrsp, 2'b00, 1);
        axi_read(8'h04); chk(rd, shadow[1], 2); chk2(rrsp, 2'b00, 2);
        axi_read(8'h08); chk(rd, shadow[2], 3); chk2(rrsp, 2'b00, 3);
        axi_read(8'h0C); chk(rd, shadow[3], 4); chk2(rrsp, 2'b00, 4);

        // 2. full-word write + readback
        axi_write(8'h00, 32'hDEADBEEF, 4'hF);
        chk2(wrsp, 2'b00, 5);
        shadow[0] = merge_b(shadow[0], 32'hDEADBEEF, 4'hF);
        axi_read(8'h00); chk(rd, shadow[0], 6); chk2(rrsp, 2'b00, 6);

        // 3. partial strobes: low bytes, then high bytes
        axi_write(8'h04, 32'h11223344, 4'b0011);
        chk2(wrsp, 2'b00, 7);
        shadow[1] = merge_b(shadow[1], 32'h11223344, 4'b0011);
        axi_read(8'h04); chk(rd, shadow[1], 8); chk2(rrsp, 2'b00, 8);

        axi_write(8'h04, 32'h99887766, 4'b1100);
        chk2(wrsp, 2'b00, 9);
        shadow[1] = merge_b(shadow[1], 32'h99887766, 4'b1100);
        axi_read(8'h04); chk(rd, shadow[1], 10); chk2(rrsp, 2'b00, 10);

        // 4. zero strobe: OKAY, register unchanged
        axi_write(8'h08, 32'hFFFFFFFF, 4'b0000);
        chk2(wrsp, 2'b00, 11);
        shadow[2] = merge_b(shadow[2], 32'hFFFFFFFF, 4'b0000);
        axi_read(8'h08); chk(rd, shadow[2], 12); chk2(rrsp, 2'b00, 12);

        // 5. split AW/W ordering
        axi_write_split(8'h0C, 32'h5A5AF00D, 4'hF);
        chk2(wrsp, 2'b00, 13);
        shadow[3] = merge_b(shadow[3], 32'h5A5AF00D, 4'hF);
        axi_read(8'h0C); chk(rd, shadow[3], 14); chk2(rrsp, 2'b00, 14);

        // 6. unmapped access: SLVERR, no state change
        axi_write(8'h10, 32'h12345678, 4'hF);
        chk2(wrsp, 2'b01, 15);
        axi_read(8'h10); chk(rd, 32'd0, 16); chk2(rrsp, 2'b01, 16);

        // 7. unaligned access: SLVERR, no state change
        axi_write(8'h05, 32'hAAAAAAAA, 4'hF);
        chk2(wrsp, 2'b01, 17);
        axi_read(8'h03); chk(rd, 32'd0, 18); chk2(rrsp, 2'b01, 18);

        // 8. final readback of the whole map against the shadow model
        axi_read(8'h00); chk(rd, shadow[0], 19); chk2(rrsp, 2'b00, 19);
        axi_read(8'h04); chk(rd, shadow[1], 20); chk2(rrsp, 2'b00, 20);
        axi_read(8'h08); chk(rd, shadow[2], 21); chk2(rrsp, 2'b00, 21);
        axi_read(8'h0C); chk(rd, shadow[3], 22); chk2(rrsp, 2'b00, 22);

        if (errors == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d errors", errors);
            $fatal(1, "tb: self-check failed with %0d errors", errors);
        end
        $finish;
    end
endmodule
