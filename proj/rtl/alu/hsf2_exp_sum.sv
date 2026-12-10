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
// FILE NAME: hsf2_exp_sum.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Corner-cases fixed Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
// 0.2        O. Tsusaki    2026/11/23    Remove the early determination of
//                                        underflow and overflow.
//                                        These flags should be finalized
//                                        during the post-processing stage.
//-------------------------------------------------------------------------
// PURPOSE: Exponent summary (signed real exponent) for floating-point multiplier
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION                 DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width          8
// MANTISSA_WIDTH  1-128           Mantissa bit width          23
// REXP_WIDTH      1-33            Signed real exponent width  9
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Exponent summary (signed real exponent) for floating-point multiplier
module hsf2_exp_sum
#(
    parameter  int EXPONENT_WIDTH = 8,
    parameter  int REXP_WIDTH     = 9,
    `LP_MODULE int EXP_SUM_WIDTH = REXP_WIDTH + 2
)
(
    input  logic signed [REXP_WIDTH - 1:0]    rexp_a_in,
    input  logic signed [REXP_WIDTH - 1:0]    rexp_b_in,

    output logic signed [EXP_SUM_WIDTH - 1:0] prod_exp
);

typedef logic signed [EXP_SUM_WIDTH - 1:0] sexp_t;

sexp_t offset;      // Constant offset

sexp_t rexp_a;
sexp_t rexp_b;
sexp_t prod_exp_int;

// Extend the signed exponent
assign offset       = sexp_t'((1 << (EXPONENT_WIDTH - 1)) - 1);
assign rexp_a       = sexp_t'(rexp_a_in);
assign rexp_b       = sexp_t'(rexp_b_in);

// Product exponent = expA + expB - offset
assign prod_exp_int = rexp_a + rexp_b - offset;
assign prod_exp     = prod_exp_int;

endmodule : hsf2_exp_sum
