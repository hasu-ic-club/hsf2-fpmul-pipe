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
// FILE NAME: hsf2_alu.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: Renew the ALU for stage II
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
// 0.2        O. Tsusaki    2026/11/23    Remove the early determination of
//                                        underflow and overflow.
//                                        Use padded full product to provide
//                                        GRS bits when mantissa width is small
// 0.3        O. Tsusaki    2026/12/11    Fix some linting problems
// 1.0        O. Tsusaki    2026/12/12    Renew the ALU for stage II.
//                                        The ALU was moved to second stage,
//                                        to handle the product of ext-mantissas
//                                        passed from stage I.
//                                        We also moved renormalization logic to this
//                                        stage, which is handled by original stage II
//                                        (renorm).
//-------------------------------------------------------------------------
// PURPOSE: Arithmetic logic unit (stage) for pipelined floating point multiplier
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                    DEFAULT VALUE
// EXPONENT_WIDTH      1-32        Bit width of exponent          8
// MANTISSA_WIDTH      1-128       Bit width of mantissa          23
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf2_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Arithmetic logic unit (stage) for pipelined floating point multiplier
module hsf2_alu
import hsf2_typedef_pkg::*;
#(
    parameter int EXPONENT_WIDTH   = 8,
    parameter int MANTISSA_WIDTH   = 23,
    `LP_MODULE int EXT_MANT_WIDTH = MANTISSA_WIDTH + 1,
    `LP_MODULE `HSF2_EXP_BIAS_U_DEF(EXPONENT_WIDTH),
    `LP_MODULE `HSF2_SUBNORM_MUL_UNFL_DETE(EXPONENT_WIDTH, MANTISSA_WIDTH),
    `LP_MODULE int EXT_LZC_WIDTH  = $clog2(EXT_MANT_WIDTH + 1),
    `LP_MODULE int REXP_WIDTH     = hs_math_basic_pkg::max(EXPONENT_WIDTH, EXT_LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH = SUBNORM_MUL_UNFL ? (REXP_WIDTH + 1) : (REXP_WIDTH + 2),
    `LP_MODULE int SFT_DATA_WIDTH = MANTISSA_WIDTH + 5, // {cout, ext_mant, G, R, S}
    `LP_MODULE int SFT_AMT_WIDTH  = $clog2(SFT_DATA_WIDTH + 1)
)
(
    // Input
    input  logic [EXT_MANT_WIDTH - 1:0]     ext_mant_a_in,
    input  logic [EXT_MANT_WIDTH - 1:0]     ext_mant_b_in,
    input  logic [REXP_SUM_WIDTH - 1:0]     prod_exp_in,

    input  preproc_flags_s                  flags_in,

    // Output
    output logic [SFT_DATA_WIDTH - 1:0]     sft_data_out,
    output logic [SFT_AMT_WIDTH - 1:0]      rsft_amount_out,
    output logic [EXPONENT_WIDTH - 1:0]     exp_renorm_out,

    output alu_flags_s                      flags_out
);

`HSF2_EXPONENT_TYPEDEF(EXPONENT_WIDTH);

`HSF2_EXT_MANT_TYPEDEF(MANTISSA_WIDTH);
`HSF2_PROD_MANT_TYPEDEF(MANTISSA_WIDTH);

localparam int      PROD_COUT_BIT     = $bits(fp_prod_mant_t) - 1;
localparam int      PROD_EXT_MANT_MSB = PROD_COUT_BIT - 1;
localparam int      PROD_GUARD_BIT    = MANTISSA_WIDTH - 1;

typedef logic signed [REXP_SUM_WIDTH - 1:0] rexp_t;
typedef logic [SFT_AMT_WIDTH - 1:0] sft_amt_t;

localparam fp_exp_t MAX_EXPONENT      = {EXPONENT_WIDTH{1'b1}};        // Exponent all 1 (overflowed)
localparam fp_exp_t EDGE_EXPONENT     = MAX_EXPONENT - fp_exp_t'(1);   // This is the real valid maximum exponent
localparam rexp_t   EDGE_REXP         = rexp_t'({1'b0, EDGE_EXPONENT});

// Product result (full product)
fp_prod_mant_t      prod_mant;

// Fields in full product
fp_ext_mant_t       prod_ext_mant;
logic               prod_cout;
grs_s               prod_grs;

