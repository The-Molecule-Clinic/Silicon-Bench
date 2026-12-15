`timescale 1ns/1ps
// Silicon-Bench 06_cordic_sin_cos -- 100% self-checking testbench.
// Replays 5 golden angles (0, +30, -45, +75, -90 deg) produced by
// tools/gen_golden.py (bit-exact fixed-point goldens). Op #2 hammers `start`
// while busy to prove it is ignored. Prints PASS on success; any mismatch or
// timeout ends with $fatal(1, ...).
module tb;
    localparam SIM_LIMIT = 200000; // ns watchdog

    reg               clk;
    reg               rst_n;
    reg               start;
    reg  signed [15:0] angle;
    wire              busy;
    wire              done;
    wire signed [23:0] x_out, y_out;

    cordic_sin_cos dut (
        .clk(clk), .rst_n(rst_n), .start(start), .angle(angle),
        .busy(busy), .done(done), .x_out(x_out), .y_out(y_out)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    integer errors, t;

    // Launch one operation, optionally hammering start while busy, then wait
    // for the done pulse and compare x_out/y_out against the goldens.
    task run_op(input [15:0] ang, input [23:0] ex, input [23:0] ey,
                input integer id, input integer spurious);
        begin
            t = 0;
            while (busy !== 1'b0 && t < 100) begin
                @(posedge clk); #1; t = t + 1;
            end
            if (busy !== 1'b0) begin
                $display("ERR op%0d: DUT never returned to idle", id);
                errors = errors + 1;
            end
            angle = ang;
            start = 1'b1;
            @(posedge clk); #1;              // launch edge: sampled here
            start = 1'b0;
            if (busy !== 1'b1) begin
                $display("ERR op%0d: busy not set after launch", id);
                errors = errors + 1;
            end
            if (done !== 1'b0) begin
                $display("ERR op%0d: done asserted before completion", id);
                errors = errors + 1;
            end
            if (spurious != 0) begin
                start = 1'b1;                // must be ignored while busy
                repeat (3) begin @(posedge clk); #1; end
                start = 1'b0;
            end
            t = 0;
            while (done !== 1'b1 && t < 100) begin
                @(posedge clk); #1; t = t + 1;
            end
            if (done !== 1'b1) begin
                $display("ERR op%0d: done never asserted", id);
                errors = errors + 1;
            end else if (x_out !== ex || y_out !== ey) begin
                $display("ERR op%0d: x=%h y=%h exp x=%h y=%h",
                         id, x_out, y_out, ex, ey);
                errors = errors + 1;
            end
            @(posedge clk); #1;              // done must be one cycle wide
            if (done !== 1'b0) begin
                $display("ERR op%0d: done not single-cycle", id);
                errors = errors + 1;
            end
            angle = 16'sd0;
        end
    endtask

    initial begin
        errors = 0;
        rst_n = 1'b0; start = 1'b0; angle = 16'sd0;
        repeat (3) @(posedge clk);
        #1;
        if (busy !== 1'b0 || done !== 1'b0 ||
            x_out !== 24'sd0 || y_out !== 24'sd0) begin
            $display("ERR: outputs not zero during reset");
            errors = errors + 1;
        end
        rst_n = 1'b1;                        // released just after an edge

        // goldens verbatim from tools/gen_golden.py (angle, x, y):
        run_op(16'h0000, 24'h1A5922, 24'h00007F, 0, 0);  //   +0 deg
        run_op(16'h10C1, 24'h16D118, 24'h0D2D2F, 1, 1);  //  +30 deg (spurious)
        run_op(16'hE6DE, 24'h12A1C1, 24'hED5EAF, 2, 0);  //  -45 deg
        run_op(16'h29E3, 24'h06D144, 24'h19736E, 3, 0);  //  +75 deg
        run_op(16'hCDBC, 24'h00007F, 24'hE5A6DE, 4, 0);  //  -90 deg

        if (errors == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d errors", errors);
            $fatal(1, "tb: self-check failed with %0d errors", errors);
        end
        $finish;
    end
endmodule
