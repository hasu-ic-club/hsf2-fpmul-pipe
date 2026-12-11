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
// FILE NAME: hsf2_sp_result_gen.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Add exponent zero output
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
// 0.2        O. Tsusaki    2026/12/11    Add exponent zero output for optimized
//                                        design
//-------------------------------------------------------------------------
// PURPOSE: Special result generator for floating point multiplier
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Special result generator for floating point multiplier
module hsf2_sp_result_gen
#(
    parameter int EXPONENT_WIDTH = 8,
    parameter int MANTISSA_WIDTH = 23,
    `LP_MODULE int OP_WIDTH = 1 + EXPONENT_WIDTH + MANTISSA_WIDTH
)
(
    // Input operators
    input  logic [OP_WIDTH - 1:0] op_a_in,
    input  logic [OP_WIDTH - 1:0] op_b_in,

    // Special result output
    output logic                  result_nan,   // Result is NaN (high-priority)
    output logic                  result_inf,   // Result is infinity
    output logic                  result_zero,  // Result is zero

    // Sideband output
    output logic                  op_a_denorm,
    output logic                  op_b_denorm,
    output logic                  op_a_exp_zero,
    output logic                  op_b_exp_zero,
    output logic                  result_sign
);

// Sign of operators
logic op_a_sign;
logic op_b_sign;

// Boundary flags of operands
logic op_a_nan;
logic op_a_inf;
logic op_a_zero;
logic op_b_nan;
logic op_b_inf;
logic op_b_zero;

// Sign extract
assign op_a_sign   = op_a_in[OP_WIDTH - 1];
assign op_b_sign   = op_b_in[OP_WIDTH - 1];

// Boundary value detector
hsf2_bvd
#(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH)
)
bvd_op_a_inst
(
    .op_in    (op_a_in      ),
    .is_nan   (op_a_nan     ),
    .is_inf   (op_a_inf     ),
    .is_denorm(op_a_denorm  ),
    .is_zero  (op_a_zero    ),
    .exp_zero (op_a_exp_zero)
);


hsf2_bvd
#(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH)
)
bvd_op_b_inst
(
    .op_in    (op_b_in      ),
    .is_nan   (op_b_nan     ),
    .is_inf   (op_b_inf     ),
    .is_denorm(op_b_denorm  ),
    .is_zero  (op_b_zero    ),
    .exp_zero (op_b_exp_zero)
);

// Special result determination
assign result_nan  = (op_a_nan || op_b_nan) ||
    (op_a_inf && op_b_zero) ||
    (op_b_inf && op_a_zero);
assign result_zero = op_a_zero || op_b_zero;
assign result_inf  = op_a_inf || op_b_inf;
assign result_sign = op_a_sign ^ op_b_sign;

endmodule : hsf2_sp_result_gen
