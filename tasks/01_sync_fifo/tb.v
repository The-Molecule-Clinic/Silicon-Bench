`timescale 1ns/1ps
// Silicon-Bench 01_sync_fifo -- 100% self-checking testbench.
// Prints PASS on success; any mismatch or timeout ends with $fatal(1, ...).
module tb;
    localparam DATA_W    = 8;
    localparam ADDR_W    = 4;
    localparam DEPTH     = 16;
    localparam STRESS_N  = 300;
    localparam SIM_LIMIT = 400000; // ns watchdog

    reg               clk;
    reg               rst_n;
    reg               wr_en;
    reg  [DATA_W-1:0] wr_data;
    reg               rd_en;
    wire [DATA_W-1:0] rd_data;
    wire              full;
    wire              empty;
    wire [ADDR_W:0]   level;

    sync_fifo #(.DATA_W(DATA_W), .ADDR_W(ADDR_W)) dut (
        .clk(clk), .rst_n(rst_n), .wr_en(wr_en), .wr_data(wr_data),
        .rd_en(rd_en), .rd_data(rd_data), .full(full), .empty(empty),
        .level(level)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Watchdog (independent initial block, assigns nothing)
    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    // Golden model
    reg [DATA_W-1:0] gold [0:DEPTH-1];
    integer g_head, g_tail, g_count;
    integer errors, i, seed, lvl_exp;
    reg     exp_full_r, exp_empty_r;
    reg [DATA_W-1:0] pat, pending_exp;
    reg do_w, do_r, pending_vld;

    initial begin
        errors = 0; g_head = 0; g_tail = 0; g_count = 0;
        rst_n = 1'b0; wr_en = 1'b0; rd_en = 1'b0;
        wr_data = {DATA_W{1'b0}}; pat = 8'h35; seed = 12345;
        pending_vld = 1'b0; do_w = 1'b0; do_r = 1'b0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        // 1) Reset state
        if (empty !== 1'b1) begin $display("ERR: empty!=1 after reset"); errors = errors + 1; end
        if (full  !== 1'b0) begin $display("ERR: full!=0 after reset");  errors = errors + 1; end
        if (level !== {(ADDR_W + 1){1'b0}}) begin $display("ERR: level!=0 after reset"); errors = errors + 1; end

        // 2) Fill to DEPTH, checking level each write
        for (i = 0; i < DEPTH; i = i + 1) begin
            @(negedge clk);
            wr_en = 1'b1; wr_data = pat;
            gold[g_tail] = pat; g_tail = (g_tail + 1) % DEPTH; g_count = g_count + 1;
            @(negedge clk);
            wr_en = 1'b0; pat = pat + 8'h09;
            lvl_exp = i + 1;
            if (level !== lvl_exp[ADDR_W:0]) begin
                $display("ERR: level=%0d after write %0d (exp %0d)", level, i, lvl_exp);
                errors = errors + 1;
            end
        end

        // 3) full flag + ignored overflow write
        if (full !== 1'b1) begin $display("ERR: full!=1 at depth"); errors = errors + 1; end
        @(negedge clk); wr_en = 1'b1; wr_data = 8'hEE;
        @(negedge clk); wr_en = 1'b0;
        if (full !== 1'b1) begin $display("ERR: full dropped after overflow write"); errors = errors + 1; end
        lvl_exp = DEPTH;
        if (level !== lvl_exp[ADDR_W:0]) begin $display("ERR: level changed on ignored write"); errors = errors + 1; end

        // 4) Drain and compare every word (FIFO order)
        for (i = 0; i < DEPTH; i = i + 1) begin
            @(negedge clk); rd_en = 1'b1;
            pending_exp = gold[g_head]; g_head = (g_head + 1) % DEPTH; g_count = g_count - 1;
            @(negedge clk); rd_en = 1'b0;
            if (rd_data !== pending_exp) begin
                $display("ERR: drain mismatch i=%0d got=%h exp=%h", i, rd_data, pending_exp);
                errors = errors + 1;
            end
            lvl_exp = DEPTH - 1 - i;
            if (level !== lvl_exp[ADDR_W:0]) begin $display("ERR: level wrong during drain"); errors = errors + 1; end
        end
        if (empty !== 1'b1) begin $display("ERR: empty!=1 after drain"); errors = errors + 1; end

        // 5) Directed simultaneous read+write: level must stay constant
        for (i = 0; i < 4; i = i + 1) begin
            @(negedge clk); wr_en = 1'b1; wr_data = pat;
            gold[g_tail] = pat; g_tail = (g_tail + 1) % DEPTH; g_count = g_count + 1;
            pat = pat + 8'h09;
            @(negedge clk); wr_en = 1'b0;
        end
        for (i = 0; i < 8; i = i + 1) begin
            @(negedge clk); wr_en = 1'b1; rd_en = 1'b1; wr_data = pat;
            gold[g_tail] = pat; g_tail = (g_tail + 1) % DEPTH;
            pending_exp = gold[g_head]; g_head = (g_head + 1) % DEPTH;
            @(negedge clk); wr_en = 1'b0; rd_en = 1'b0; pat = pat + 8'h09;
            if (rd_data !== pending_exp) begin
                $display("ERR: simultaneous rw mismatch got=%h exp=%h", rd_data, pending_exp);
                errors = errors + 1;
            end
            lvl_exp = g_count;
            if (level !== lvl_exp[ADDR_W:0]) begin $display("ERR: level changed on simultaneous op"); errors = errors + 1; end
        end

        // 6) Deterministic random stress with golden model + pending-read check
        exp_full_r  = (g_count == DEPTH);
        exp_empty_r = (g_count == 0);
        lvl_exp     = g_count;
        for (i = 0; i < STRESS_N; i = i + 1) begin
            @(negedge clk);
            wr_en = 1'b0; rd_en = 1'b0;
            if (pending_vld) begin
                if (rd_data !== pending_exp) begin
                    $display("ERR: stress read mismatch got=%h exp=%h", rd_data, pending_exp);
                    errors = errors + 1;
                end
                pending_vld = 1'b0;
            end
            if (level !== lvl_exp[ADDR_W:0]) begin $display("ERR: stress level mismatch"); errors = errors + 1; end
            if (full  !== exp_full_r)  begin $display("ERR: stress full mismatch");  errors = errors + 1; end
            if (empty !== exp_empty_r) begin $display("ERR: stress empty mismatch"); errors = errors + 1; end

            seed = (seed * 1103515245 + 12345) & 32'h7FFFFFFF;
            do_w = ((seed >> 17) != 0) && (g_count < DEPTH);
            do_r = ((seed >> 9) != 0) && (g_count > 0);
            wr_en = do_w; rd_en = do_r;
            if (do_w) begin
                wr_data = pat; gold[g_tail] = pat;
                g_tail = (g_tail + 1) % DEPTH; g_count = g_count + 1;
                pat = pat + 8'h09;
            end
            if (do_r) begin
                pending_vld = 1'b1; pending_exp = gold[g_head];
                g_head = (g_head + 1) % DEPTH; g_count = g_count - 1;
            end
            lvl_exp     = g_count;
            exp_full_r  = (g_count == DEPTH);
            exp_empty_r = (g_count == 0);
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