// Exponents realign
rexp_t              prod_exp;
logic               prod_exp_le0;
rexp_t              rsft_raw;
sft_amt_t           rsft_denorm;
fp_exp_t            exp_p0;                                            // Exponent corresponding to PCOUT = 0
fp_exp_t            exp_p1;                                            // Exponent corresponding to PCOUT = 1
logic               ovfl_p0;
logic               ovfl_p1;

// Core multiplier for mantissas
hsf2_cmul #(
    .DATA_WIDTH($bits(fp_ext_mant_t))
)
cmul_inst
(
    .op_a_in   (ext_mant_a_in),
    .op_b_in   (ext_mant_b_in),
    .result_out(prod_mant    )
);

// Split the full product into carry, valid mantissa and GRS
assign prod_cout      = prod_mant[PROD_COUT_BIT];
assign prod_ext_mant  = prod_mant[PROD_EXT_MANT_MSB -: EXT_MANT_WIDTH];
assign prod_grs.guard = prod_mant[PROD_GUARD_BIT];

`GENERATE_START
if (MANTISSA_WIDTH >= 2) begin : g_has_round_bit
    assign prod_grs.round  = prod_mant[MANTISSA_WIDTH - 2];
end : g_has_round_bit
else begin : g_no_round_bit
    assign prod_grs.round  = '0;
end : g_no_round_bit

// Sticky bits reduce
if (MANTISSA_WIDTH >= 3) begin : g_has_sticky
    assign prod_grs.sticky = |prod_mant[MANTISSA_WIDTH - 3:0];
end : g_has_sticky
else begin : g_no_sticky
    assign prod_grs.sticky = '0;
end : g_no_sticky
`GENERATE_END

// Product exponent pre-calculation
// We calculate the product exponent in advanced for both
// PCOUT = 0 and PCOUT = 1. We don't needed to wait the carry out
// from multiplier.

assign prod_exp       = rexp_t'(prod_exp_in);
assign prod_exp_le0   = (prod_exp <= rexp_t'(0));

// If prod_exp <= 0, right shift amount should always be 1 - prod_exp
assign rsft_raw       = rexp_t'(1) - prod_exp;
assign rsft_denorm    = (rsft_raw >= rexp_t'(SFT_DATA_WIDTH)) ?
    sft_amt_t'(SFT_DATA_WIDTH) : rsft_raw[SFT_AMT_WIDTH - 1:0];

assign exp_p0         = (prod_exp < rexp_t'(1)) ?
    '0 : prod_exp[EXPONENT_WIDTH - 1:0];
assign exp_p1         = (prod_exp < rexp_t'(0)) ?
    '0 : (prod_exp[EXPONENT_WIDTH - 1:0] + fp_exp_t'(1));

assign ovfl_p0        = (prod_exp > EDGE_REXP);
assign ovfl_p1        = (prod_exp >= EDGE_REXP);

// Product result output select
always_comb begin : prod_out_mux
    if (flags_in.result_zero) begin
        // Zero
        sft_data_out          = '0;
        rsft_amount_out       = '0;
        exp_renorm_out        = '0;
        flags_out.finite_ovfl = '0;
    end
    else if (flags_in.tiny_zero) begin
        // Tiny zero (denorm x denorm), only sticky bit = 1
        sft_data_out          = SFT_DATA_WIDTH'(1);
        rsft_amount_out       = '0;
        exp_renorm_out        = '0;
        flags_out.finite_ovfl = '0;
    end
    else begin
        // Normal
        sft_data_out          = {prod_cout, prod_ext_mant, prod_grs};
        rsft_amount_out       =  prod_exp_le0 ? rsft_denorm : sft_amt_t'(prod_cout);
        exp_renorm_out        = prod_cout ? exp_p1 : exp_p0;
        flags_out.finite_ovfl = !flags_in.result_nan && !flags_in.result_inf &&
            (prod_cout ? ovfl_p1 : ovfl_p0);
    end
end : prod_out_mux

// Flags
always_comb begin : flags_pass
    flags_out.result_sign = flags_in.result_sign;
    flags_out.result_nan  = flags_in.result_nan;
    flags_out.result_inf  = flags_in.result_inf;
end : flags_pass

endmodule : hsf2_alu
