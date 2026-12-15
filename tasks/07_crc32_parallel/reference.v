`timescale 1ns/1ps
// Silicon-Bench 07_crc32_parallel -- reference solution.
// CRC-32 (Ethernet, reflected poly 0xEDB88320) with a fully parallel
// 32-bit next-state function. The per-bit update is GF(2)-linear in
// (crc, word); the XOR matrix below is generated verbatim by
// tools/gen_golden.py (basis-response construction with a 500-vector
// linearity self-check). Reset seeds the raw register with 0xFFFFFFFF;
// crc_fin is the combinational final xorout.
module crc32_parallel (
    input  wire        clk,
    input  wire        rst_n,   // asynchronous active-low reset
    input  wire        v,       // beat valid: fold `word` into the CRC
    input  wire [31:0] word,    // message word, LSB-first bit order
    output wire [31:0] crc,     // raw running register (seed 0xFFFFFFFF)
    output wire [31:0] crc_fin  // combinational final: crc ^ 0xFFFFFFFF
);
    wire [31:0] nxt;    assign nxt[ 0] = crc[0] ^ crc[1] ^ crc[2] ^ crc[3] ^ crc[4] ^ crc[6] ^ crc[7] ^ crc[8] ^
                     crc[16] ^ crc[20] ^ crc[22] ^ crc[23] ^ crc[26] ^ word[0] ^ word[1] ^
                     word[2] ^ word[3] ^ word[4] ^ word[6] ^ word[7] ^ word[8] ^ word[16] ^
                     word[20] ^ word[22] ^ word[23] ^ word[26];
    assign nxt[ 1] = crc[1] ^ crc[2] ^ crc[3] ^ crc[4] ^ crc[5] ^ crc[7] ^ crc[8] ^ crc[9] ^
                     crc[17] ^ crc[21] ^ crc[23] ^ crc[24] ^ crc[27] ^ word[1] ^ word[2] ^
                     word[3] ^ word[4] ^ word[5] ^ word[7] ^ word[8] ^ word[9] ^ word[17] ^
                     word[21] ^ word[23] ^ word[24] ^ word[27];
    assign nxt[ 2] = crc[0] ^ crc[2] ^ crc[3] ^ crc[4] ^ crc[5] ^ crc[6] ^ crc[8] ^ crc[9] ^
                     crc[10] ^ crc[18] ^ crc[22] ^ crc[24] ^ crc[25] ^ crc[28] ^ word[0] ^
                     word[2] ^ word[3] ^ word[4] ^ word[5] ^ word[6] ^ word[8] ^ word[9] ^
                     word[10] ^ word[18] ^ word[22] ^ word[24] ^ word[25] ^ word[28];
    assign nxt[ 3] = crc[1] ^ crc[3] ^ crc[4] ^ crc[5] ^ crc[6] ^ crc[7] ^ crc[9] ^ crc[10] ^
                     crc[11] ^ crc[19] ^ crc[23] ^ crc[25] ^ crc[26] ^ crc[29] ^ word[1] ^
                     word[3] ^ word[4] ^ word[5] ^ word[6] ^ word[7] ^ word[9] ^ word[10] ^
                     word[11] ^ word[19] ^ word[23] ^ word[25] ^ word[26] ^ word[29];
    assign nxt[ 4] = crc[2] ^ crc[4] ^ crc[5] ^ crc[6] ^ crc[7] ^ crc[8] ^ crc[10] ^ crc[11] ^
                     crc[12] ^ crc[20] ^ crc[24] ^ crc[26] ^ crc[27] ^ crc[30] ^ word[2] ^
                     word[4] ^ word[5] ^ word[6] ^ word[7] ^ word[8] ^ word[10] ^ word[11] ^
                     word[12] ^ word[20] ^ word[24] ^ word[26] ^ word[27] ^ word[30];
    assign nxt[ 5] = crc[0] ^ crc[3] ^ crc[5] ^ crc[6] ^ crc[7] ^ crc[8] ^ crc[9] ^ crc[11] ^
                     crc[12] ^ crc[13] ^ crc[21] ^ crc[25] ^ crc[27] ^ crc[28] ^ crc[31] ^
                     word[0] ^ word[3] ^ word[5] ^ word[6] ^ word[7] ^ word[8] ^ word[9] ^
                     word[11] ^ word[12] ^ word[13] ^ word[21] ^ word[25] ^ word[27] ^ word[28] ^
                     word[31];
    assign nxt[ 6] = crc[0] ^ crc[2] ^ crc[3] ^ crc[9] ^ crc[10] ^ crc[12] ^ crc[13] ^ crc[14] ^
                     crc[16] ^ crc[20] ^ crc[23] ^ crc[28] ^ crc[29] ^ word[0] ^ word[2] ^
                     word[3] ^ word[9] ^ word[10] ^ word[12] ^ word[13] ^ word[14] ^ word[16] ^
                     word[20] ^ word[23] ^ word[28] ^ word[29];
    assign nxt[ 7] = crc[1] ^ crc[3] ^ crc[4] ^ crc[10] ^ crc[11] ^ crc[13] ^ crc[14] ^ crc[15] ^
                     crc[17] ^ crc[21] ^ crc[24] ^ crc[29] ^ crc[30] ^ word[1] ^ word[3] ^
                     word[4] ^ word[10] ^ word[11] ^ word[13] ^ word[14] ^ word[15] ^ word[17] ^
                     word[21] ^ word[24] ^ word[29] ^ word[30];
    assign nxt[ 8] = crc[0] ^ crc[2] ^ crc[4] ^ crc[5] ^ crc[11] ^ crc[12] ^ crc[14] ^ crc[15] ^
                     crc[16] ^ crc[18] ^ crc[22] ^ crc[25] ^ crc[30] ^ crc[31] ^ word[0] ^
                     word[2] ^ word[4] ^ word[5] ^ word[11] ^ word[12] ^ word[14] ^ word[15] ^
                     word[16] ^ word[18] ^ word[22] ^ word[25] ^ word[30] ^ word[31];
    assign nxt[ 9] = crc[0] ^ crc[2] ^ crc[4] ^ crc[5] ^ crc[7] ^ crc[8] ^ crc[12] ^ crc[13] ^
                     crc[15] ^ crc[17] ^ crc[19] ^ crc[20] ^ crc[22] ^ crc[31] ^ word[0] ^
                     word[2] ^ word[4] ^ word[5] ^ word[7] ^ word[8] ^ word[12] ^ word[13] ^
                     word[15] ^ word[17] ^ word[19] ^ word[20] ^ word[22] ^ word[31];
    assign nxt[10] = crc[0] ^ crc[2] ^ crc[4] ^ crc[5] ^ crc[7] ^ crc[9] ^ crc[13] ^ crc[14] ^
                     crc[18] ^ crc[21] ^ crc[22] ^ crc[26] ^ word[0] ^ word[2] ^ word[4] ^
                     word[5] ^ word[7] ^ word[9] ^ word[13] ^ word[14] ^ word[18] ^ word[21] ^
                     word[22] ^ word[26];
    assign nxt[11] = crc[1] ^ crc[3] ^ crc[5] ^ crc[6] ^ crc[8] ^ crc[10] ^ crc[14] ^ crc[15] ^
                     crc[19] ^ crc[22] ^ crc[23] ^ crc[27] ^ word[1] ^ word[3] ^ word[5] ^
                     word[6] ^ word[8] ^ word[10] ^ word[14] ^ word[15] ^ word[19] ^ word[22] ^
                     word[23] ^ word[27];
    assign nxt[12] = crc[2] ^ crc[4] ^ crc[6] ^ crc[7] ^ crc[9] ^ crc[11] ^ crc[15] ^ crc[16] ^
                     crc[20] ^ crc[23] ^ crc[24] ^ crc[28] ^ word[2] ^ word[4] ^ word[6] ^
                     word[7] ^ word[9] ^ word[11] ^ word[15] ^ word[16] ^ word[20] ^ word[23] ^
                     word[24] ^ word[28];
    assign nxt[13] = crc[0] ^ crc[3] ^ crc[5] ^ crc[7] ^ crc[8] ^ crc[10] ^ crc[12] ^ crc[16] ^
                     crc[17] ^ crc[21] ^ crc[24] ^ crc[25] ^ crc[29] ^ word[0] ^ word[3] ^
                     word[5] ^ word[7] ^ word[8] ^ word[10] ^ word[12] ^ word[16] ^ word[17] ^
                     word[21] ^ word[24] ^ word[25] ^ word[29];
    assign nxt[14] = crc[0] ^ crc[1] ^ crc[4] ^ crc[6] ^ crc[8] ^ crc[9] ^ crc[11] ^ crc[13] ^
                     crc[17] ^ crc[18] ^ crc[22] ^ crc[25] ^ crc[26] ^ crc[30] ^ word[0] ^
                     word[1] ^ word[4] ^ word[6] ^ word[8] ^ word[9] ^ word[11] ^ word[13] ^
                     word[17] ^ word[18] ^ word[22] ^ word[25] ^ word[26] ^ word[30];
    assign nxt[15] = crc[1] ^ crc[2] ^ crc[5] ^ crc[7] ^ crc[9] ^ crc[10] ^ crc[12] ^ crc[14] ^
                     crc[18] ^ crc[19] ^ crc[23] ^ crc[26] ^ crc[27] ^ crc[31] ^ word[1] ^
                     word[2] ^ word[5] ^ word[7] ^ word[9] ^ word[10] ^ word[12] ^ word[14] ^
                     word[18] ^ word[19] ^ word[23] ^ word[26] ^ word[27] ^ word[31];
    assign nxt[16] = crc[1] ^ crc[4] ^ crc[7] ^ crc[10] ^ crc[11] ^ crc[13] ^ crc[15] ^ crc[16] ^
                     crc[19] ^ crc[22] ^ crc[23] ^ crc[24] ^ crc[26] ^ crc[27] ^ crc[28] ^
                     word[1] ^ word[4] ^ word[7] ^ word[10] ^ word[11] ^ word[13] ^ word[15] ^
                     word[16] ^ word[19] ^ word[22] ^ word[23] ^ word[24] ^ word[26] ^ word[27] ^
                     word[28];
    assign nxt[17] = crc[2] ^ crc[5] ^ crc[8] ^ crc[11] ^ crc[12] ^ crc[14] ^ crc[16] ^ crc[17] ^
                     crc[20] ^ crc[23] ^ crc[24] ^ crc[25] ^ crc[27] ^ crc[28] ^ crc[29] ^
                     word[2] ^ word[5] ^ word[8] ^ word[11] ^ word[12] ^ word[14] ^ word[16] ^
                     word[17] ^ word[20] ^ word[23] ^ word[24] ^ word[25] ^ word[27] ^ word[28] ^
                     word[29];
    assign nxt[18] = crc[0] ^ crc[3] ^ crc[6] ^ crc[9] ^ crc[12] ^ crc[13] ^ crc[15] ^ crc[17] ^
                     crc[18] ^ crc[21] ^ crc[24] ^ crc[25] ^ crc[26] ^ crc[28] ^ crc[29] ^
                     crc[30] ^ word[0] ^ word[3] ^ word[6] ^ word[9] ^ word[12] ^ word[13] ^
                     word[15] ^ word[17] ^ word[18] ^ word[21] ^ word[24] ^ word[25] ^ word[26] ^
                     word[28] ^ word[29] ^ word[30];
    assign nxt[19] = crc[0] ^ crc[1] ^ crc[4] ^ crc[7] ^ crc[10] ^ crc[13] ^ crc[14] ^ crc[16] ^
                     crc[18] ^ crc[19] ^ crc[22] ^ crc[25] ^ crc[26] ^ crc[27] ^ crc[29] ^
                     crc[30] ^ crc[31] ^ word[0] ^ word[1] ^ word[4] ^ word[7] ^ word[10] ^
                     word[13] ^ word[14] ^ word[16] ^ word[18] ^ word[19] ^ word[22] ^ word[25] ^
                     word[26] ^ word[27] ^ word[29] ^ word[30] ^ word[31];
    assign nxt[20] = crc[0] ^ crc[3] ^ crc[4] ^ crc[5] ^ crc[6] ^ crc[7] ^ crc[11] ^ crc[14] ^
                     crc[15] ^ crc[16] ^ crc[17] ^ crc[19] ^ crc[22] ^ crc[27] ^ crc[28] ^
                     crc[30] ^ crc[31] ^ word[0] ^ word[3] ^ word[4] ^ word[5] ^ word[6] ^
                     word[7] ^ word[11] ^ word[14] ^ word[15] ^ word[16] ^ word[17] ^ word[19] ^
                     word[22] ^ word[27] ^ word[28] ^ word[30] ^ word[31];
    assign nxt[21] = crc[0] ^ crc[2] ^ crc[3] ^ crc[5] ^ crc[12] ^ crc[15] ^ crc[17] ^ crc[18] ^
                     crc[22] ^ crc[26] ^ crc[28] ^ crc[29] ^ crc[31] ^ word[0] ^ word[2] ^
                     word[3] ^ word[5] ^ word[12] ^ word[15] ^ word[17] ^ word[18] ^ word[22] ^
                     word[26] ^ word[28] ^ word[29] ^ word[31];
    assign nxt[22] = crc[2] ^ crc[7] ^ crc[8] ^ crc[13] ^ crc[18] ^ crc[19] ^ crc[20] ^ crc[22] ^
                     crc[26] ^ crc[27] ^ crc[29] ^ crc[30] ^ word[2] ^ word[7] ^ word[8] ^
                     word[13] ^ word[18] ^ word[19] ^ word[20] ^ word[22] ^ word[26] ^ word[27] ^
                     word[29] ^ word[30];
    assign nxt[23] = crc[0] ^ crc[3] ^ crc[8] ^ crc[9] ^ crc[14] ^ crc[19] ^ crc[20] ^ crc[21] ^
                     crc[23] ^ crc[27] ^ crc[28] ^ crc[30] ^ crc[31] ^ word[0] ^ word[3] ^
                     word[8] ^ word[9] ^ word[14] ^ word[19] ^ word[20] ^ word[21] ^ word[23] ^
                     word[27] ^ word[28] ^ word[30] ^ word[31];
    assign nxt[24] = crc[2] ^ crc[3] ^ crc[6] ^ crc[7] ^ crc[8] ^ crc[9] ^ crc[10] ^ crc[15] ^
                     crc[16] ^ crc[21] ^ crc[23] ^ crc[24] ^ crc[26] ^ crc[28] ^ crc[29] ^
                     crc[31] ^ word[2] ^ word[3] ^ word[6] ^ word[7] ^ word[8] ^ word[9] ^
                     word[10] ^ word[15] ^ word[16] ^ word[21] ^ word[23] ^ word[24] ^ word[26] ^
                     word[28] ^ word[29] ^ word[31];
    assign nxt[25] = crc[1] ^ crc[2] ^ crc[6] ^ crc[9] ^ crc[10] ^ crc[11] ^ crc[17] ^ crc[20] ^
                     crc[23] ^ crc[24] ^ crc[25] ^ crc[26] ^ crc[27] ^ crc[29] ^ crc[30] ^
                     word[1] ^ word[2] ^ word[6] ^ word[9] ^ word[10] ^ word[11] ^ word[17] ^
                     word[20] ^ word[23] ^ word[24] ^ word[25] ^ word[26] ^ word[27] ^ word[29] ^
                     word[30];
    assign nxt[26] = crc[2] ^ crc[3] ^ crc[7] ^ crc[10] ^ crc[11] ^ crc[12] ^ crc[18] ^ crc[21] ^
                     crc[24] ^ crc[25] ^ crc[26] ^ crc[27] ^ crc[28] ^ crc[30] ^ crc[31] ^
                     word[2] ^ word[3] ^ word[7] ^ word[10] ^ word[11] ^ word[12] ^ word[18] ^
                     word[21] ^ word[24] ^ word[25] ^ word[26] ^ word[27] ^ word[28] ^ word[30] ^
                     word[31];
    assign nxt[27] = crc[0] ^ crc[1] ^ crc[2] ^ crc[6] ^ crc[7] ^ crc[11] ^ crc[12] ^ crc[13] ^
                     crc[16] ^ crc[19] ^ crc[20] ^ crc[23] ^ crc[25] ^ crc[27] ^ crc[28] ^
                     crc[29] ^ crc[31] ^ word[0] ^ word[1] ^ word[2] ^ word[6] ^ word[7] ^
                     word[11] ^ word[12] ^ word[13] ^ word[16] ^ word[19] ^ word[20] ^ word[23] ^
                     word[25] ^ word[27] ^ word[28] ^ word[29] ^ word[31];
    assign nxt[28] = crc[0] ^ crc[4] ^ crc[6] ^ crc[12] ^ crc[13] ^ crc[14] ^ crc[16] ^ crc[17] ^
                     crc[21] ^ crc[22] ^ crc[23] ^ crc[24] ^ crc[28] ^ crc[29] ^ crc[30] ^
                     word[0] ^ word[4] ^ word[6] ^ word[12] ^ word[13] ^ word[14] ^ word[16] ^
                     word[17] ^ word[21] ^ word[22] ^ word[23] ^ word[24] ^ word[28] ^ word[29] ^
                     word[30];
    assign nxt[29] = crc[0] ^ crc[1] ^ crc[5] ^ crc[7] ^ crc[13] ^ crc[14] ^ crc[15] ^ crc[17] ^
                     crc[18] ^ crc[22] ^ crc[23] ^ crc[24] ^ crc[25] ^ crc[29] ^ crc[30] ^
                     crc[31] ^ word[0] ^ word[1] ^ word[5] ^ word[7] ^ word[13] ^ word[14] ^
                     word[15] ^ word[17] ^ word[18] ^ word[22] ^ word[23] ^ word[24] ^ word[25] ^
                     word[29] ^ word[30] ^ word[31];
    assign nxt[30] = crc[3] ^ crc[4] ^ crc[7] ^ crc[14] ^ crc[15] ^ crc[18] ^ crc[19] ^ crc[20] ^
                     crc[22] ^ crc[24] ^ crc[25] ^ crc[30] ^ crc[31] ^ word[3] ^ word[4] ^
                     word[7] ^ word[14] ^ word[15] ^ word[18] ^ word[19] ^ word[20] ^ word[22] ^
                     word[24] ^ word[25] ^ word[30] ^ word[31];
    assign nxt[31] = crc[0] ^ crc[1] ^ crc[2] ^ crc[3] ^ crc[5] ^ crc[6] ^ crc[7] ^ crc[15] ^
                     crc[19] ^ crc[21] ^ crc[22] ^ crc[25] ^ crc[31] ^ word[0] ^ word[1] ^
                     word[2] ^ word[3] ^ word[5] ^ word[6] ^ word[7] ^ word[15] ^ word[19] ^
                     word[21] ^ word[22] ^ word[25] ^ word[31];

    reg [31:0] crc_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            crc_r <= 32'hFFFFFFFF;
        else if (v)
            crc_r <= nxt;
    end

    assign crc     = crc_r;
    assign crc_fin = crc_r ^ 32'hFFFFFFFF;
endmodule

