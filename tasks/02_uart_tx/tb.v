`timescale 1ns/1ps
// Silicon-Bench 02_uart_tx -- 100% self-checking testbench.
// Prints PASS on success; any mismatch or timeout ends with $fatal(1, ...).
module tb;
    localparam SIM_LIMIT = 200000; // ns watchdog

    reg         clk;
    reg         rst_n;
    reg         start;
    reg  [7:0]  tx_data;
    reg  [15:0] baud_div;
    wire        tx_busy;
    wire        tx_line;

    uart_tx dut (
        .clk(clk), .rst_n(rst_n), .start(start), .tx_data(tx_data),
        .baud_div(baud_div), .tx_busy(tx_busy), .tx_line(tx_line)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #SIM_LIMIT;
        $display("FAIL: simulation timeout");
        $fatal(1, "tb: timeout after %0d ns", SIM_LIMIT);
    end

    integer errors, k, bd, m_now, m_targ;
    reg [7:0] sh;
    reg       expv;

    initial begin
        errors = 0; rst_n = 1'b0; start = 1'b0;
        tx_data = 8'h00; baud_div = 16'd8; sh = 8'h00; expv = 1'b0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        // Idle state
        if (tx_line !== 1'b1) begin $display("ERR: line not idle-high"); errors = errors + 1; end
        if (tx_busy !== 1'b0) begin $display("ERR: busy not low at idle"); errors = errors + 1; end

        // ---- Transfer 1: data=0x35, H=8 ----
        @(negedge clk); start = 1'b1; tx_data = 8'h35; baud_div = 16'd8;
        @(negedge clk); start = 1'b0;              // e_1: launch edge t0 just happened
        bd = 8; m_now = 1;
        if (tx_busy !== 1'b1) begin $display("ERR: busy not set at t0"); errors = errors + 1; end
        if (tx_line !== 1'b0) begin $display("ERR: start bit missing"); errors = errors + 1; end

        sh = 8'h35;
        for (k = 1; k <= 9; k = k + 1) begin
            m_targ = k * bd + (bd / 2) + 1;        // midpoint negedge of interval k
            repeat (m_targ - m_now) @(negedge clk);
            m_now = m_targ;
            if (k == 9) expv = 1'b1;                // stop bit
            else begin expv = sh[0]; sh = {1'b0, sh[7:1]}; end
            if (tx_line !== expv) begin
                $display("ERR: line mismatch at interval %0d (got %b exp %b)", k, tx_line, expv);
                errors = errors + 1;
            end
        end
        repeat (10 * bd - m_now) @(negedge clk);   // e_{10bd}: still inside frame
        if (tx_busy !== 1'b1) begin $display("ERR: busy dropped early"); errors = errors + 1; end
        repeat (1) @(negedge clk);                 // e_{10bd+1}: frame over
        if (tx_busy !== 1'b0) begin $display("ERR: busy stuck after frame"); errors = errors + 1; end
        if (tx_line !== 1'b1) begin $display("ERR: line not idle after frame"); errors = errors + 1; end

        // ---- Transfer 2: data=0xB6, H=5 (odd), spurious start while busy ----
        @(negedge clk); start = 1'b1; tx_data = 8'hB6; baud_div = 16'd5;
        @(negedge clk); start = 1'b0;              // e_1 of transfer 2
        bd = 5; m_now = 1;
        if (tx_busy !== 1'b1) begin $display("ERR: t2 busy not set"); errors = errors + 1; end
        if (tx_line !== 1'b0) begin $display("ERR: t2 start bit missing"); errors = errors + 1; end

        repeat (1) @(negedge clk); m_now = 2;      // e_2 (inside interval 0, H=5)
        start = 1'b1;                               // spurious start while busy
        repeat (1) @(negedge clk); m_now = 3;      // e_3
        start = 1'b0;
        if (tx_line !== 1'b0) begin $display("ERR: frame corrupted by spurious start"); errors = errors + 1; end

        sh = 8'hB6;
        for (k = 1; k <= 9; k = k + 1) begin
            m_targ = k * bd + (bd / 2) + 1;
            repeat (m_targ - m_now) @(negedge clk);
            m_now = m_targ;
            if (k == 9) expv = 1'b1;
            else begin expv = sh[0]; sh = {1'b0, sh[7:1]}; end
            if (tx_line !== expv) begin
                $display("ERR: t2 line mismatch at interval %0d (got %b exp %b)", k, tx_line, expv);
                errors = errors + 1;
            end
        end
        repeat (10 * bd - m_now) @(negedge clk);
        if (tx_busy !== 1'b1) begin $display("ERR: t2 busy dropped early"); errors = errors + 1; end
        repeat (1) @(negedge clk);
        if (tx_busy !== 1'b0) begin $display("ERR: t2 busy stuck"); errors = errors + 1; end
        if (tx_line !== 1'b1) begin $display("ERR: t2 line not idle"); errors = errors + 1; end

        if (errors == 0) begin
            $display("PASS");
        end else begin
            $display("FAIL: %0d errors", errors);
            $fatal(1, "tb: self-check failed with %0d errors", errors);
        end
        $finish;
    end
endmodule
