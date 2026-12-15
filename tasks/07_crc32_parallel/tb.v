`timescale 1ns/1ps
// Silicon-Bench 07_crc32_parallel -- 100% self-checking testbench.
// Replays two zlib-verified messages from embedded MSB-first golden arrays
// (verbatim from tools/gen_golden.py). Includes a trailing idle-hold beat
// with scrambled word (must be ignored) and a mid-sim async reset re-seed.
// Prints PASS on success; any mismatch or timeout ends with $fatal(1, ...).
module tb;
    localparam SIM_LIMIT = 100000; // ns watchdog

    reg         clk;
    reg         rst_n;
    reg         v;
    reg  [31:0] word;
    wire [31:0] crc;
    wire [31:0] crc_fin;

    crc32_parallel dut (
        .clk(clk), .rst_n(rst_n), .v(v), .word(word),
        .crc(crc), .crc_fin(crc_fin)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    integer errors;
    integer k;

    // ---- phase A goldens (b"123456789\x00\x00\x00"), MSB-first ----
    wire [127:0] IW_A = {32'h00000000, 32'h00000039, 32'h38373635, 32'h34333231};
    wire [3:0]   IV_A = {1'b0, 1'b1, 1'b1, 1'b1};
    wire [127:0] IE_A = {32'h882AA7CB, 32'h882AA7CB, 32'h651F2550, 32'h641C1F5C};
    localparam [31:0] IF_A = 32'h77D55834;
    // ---- phase B goldens (b"\x00"*8), MSB-first ----
    wire [95:0] IW_B = {32'h00000000, 32'h00000000, 32'h00000000};
    wire [2:0]  IV_B = {1'b0, 1'b1, 1'b1};
    wire [95:0] IE_B = {32'h9ADD2096, 32'h9ADD2096, 32'hDEBB20E3};
    localparam [31:0] IF_B = 32'h6522DF69;

    // Drive one beat and compare the raw crc against the golden array.
    task beat(input [31:0] w, input valid, input [31:0] exp_crc);
        begin
            word = w;
            v    = valid;
            @(posedge clk); #1;
            if (crc !== exp_crc) begin
                $display("ERR beat: crc=%h expected %h (v=%b w=%h)",
                         crc, exp_crc, valid, w);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 1'b0; v = 1'b0; word = 32'd0;
        repeat (3) @(posedge clk);
        #1;
        if (crc !== 32'hFFFFFFFF) begin
            $display("ERR: reset seed wrong: crc=%h", crc);
            errors = errors + 1;
        end
        if (crc_fin !== 32'h00000000) begin
            $display("ERR: crc_fin during reset wrong: %h", crc_fin);
            errors = errors + 1;
        end
        rst_n = 1'b1;                        // released just after an edge

        // phase A: 3 data beats, then a trailing idle-hold beat whose
        // scrambled word must be ignored. Arrays are printed with the LAST
        // beat in the MSB slot, so beat k lives at bit/slice index k.
        for (k = 0; k < 4; k = k + 1) begin
            if (IV_A[k] == 1'b0)
                beat(32'hA5A5A5A5, 1'b0, IE_A[k * 32 +: 32]);
            else
                beat(IW_A[k * 32 +: 32], 1'b1, IE_A[k * 32 +: 32]);
        end
        if (crc_fin !== IF_A) begin
            $display("ERR phase A: crc_fin=%h expected %h", crc_fin, IF_A);
            errors = errors + 1;
        end

        // mid-sim async reset: raw register must re-seed.
        rst_n = 1'b0; v = 1'b0; word = 32'd0;
        repeat (2) @(posedge clk);
        #1;
        if (crc !== 32'hFFFFFFFF) begin
            $display("ERR: re-seed wrong: crc=%h", crc);
            errors = errors + 1;
        end
        rst_n = 1'b1;

        // phase B: 2 data beats + idle hold (same indexing as phase A).
        for (k = 0; k < 3; k = k + 1) begin
            if (IV_B[k] == 1'b0)
                beat(32'h5A5A5A5A, 1'b0, IE_B[k * 32 +: 32]);
            else
                beat(IW_B[k * 32 +: 32], 1'b1, IE_B[k * 32 +: 32]);
        end
        if (crc_fin !== IF_B) begin
            $display("ERR phase B: crc_fin=%h expected %h", crc_fin, IF_B);
            errors = errors + 1;
        end

        v = 1'b0; word = 32'd0;
        if (errors == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d errors", errors);
            $fatal(1, "tb: self-check failed with %0d errors", errors);
        end
        $finish;
    end
endmodule
