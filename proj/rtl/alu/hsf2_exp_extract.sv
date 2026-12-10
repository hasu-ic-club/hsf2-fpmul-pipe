//+FHDR--------------------------------------------------------------------
// Copyright 2025-2026 Hasunosora IC Design Club
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1
//
// Licensed under the Solderpad Hardware License v 2.1 (the "License");
// you may not use this file except in compliance with the License, or,
// at your option, the Apache License version 2.0.
// You may obtain a copy of the License at
// https://solderpad.org/licenses/SHL-2.1/
//-------------------------------------------------------------------------
// FILE NAME: hsf2_exp_extract.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: New clone from HSF3
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
// 0.2        O. Tsusaki    2026/12/10    Clone back from HSF3 to fix
//                                        linting problems.
//-------------------------------------------------------------------------
// PURPOSE: Real exponent extractor for floating-point multiplier
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION              DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width       8
// LZC_WIDTH       1-32            Leading zero count width 8
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Real exponent extractor for floating-point multiplier
module hsf2_exp_extract
#(
    parameter int EXPONENT_WIDTH = 8,
    parameter int LZC_WIDTH      = 8,
    `LP_MODULE int REXP_WIDTH = hs_math_basic_pkg::max(EXPONENT_WIDTH, LZC_WIDTH) + 1
)
(
    input  logic        [EXPONENT_WIDTH - 1:0] exp_in,
    input  logic                               denorm_in,
    input  logic        [LZC_WIDTH - 1:0]      lzc_in,

    output logic signed [REXP_WIDTH - 1:0]     real_exp
);

logic signed [REXP_WIDTH - 1:0] exp_signed;
logic signed [REXP_WIDTH - 1:0] lzc_signed;

assign exp_signed = signed'(REXP_WIDTH'({1'b0, exp_in}));
assign lzc_signed = signed'(REXP_WIDTH'({1'b0, lzc_in}));

assign real_exp   = denorm_in ? -(lzc_signed - 'sd1) : exp_signed;

endmodule : hsf2_exp_extract
