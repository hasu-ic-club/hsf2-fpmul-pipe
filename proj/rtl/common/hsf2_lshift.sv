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
// FILE NAME: hsf2_lshift.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.3
// VERSION DESCRIPTION: New clone from HSF3
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
// 0.2        O. Tsusaki    2026/11/23    Fix the behaviour of the shifter
//                                        when the data width is small
// 0.3        O. Tsusaki    2026/12/11    Clone back from HSF3 to fix
//                                        linting problems.
//-------------------------------------------------------------------------
// PURPOSE: Unsigned left shifter (binary shifter)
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

// Unsigned left shifter (binary shifter)
module hsf2_lshift
#(
    parameter int DATA_WIDTH       = 24,
    parameter int SFT_AMOUNT_WIDTH = 8
)
(
    input  logic  [DATA_WIDTH - 1:0]       data_in,
    input  logic  [SFT_AMOUNT_WIDTH - 1:0] sft_in,

    output logic  [DATA_WIDTH - 1:0]       data_out
);

genvar         stg, idx;

localparam int SFT_STAGES                            = $clog2(DATA_WIDTH);     // Barrel shifter stages

typedef logic [DATA_WIDTH - 1:0] data_t;
typedef logic [SFT_STAGES - 1:0] vld_sft_t;

vld_sft_t      vld_sft;

// Valid shift amount truncate
assign vld_sft      = sft_in[SFT_STAGES - 1:0];

// Barrel shifter
`GENERATE_START
for (stg = 1; stg <= SFT_STAGES; stg++) begin : g_bsft_stage
    localparam int STAGE_SFT    = (1 << (stg - 1));

    logic  stg_do_shift;   // Indicate current stage need to be shifted or not
    data_t prev_stg_data;  // Data from previous stage
    data_t bsft_data;

    assign stg_do_shift         = vld_sft[stg - 1];

    if (stg == 1) begin : g_first_stage
        assign prev_stg_data = data_in;
    end : g_first_stage
    else begin : g_later_stages
        assign prev_stg_data = g_bsft_stage[stg - 1].bsft_data;
    end : g_later_stages

    // Barrel shifting
    for (idx = 0; idx < DATA_WIDTH; idx++) begin : g_bsft_bits
        if (idx >= STAGE_SFT) begin : g_valid_bit_sft
            // The shifted bit is still in the range of valid data
            assign bsft_data[idx] = stg_do_shift ? prev_stg_data[idx - STAGE_SFT] : prev_stg_data[idx];
        end : g_valid_bit_sft
        else begin : g_invalid_bit_sft
            // Shift 0 in
            assign bsft_data[idx] = stg_do_shift ? '0 : prev_stg_data[idx];
        end : g_invalid_bit_sft
    end : g_bsft_bits
end : g_bsft_stage
`GENERATE_END

// Final output
`GENERATE_START
if (SFT_AMOUNT_WIDTH > SFT_STAGES) begin : g_sft_amt_gt_stg
    logic full_shift_out;

    assign full_shift_out = |sft_in[SFT_AMOUNT_WIDTH - 1:SFT_STAGES];
    assign data_out       = full_shift_out ? '0 : g_bsft_stage[SFT_STAGES].bsft_data;
end : g_sft_amt_gt_stg
else begin : g_sft_amt_normal
    assign data_out       = g_bsft_stage[SFT_STAGES].bsft_data;
end : g_sft_amt_normal
`GENERATE_END

endmodule : hsf2_lshift
