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
// FILE NAME: hsf2_grs_round.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: New clone from HSF3
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/3     First edition cloned from hsf1_grs_round
// 0.2        O. Tsusaki    2026/12/11    Clone back from HSF3 to fix
//                                        linting problems.
//-------------------------------------------------------------------------
// PURPOSE: Floating point rounding with GRS
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
// FP_ROUND_MOD    fp_round_mode_s Floating point rounding FP_ROUND_MODE_TIES_TO_EVEN
//                                 mode
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

module hsf2_grs_round
import hsf2_typedef_pkg::*;
#(
    parameter int             MANTISSA_WIDTH = 23,
    parameter fp_round_mode_e FP_ROUND_MODE  = FP_ROUND_MODE_TIES_TO_EVEN
)
(
    input  logic                            sign_in,
    input  logic [MANTISSA_WIDTH + 1 - 1:0] ext_mant_in,
    input  grs_s                            grs_in,
    output logic [MANTISSA_WIDTH + 1 - 1:0] rnd_mant_out,
    output logic                            rnd_cout
);

`GENERATE_START
if (FP_ROUND_MODE == FP_ROUND_MODE_TIES_TO_EVEN) begin : g_round_tte
    logic lsb_mant;

    // For linter: avoid unused bits
    logic _unused_ok;
    assign _unused_ok               = &{1'b0, sign_in};

    assign lsb_mant                 = ext_mant_in[0];

    assign {rnd_cout, rnd_mant_out} = ext_mant_in + ((grs_in.guard && (grs_in.round || grs_in.sticky || lsb_mant)) ? 'd1 : 'd0);
end : g_round_tte
else if (FP_ROUND_MODE == FP_ROUND_MODE_TOWARD_ZERO) begin : g_round_tz
    // For linter: avoid unused bits
    logic _unused_ok;
    assign _unused_ok               = &{1'b0, sign_in, grs_in};

    assign {rnd_cout, rnd_mant_out} = ext_mant_in + 'd0;
end : g_round_tz
else if (FP_ROUND_MODE == FP_ROUND_MODE_TOWARD_POSITIVE) begin : g_round_tp
    assign {rnd_cout, rnd_mant_out} = ext_mant_in + ((!sign_in && (grs_in.guard || grs_in.round || grs_in.sticky)) ? 'd1 : 'd0);
end : g_round_tp
else begin : g_round_tn
    assign {rnd_cout, rnd_mant_out} = ext_mant_in + ((sign_in && (grs_in.guard || grs_in.round || grs_in.sticky)) ? 'd1 : 'd0);
end : g_round_tn
`GENERATE_END

endmodule : hsf2_grs_round
