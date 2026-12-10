//+FHDR--------------------------------------------------------------------
// Copyright (C) 2025 Hasunosora IC Design Club
// MIT License
// Permission is hereby granted, free of charge, to any person obtaining a
// copy of this design and associated documentation files (the “Design”),
// to deal in the Design without restriction, including without limitation
// the rights to use, copy, modify, merge, publish, distribute, sublicense,
// and/or sell copies of the Design, and to permit persons to whom the
// Design is furnished to do so, subject to the following conditions:
// The above copyright notice and this permission notice shall be included
// in all copies or substantial portions of the Design.
//
// THE DESIGN IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND,
// EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
// MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
// IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
// DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
// TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
// DESIGN OR THE USE OR OTHER DEALINGS IN THE DESIGN.
//-------------------------------------------------------------------------
// FILE NAME: hsf2_grs_rshift.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.3
// VERSION DESCRIPTION: New clone from HSF3
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/3     First edition cloned from hsf1_grs_rshift
// 0.2        O. Tsusaki    2026/11/23    Fix the behaviour of the shifter
//                                        when the data width is small
// 0.3        O. Tsusaki    2026/12/11    Clone back from HSF3 to fix
//                                        linting problems.
//-------------------------------------------------------------------------
// PURPOSE: Unsigned right shifter with GRS rounding bit recording
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// DATA_WIDTH          1-128       Shifted data width          24
// SFT_AMOUNT_WIDTH    1-128       Shift amount width          8
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Unsigned right shifter with GRS rounding bit recording
module hsf2_grs_rshift
import hsf2_typedef_pkg::*;
#(
    parameter int DATA_WIDTH       = 24,
    parameter int SFT_AMOUNT_WIDTH = 8
)
(
    input  grs_s                           grs_in,
    input  logic  [DATA_WIDTH - 1:0]       data_in,
    input  logic  [SFT_AMOUNT_WIDTH - 1:0] sft_in,

    output logic  [DATA_WIDTH - 1:0]       data_out,
    output grs_s                           grs_out
);

genvar         stg, idx;

// Total width includes original data width and guard, round bit
localparam int TOTAL_DWIDTH                          = DATA_WIDTH + 2;
localparam int SFT_STAGES                            = $clog2(TOTAL_DWIDTH);     // Barrel shifter stages
localparam int VLD_SFT_AMOUNT_WIDTH                  = $clog2(TOTAL_DWIDTH + 1); // Width of valid shift amount

typedef logic [VLD_SFT_AMOUNT_WIDTH - 1:0] shift_amt_t;
typedef logic [TOTAL_DWIDTH - 1:0] data_t;

// Valid shift amount
//   Truncated shift amount to valid
shift_amt_t    vld_sft;
//   Indicate all valid bits shifted out
logic          large_sft;

// Sticky bit when large amount shifting
logic          sticky_large_sft;

// Valid shift amount truncate
// Fix on 0.2, the bit-width of sft-in may smaller than the VLD_SFT_AMOUNT_WIDTH
assign vld_sft          = VLD_SFT_AMOUNT_WIDTH'($unsigned(sft_in));

// Determination of very large shift out (fast path)
`GENERATE_START
if (SFT_AMOUNT_WIDTH <= VLD_SFT_AMOUNT_WIDTH) begin : g_small_sft
    assign large_sft        = sft_in >= TOTAL_DWIDTH;
end : g_small_sft
else begin : g_large_sft
    logic sft_high_nonzero; // Higher bits (bits over valid shift amount width) not zero

    assign sft_high_nonzero = |sft_in[SFT_AMOUNT_WIDTH - 1:VLD_SFT_AMOUNT_WIDTH];
    assign large_sft        = sft_high_nonzero || (vld_sft >= VLD_SFT_AMOUNT_WIDTH'(TOTAL_DWIDTH));
end : g_large_sft
`GENERATE_END

// Barrel shifter
`GENERATE_START
for (stg = 1; stg <= SFT_STAGES; stg++) begin : g_bsft_stage
    localparam int STAGE_SFT = (1 << (stg - 1));

    logic stg_do_shift;
    logic lossed_bits_or;

    data_t data;
    logic  sticky;

    data_t prev_stage_data;
    logic  prev_stage_sticky;

    if (stg == 1) begin : g_input_stage
        assign prev_stage_data   = {data_in, grs_in.guard, grs_in.round};
        assign prev_stage_sticky = grs_in.sticky;
    end : g_input_stage
    else begin : g_other_stages
        assign prev_stage_data   = g_bsft_stage[stg - 1].data;
        assign prev_stage_sticky = g_bsft_stage[stg - 1].sticky;
    end : g_other_stages

    assign stg_do_shift      = vld_sft[stg - 1];

    // Barrel shifting
    for (idx = 0; idx < TOTAL_DWIDTH; idx++) begin : g_bsft_bits
        if (idx + STAGE_SFT < TOTAL_DWIDTH) begin : g_bsft_valid_bits
            // The shifted bit is still in the range of valid data
            assign data[idx] = stg_do_shift ? prev_stage_data[idx + STAGE_SFT] : prev_stage_data[idx];
        end : g_bsft_valid_bits
        else begin : g_bsft_invalid_bits
            // Shift out
            assign data[idx] = stg_do_shift ? '0 : prev_stage_data[idx];
        end : g_bsft_invalid_bits
    end : g_bsft_bits

    // Sticky bit
    assign lossed_bits_or    = |prev_stage_data[STAGE_SFT - 1:0];
    assign sticky            = prev_stage_sticky | (stg_do_shift ? lossed_bits_or : 'b0);
end : g_bsft_stage
`GENERATE_END

// The sticky bit when large shifting applied is OR of all bits input
assign sticky_large_sft = |{data_in, grs_in};

// Final output
always_comb begin : sft_final_out
    if (large_sft) begin
        data_out       = '0;
        grs_out.guard  = '0;
        grs_out.round  = '0;
        grs_out.sticky = sticky_large_sft;
    end
    else begin
        data_out       = g_bsft_stage[SFT_STAGES].data[2 +: DATA_WIDTH];
        grs_out.guard  = g_bsft_stage[SFT_STAGES].data[1];
        grs_out.round  = g_bsft_stage[SFT_STAGES].data[0];
        grs_out.sticky = g_bsft_stage[SFT_STAGES].sticky;
    end
end : sft_final_out

endmodule : hsf2_grs_rshift
