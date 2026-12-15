`timescale 1ns/1ps
// Silicon-Bench 04_arbiter_rr -- reference solution
// Grant path is pure continuous assignment (wrap-around via a doubled
// request vector + lowest-set-bit extraction), so simulation behavior is
// deterministic in every simulator; only the pointer index needs a tiny
// combinational encoder.
module arbiter_rr #(
    parameter integer N = 4
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [N-1:0] req,
    output reg  [N-1:0] gnt,
    output reg          vld
);
    integer ptr;                 // index of last granted requester (reset: N-1)
    integer k, nxt;

    wire [2*N-1:0]   req2 = {req, req};            // doubled for wrap-around
    wire [2*N-1:0]   win  = req2 >> (ptr + 1);     // requests at/after ptr+1
    wire [2*N-1:0]   hotw = win & (~win + 1'b1);   // lowest set bit, one-hot
    wire             found = |win;
    wire [2*N-1:0]   hota = hotw << (ptr + 1);     // absolute one-hot position
    wire [N-1:0]     sel  = hota[N-1:0] | hota[2*N-1:N];  // fold to index space

    always @* begin
        nxt = 0;
        for (k = 0; k < N; k = k + 1)
            if (sel[k]) nxt = k;                   // encode grant index
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ptr <= N - 1;
            gnt <= {N{1'b0}};
            vld <= 1'b0;
        end else begin
            gnt <= sel;
            vld <= found;
            if (found) ptr <= nxt;
        end
    end
endmodule
