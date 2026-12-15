`timescale 1ns/1ps
// Silicon-Bench 08_axi4_lite_slave -- reference solution.
// Minimal AXI4-Lite slave: 4 mapped registers (0x00..0x0C), byte-strobed
// writes, independent read/write FSMs, OKAY/SLVERR responses. Unmapped or
// unaligned accesses get SLVERR and never modify the register file.
module axi4_lite_slave (
    input  wire        clk,
    input  wire        rst_n,   // asynchronous active-low reset
    // write address channel
    input  wire [7:0]  awaddr,
    input  wire        awvalid,
    output wire        awready,
    // write data channel
    input  wire [31:0] wdata,
    input  wire [3:0]  wstrb,
    input  wire        wvalid,
    output wire        wready,
    // write response channel
    output wire [1:0]  bresp,
    output wire        bvalid,
    input  wire        bready,
    // read address channel
    input  wire [7:0]  araddr,
    input  wire        arvalid,
    output wire        arready,
    // read data channel
    output wire [31:0] rdata,
    output wire [1:0]  rresp,
    output wire        rvalid,
    input  wire        rready
);
    localparam [1:0] W_IDLE = 2'd0, W_DATA = 2'd1, W_RESP = 2'd2;
    localparam [1:0] R_IDLE = 2'd0, R_DATA = 2'd1, R_RESP = 2'd2;
    localparam [1:0] OKAY   = 2'b00, SLVERR = 2'b01;

    reg [31:0] regs [0:3];

    // ---------------- write FSM ----------------
    reg [1:0] wstate;
    reg [1:0] widx_r;      // word index of latched AW (valid iff aw_hit_r)
    reg       aw_hit_r;
    reg       bvalid_r;
    reg [1:0] bresp_r;

    assign awready = (wstate == W_IDLE);   // independent of awvalid
    assign wready  = (wstate == W_DATA);
    assign bvalid  = bvalid_r;
    assign bresp   = bresp_r;

    wire [31:0] cur_w = regs[widx_r];      // read port for strobe merging
    wire [31:0] new_w = { (wstrb[3] ? wdata[31:24] : cur_w[31:24]),
                          (wstrb[2] ? wdata[23:16] : cur_w[23:16]),
                          (wstrb[1] ? wdata[15:8]  : cur_w[15:8]),
                          (wstrb[0] ? wdata[7:0]   : cur_w[7:0]) };

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            regs[0]   <= 32'h00000000;
            regs[1]   <= 32'hFFFFFFFF;
            regs[2]   <= 32'h12345678;
            regs[3]   <= 32'h9ABCDEF0;
            wstate    <= W_IDLE;
            widx_r    <= 2'd0;
            aw_hit_r  <= 1'b0;
            bvalid_r  <= 1'b0;
            bresp_r   <= OKAY;
        end else begin
            case (wstate)
                W_IDLE: begin
                    if (awvalid) begin
                        widx_r   <= awaddr[3:2];
                        aw_hit_r <= (awaddr[7:4] == 4'b0000) &&
                                    (awaddr[1:0] == 2'b00);
                        wstate   <= W_DATA;
                    end
                end
                W_DATA: begin
                    if (wvalid) begin
                        if (aw_hit_r)
                            regs[widx_r] <= new_w;
                        bresp_r  <= aw_hit_r ? OKAY : SLVERR;
                        bvalid_r <= 1'b1;
                        wstate   <= W_RESP;
                    end
                end
                W_RESP: begin
                    if (bready) begin
                        bvalid_r <= 1'b0;
                        wstate   <= W_IDLE;
                    end
                end
                default: wstate <= W_IDLE;
            endcase
        end
    end

    // ---------------- read FSM ----------------
    reg [1:0]  rstate;
    reg [1:0]  ridx_r;     // word index of latched AR (valid iff ar_hit_r)
    reg        ar_hit_r;
    reg        rvalid_r;
    reg [31:0] rdata_r;
    reg [1:0]  rresp_r;

    assign arready = (rstate == R_IDLE);   // independent of arvalid
    assign rvalid  = rvalid_r;
    assign rdata   = rdata_r;
    assign rresp   = rresp_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rstate   <= R_IDLE;
            ridx_r   <= 2'd0;
            ar_hit_r <= 1'b0;
            rvalid_r <= 1'b0;
            rdata_r  <= 32'd0;
            rresp_r  <= OKAY;
        end else begin
            case (rstate)
                R_IDLE: begin
                    if (arvalid) begin
                        ridx_r   <= araddr[3:2];
                        ar_hit_r <= (araddr[7:4] == 4'b0000) &&
                                    (araddr[1:0] == 2'b00);
                        rstate   <= R_DATA;
                    end
                end
                R_DATA: begin
                    rdata_r  <= ar_hit_r ? regs[ridx_r] : 32'd0;
                    rresp_r  <= ar_hit_r ? OKAY : SLVERR;
                    rvalid_r <= 1'b1;
                    rstate   <= R_RESP;
                end
                R_RESP: begin
                    if (rready) begin
                        rvalid_r <= 1'b0;
                        rstate   <= R_IDLE;
                    end
                end
                default: rstate <= R_IDLE;
            endcase
        end
    end
endmodule
