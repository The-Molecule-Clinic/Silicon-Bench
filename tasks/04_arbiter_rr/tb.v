`timescale 1ns/1ps
// Silicon-Bench 04_arbiter_rr -- 100% self-checking testbench.
// The arbiter has no handshake: it makes a decision at EVERY rising edge,
// so each cycle() below corresponds to exactly one posedge (drive right
// after the previous check, sample, settle 1 ns, compare). Prints PASS on
// success; any mismatch or timeout ends with $fatal(1, ...).
module tb;
    localparam N         = 4;
    localparam STRESS_N  = 200;
    localparam SIM_LIMIT = 200000; // ns watchdog

    reg         clk;
    reg         rst_n;
    reg  [N-1:0] req;
    wire [N-1:0] gnt;
    wire         vld;

    arbiter_rr #(.N(N)) dut (
        .clk(clk), .rst_n(rst_n), .req(req), .gnt(gnt), .vld(vld)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    // Independent golden model of the spec (pointer + first-fit scan)
    integer mp, errors, j, idx, seed, i;
    reg [N-1:0] mg, rq;
    reg         mv;

    // One arbiter decision = exactly one rising clk edge.
    task cycle(input [N-1:0] rq_in, input [8*8:1] tag);
        begin
            req = rq_in;             // stable ~9 ns before the posedge
            @(posedge clk);
            #1;                      // let registered outputs settle
            mg = {N{1'b0}}; mv = 1'b0;
            for (j = 1; j <= N; j = j + 1) begin
                if (!mv) begin
                    idx = (mp + j) % N;
                    if (rq_in[idx]) begin
                        mg[idx] = 1'b1;
                        mv      = 1'b1;
                        mp      = idx;
                    end
                end
            end
            if (gnt !== mg || vld !== mv) begin
                $display("ERR[%0s]: got gnt=%b vld=%b exp gnt=%b vld=%b (req=%b)",
                         tag, gnt, vld, mg, mv, rq_in);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        errors = 0; rst_n = 1'b0; req = {N{1'b0}}; mp = N - 1; seed = 987654321;
        repeat (3) @(posedge clk);
        #1;
        rst_n = 1'b1;                // released just after an edge

        // ---- Directed phase (hard-coded first grants per spec) ----
        cycle({N{1'b0}}, "idle1");   // no requesters: gnt/vld quiesce
        if (gnt !== {N{1'b0}} || vld !== 1'b0) begin
            $display("ERR: outputs not idle after reset"); errors = errors + 1;
        end
        cycle({N{1'b0}}, "idle2");
        // req=0101 with p=3: scan (3+1)%4=0 -> bit0, then bit2, alternating
        cycle(4'b0101, "d1");
        if (gnt !== 4'b0001 || vld !== 1'b1) begin
            $display("ERR: directed first grant wrong got=%b exp=0001", gnt); errors = errors + 1;
        end
        cycle(4'b0101, "d2");
        if (gnt !== 4'b0100 || vld !== 1'b1) begin
            $display("ERR: directed second grant wrong got=%b exp=0100", gnt); errors = errors + 1;
        end
        cycle(4'b0101, "d3");
        if (gnt !== 4'b0001 || vld !== 1'b1) begin
            $display("ERR: directed third grant wrong got=%b exp=0001", gnt); errors = errors + 1;
        end
        // single requester bit3
        cycle(4'b1000, "s1");
        if (gnt !== 4'b1000 || vld !== 1'b1) begin
            $display("ERR: single-bit grant wrong got=%b", gnt); errors = errors + 1;
        end
        // all requesters: rotation from p=3 -> 0,1,2,3
        cycle(4'b1111, "a1");
        if (gnt !== 4'b0001 || vld !== 1'b1) begin
            $display("ERR: rotate a1 wrong got=%b exp=0001", gnt); errors = errors + 1;
        end
        cycle(4'b1111, "a2");
        if (gnt !== 4'b0010 || vld !== 1'b1) begin
            $display("ERR: rotate a2 wrong got=%b exp=0010", gnt); errors = errors + 1;
        end
        cycle(4'b1111, "a3");
        if (gnt !== 4'b0100 || vld !== 1'b1) begin
            $display("ERR: rotate a3 wrong got=%b exp=0100", gnt); errors = errors + 1;
        end
        cycle(4'b1111, "a4");
        if (gnt !== 4'b1000 || vld !== 1'b1) begin
            $display("ERR: rotate a4 wrong got=%b exp=1000", gnt); errors = errors + 1;
        end
        // idle again: pointer must be retained (resume at bit0)
        cycle(4'b0000, "i1");
        if (gnt !== 4'b0000 || vld !== 1'b0) begin
            $display("ERR: idle grant not quiesced"); errors = errors + 1;
        end
        cycle(4'b0011, "r1");
        if (gnt !== 4'b0001 || vld !== 1'b1) begin
            $display("ERR: pointer not retained across idle got=%b exp=0001", gnt);
            errors = errors + 1;
        end

        // ---- Deterministic pseudo-random stress vs golden model ----
        for (i = 0; i < STRESS_N; i = i + 1) begin
            seed = (seed * 1103515245 + 12345) & 32'h7FFFFFFF;
            rq = {N{1'b0}};
            for (idx = 0; idx < N; idx = idx + 1)
                if (((seed >> (5 + 7 * idx)) & 3) != 0) rq[idx] = 1'b1;
            cycle(rq, "stress");
        end

        if (errors == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d errors", errors);
            $fatal(1, "tb: self-check failed with %0d errors", errors);
        end
        $finish;
    end
endmodule
