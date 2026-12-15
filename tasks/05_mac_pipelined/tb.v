`timescale 1ns/1ps
// Silicon-Bench 05_mac_pipelined -- 100% self-checking testbench.
// Latency contract: the beat driven before posedge m is sampled by stage 1
// at edge m; its accumulate shows up on acc/sat/ovf after posedge m+1. The
// golden expectation arrays are PRE-SHIFTED: at beat m the TB checks the
// result of beat m-1 (entries 0..1 are the reset/idle carry state). vld
// after edge m equals the v driven at beat m. Constants are verbatim from
// tools/gen_golden.py. Prints PASS on success; any mismatch or timeout ends
// with $fatal(1, ...).
module tb;
    localparam SIM_LIMIT = 200000; // ns watchdog

    reg         clk;
    reg         rst_n;
    reg  [19:0] a, b;
    reg         v, c;
    wire [39:0] acc;
    wire [19:0] sat;
    wire        ovf;
    wire        vld;

    mac_pipelined dut (
        .clk(clk), .rst_n(rst_n), .a(a), .b(b), .v(v), .c(c),
        .acc(acc), .sat(sat), .ovf(ovf), .vld(vld)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    integer errors, m;

    // ---- golden constants: main phase (15 beats; beat 0 = MSB field) ----
    wire [299:0] IAW = {20'd0, 20'd2, 20'hFFFFC, 20'd300, 20'd300, 20'd300,
                        20'd300, 20'd300, 20'd300, 20'd0, 20'd7, 20'hF8000,
                        20'd1, 20'd0, 20'd0};
    wire [299:0] IBW = {20'd0, 20'd3, 20'd5, 20'd300, 20'd300, 20'd300,
                        20'd300, 20'd300, 20'd300, 20'd0, 20'd7, 20'hF8000,
                        20'hFFFFF, 20'd0, 20'd0};
    wire [ 14:0] IVW = {1'b0, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1, 1'b1,
                        1'b1, 1'b0, 1'b1, 1'b1, 1'b1, 1'b0, 1'b0};
    wire [ 14:0] ICW = {1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0,
                        1'b0, 1'b0, 1'b1, 1'b0, 1'b0, 1'b0, 1'b0};
    wire [599:0] EAW = {40'd0, 40'd0, 40'd6, 40'hFFFFFFFFF2, 40'd89986,
                        40'd179986, 40'd269986, 40'd359986, 40'd449986,
                        40'd539986, 40'd539986, 40'd0, 40'd1073741824,
                        40'd1073741823, 40'd1073741823};
    wire [299:0] ESW = {20'h00000, 20'h00000, 20'h00006, 20'hFFFF2, 20'h15F82,
                        20'h2BF12, 20'h41EA2, 20'h57E32, 20'h6DDC2, 20'h7FFFF,
                        20'h7FFFF, 20'h00000, 20'h7FFFF, 20'h7FFFF, 20'h7FFFF};
    wire [ 14:0] EOW = {1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0,
                        1'b0, 1'b1, 1'b1, 1'b0, 1'b1, 1'b1, 1'b1};

    // ---- golden constants: boundary phase (9 beats) ----
    wire [179:0] BAW = {20'd0, 20'd0, 20'd524287, 20'd1, 20'd0,
                        20'h80000, 20'hFFFFF, 20'd0, 20'd0};
    wire [179:0] BBW = {20'd0, 20'd0, 20'd1, 20'd1, 20'd0,
                        20'd1, 20'd1, 20'd0, 20'd0};
    wire [  8:0] BVW = {1'b0, 1'b0, 1'b1, 1'b1, 1'b0,
                        1'b1, 1'b1, 1'b0, 1'b0};
    wire [  8:0] BCW = {1'b0, 1'b1, 1'b0, 1'b0, 1'b1,
                        1'b0, 1'b0, 1'b0, 1'b0};
    wire [359:0] EAW2 = {40'd1073741823, 40'd1073741823, 40'd0, 40'd524287,
                         40'd524288, 40'd0, 40'hFFFFF80000, 40'hFFFFF7FFFF,
                         40'hFFFFF7FFFF};
    wire [179:0] ESW2 = {20'h7FFFF, 20'h7FFFF, 20'h00000, 20'h7FFFF, 20'h7FFFF,
                         20'h00000, 20'h80000, 20'h80000, 20'h80000};
    wire [  8:0] EOW2 = {1'b1, 1'b1, 1'b0, 1'b0, 1'b1,
                         1'b0, 1'b0, 1'b1, 1'b1};

    // One beat = drive vector, wait exactly one posedge, settle 1 ns, then
    // compare acc/sat/ovf against the pre-shifted golden expectation.
    task beat_main(input integer k);
        begin
            a = IAW[(14 - k) * 20 +: 20];
            b = IBW[(14 - k) * 20 +: 20];
            v = IVW[14 - k];
            c = ICW[14 - k];
            @(posedge clk);
            #1;
            if (acc !== EAW[(599 - 40 * k) -: 40] ||
                sat !== ESW[(299 - 20 * k) -: 20] ||
                ovf !== EOW[14 - k]) begin
                $display("ERR main beat %0d: acc=%h sat=%h ovf=%b exp acc=%h sat=%h ovf=%b",
                         k, acc, sat, ovf,
                         EAW[(599 - 40 * k) -: 40], ESW[(299 - 20 * k) -: 20],
                         EOW[14 - k]);
                errors = errors + 1;
            end
            if (vld !== IVW[14 - k]) begin
                $display("ERR main beat %0d: vld=%b exp=%b", k, vld, IVW[14 - k]);
                errors = errors + 1;
            end
        end
    endtask

    task beat_bnd(input integer k);
        begin
            a = BAW[(8 - k) * 20 +: 20];
            b = BBW[(8 - k) * 20 +: 20];
            v = BVW[8 - k];
            c = BCW[8 - k];
            @(posedge clk);
            #1;
            if (acc !== EAW2[(359 - 40 * k) -: 40] ||
                sat !== ESW2[(179 - 20 * k) -: 20] ||
                ovf !== EOW2[8 - k]) begin
                $display("ERR bnd beat %0d: acc=%h sat=%h ovf=%b exp acc=%h sat=%h ovf=%b",
                         k, acc, sat, ovf,
                         EAW2[(359 - 40 * k) -: 40], ESW2[(179 - 20 * k) -: 20],
                         EOW2[8 - k]);
                errors = errors + 1;
            end
            if (vld !== BVW[8 - k]) begin
                $display("ERR bnd beat %0d: vld=%b exp=%b", k, vld, BVW[8 - k]);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 1'b0; a = 20'd0; b = 20'd0; v = 1'b0; c = 1'b0;
        repeat (3) @(posedge clk);
        #1;
        if (acc !== 40'd0 || sat !== 20'd0 || ovf !== 1'b0 || vld !== 1'b0) begin
            $display("ERR: outputs not zero during reset"); errors = errors + 1;
        end
        rst_n = 1'b1;                    // released just after an edge

        for (m = 0; m < 15; m = m + 1) beat_main(m);   // golden trace
        for (m = 0; m < 9;  m = m + 1) beat_bnd(m);    // saturation bounds

        if (errors == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d errors", errors);
            $fatal(1, "tb: self-check failed with %0d errors", errors);
        end
        $finish;
    end
endmodule
