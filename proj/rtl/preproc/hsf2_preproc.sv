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
// FILE NAME: hsf2_preproc.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.1
// VERSION DESCRIPTION: First Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2025/12/11    First Edition
//-------------------------------------------------------------------------
// PURPOSE: Pre-process stage of HSF2 floating-point multiplier
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
// FP_ROUND_MOD    fp_round_mode_s Floating point rounding FP_ROUND_MODE_TIES_TO_EVEN
//                                 mode
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf2_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Pre-process stage of HSF2 floating-point multiplier
module hsf2_preproc
import hsf2_typedef_pkg::*;
#(
    parameter int EXPONENT_WIDTH = 8,
    parameter int MANTISSA_WIDTH = 23,
    `LP_MODULE int OP_WIDTH       = 1 + EXPONENT_WIDTH + MANTISSA_WIDTH,
    `LP_MODULE int EXT_MANT_WIDTH = MANTISSA_WIDTH + 1,
    `LP_MODULE `HSF2_EXP_BIAS_U_DEF(EXPONENT_WIDTH),
    `LP_MODULE `HSF2_SUBNORM_MUL_UNFL_DETE(EXPONENT_WIDTH, MANTISSA_WIDTH),
    `LP_MODULE int EXT_LZC_WIDTH  = $clog2(EXT_MANT_WIDTH + 1),
    `LP_MODULE int REXP_WIDTH     = hs_math_basic_pkg::max(EXPONENT_WIDTH, EXT_LZC_WIDTH) + 1,
    `LP_MODULE int REXP_SUM_WIDTH = SUBNORM_MUL_UNFL ? (REXP_WIDTH + 1) : (REXP_WIDTH + 2)
)
(
    // Input operands
    input  logic [OP_WIDTH - 1:0]       op_a_in,
    input  logic [OP_WIDTH - 1:0]       op_b_in,

    // Output
    output logic [EXT_MANT_WIDTH - 1:0] ext_mant_a_out,
    output logic [EXT_MANT_WIDTH - 1:0] ext_mant_b_out,
    output logic [REXP_SUM_WIDTH - 1:0] prod_exp_out,

    output preproc_flags_s              flags_out
);

`HSF2_MANTISSA_TYPEDEF(MANTISSA_WIDTH);
`HSF2_EXPONENT_TYPEDEF(EXPONENT_WIDTH);
`HSF2_FP_TYPEDEF(EXPONENT_WIDTH, MANTISSA_WIDTH);

`HSF2_EXT_MANT_TYPEDEF(MANTISSA_WIDTH);

localparam int MANT_LZC_WIDTH = $clog2(MANTISSA_WIDTH + 1);

typedef logic [EXT_LZC_WIDTH - 1:0] lzc_t;
typedef logic [MANT_LZC_WIDTH - 1:0] mlzc_t;
typedef logic signed [REXP_WIDTH - 1:0] rexp_t;
typedef logic signed [REXP_SUM_WIDTH - 1:0] prod_rexp_t;

// FP format structure
fp_s           op_a_fp;
fp_s           op_b_fp;

// Special result flags (pre-determined by input operands)
logic          result_zero;

// Denormalized number flag
logic          op_a_denorm;
logic          op_b_denorm;

// Exponent flag
logic          op_a_exp_zero;
logic          op_b_exp_zero;

// Assign input operators to FP format
assign op_a_fp               = fp_s'(op_a_in);
assign op_b_fp               = fp_s'(op_b_in);

// Special result generator for NaN/infinity/zero values
// Sideband for denorm numbers and result sign
hsf2_sp_result_gen #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH)
)
sp_result_gen_inst
(
    .op_a_in      (op_a_in              ),
    .op_b_in      (op_b_in              ),
    .result_nan   (flags_out.result_nan ),
    .result_inf   (flags_out.result_inf ),
    .result_zero  (result_zero          ),
    .op_a_denorm  (op_a_denorm          ),
    .op_b_denorm  (op_b_denorm          ),
    .op_a_exp_zero(op_a_exp_zero        ),
    .op_b_exp_zero(op_b_exp_zero        ),
    .result_sign  (flags_out.result_sign)
);

assign flags_out.result_zero = result_zero;

`GENERATE_START
if (SUBNORM_MUL_UNFL == 1) begin : g_subnorm_mul_unfl
    // For linter: avoid unused bits
    logic          _unused_ok;

    fp_s      op_x;          // Normal operand X
    fp_s      op_y;          // Normal or sub-normal operand Y
    logic     op_y_subnorm;  // Is Y a sub-normal number
    mlzc_t    op_y_mant_lzc; // Leading zero of Y's mantissa

    fp_mant_t op_y_mant_sft;

    // Tiny non-zero number is sub-normal * sub-normal
    // It is equivalent to mant = 0, G, R = 0, sticky = 1
    assign flags_out.tiny_zero     = !result_zero && op_a_denorm && op_b_denorm;

    // For any sub-normal x sub-normal, the result will be tiny_zero
    // Numbers processed by following procedure should have
    // at least one normal number
    assign op_x                    = op_a_exp_zero ? op_b_fp : op_a_fp;
    assign op_y                    = op_a_exp_zero ? op_a_fp : op_b_fp;
    assign op_y_subnorm            = op_a_exp_zero ? 1'b1 : op_b_exp_zero;

    // Count leading zeros for operand Y's mantissa
    hsf2_hblzc #(
        .DATA_WIDTH        (MANTISSA_WIDTH),
        .LZC_BLK_WIDTH_EXP2(2             )
    )
    lzc_mant_y_inst
    (
        .din(op_y.mantissa),
        .lzc(op_y_mant_lzc)
    );

    hsf2_lshift #(
        .DATA_WIDTH      (MANTISSA_WIDTH),
        .SFT_AMOUNT_WIDTH($bits(mlzc_t) ),
        .RADIX_EXP2      (2             )
    )
    lsft_subnorm_y_inst
    (
        .data_in (op_y.mantissa),
        .sft_in  (op_y_mant_lzc),
        .data_out(op_y_mant_sft)
    );

    // Assign the mantissas. Both
    assign ext_mant_a_out          = {1'b1, op_x.mantissa};
    if (MANTISSA_WIDTH == 1) begin : g_mant_width_one
        assign ext_mant_b_out = {1'b1, op_y_subnorm ? 1'b0 : op_y.mantissa};
    end : g_mant_width_one
    else begin : g_mant_width_other
        assign ext_mant_b_out = {1'b1,
                op_y_subnorm ?
                {op_y_mant_sft[MANTISSA_WIDTH - 2:0], 1'b0} : op_y.mantissa};
    end : g_mant_width_other

    // Product exponent result calculation
    assign prod_exp_out            = prod_rexp_t'({1'b0, op_x.exp})
        + (op_y_subnorm ? -prod_rexp_t'({1'b0, op_y_mant_lzc}) : prod_rexp_t'({1'b0, op_y.exp}))
        - prod_rexp_t'(EXP_BIAS_U);

    // For linter: avoid unused bits
    assign _unused_ok              = &{1'b0,
            op_x.sign, op_y.sign, op_y_mant_sft[MANTISSA_WIDTH - 1]};
end : g_subnorm_mul_unfl
else begin : g_subnorm_mul_small_e
    // Fallback to full LZC route
    // when exponent too small or exponent bias < mantissa width + 2
    fp_ext_mant_t ext_mant_a;
    fp_ext_mant_t ext_mant_b;

    // LZC of mantissa of de-normalized numbers
    lzc_t lzc_mant_a;
    lzc_t lzc_mant_b;

    // Real exponent
    rexp_t rexp_a;
    rexp_t rexp_b;

    assign ext_mant_a              = {!op_a_exp_zero, op_a_fp.mantissa};
    assign ext_mant_b              = {!op_b_exp_zero, op_b_fp.mantissa};

    assign flags_out.tiny_zero     = 1'b0;

    // Leading zero counter for de-normalized numbers
    hsf2_hblzc
    #(
        .DATA_WIDTH        ($bits(fp_ext_mant_t)),
        .LZC_BLK_WIDTH_EXP2(2                   )
    )
    lzc_mant_a_inst
    (
        .din(ext_mant_a),
        .lzc(lzc_mant_a)
    );

    hsf2_hblzc
    #(
        .DATA_WIDTH        ($bits(fp_ext_mant_t)),
        .LZC_BLK_WIDTH_EXP2(2                   )
    )
    lzc_mant_b_inst
    (
        .din(ext_mant_b),
        .lzc(lzc_mant_b)
    );

    // Exponent extract
    hsf2_exp_extract
    #(
        .EXPONENT_WIDTH(EXPONENT_WIDTH),
        .LZC_WIDTH     (EXT_LZC_WIDTH )
    )
    exp_a_extract_inst
    (
        .exp_in   (op_a_fp.exp),
        .denorm_in(op_a_denorm),
        .lzc_in   (lzc_mant_a ),
        .real_exp (rexp_a     )
    );

    hsf2_exp_extract
    #(
        .EXPONENT_WIDTH(EXPONENT_WIDTH),
        .LZC_WIDTH     (EXT_LZC_WIDTH )
    )
    exp_b_extract_inst
    (
        .exp_in   (op_b_fp.exp),
        .denorm_in(op_b_denorm),
        .lzc_in   (lzc_mant_b ),
        .real_exp (rexp_b     )
    );

    // Exponent summary
    hsf2_exp_sum #(
        .EXPONENT_WIDTH(EXPONENT_WIDTH),
        .REXP_WIDTH    (REXP_WIDTH    )
    )
    rexp_sum_inst
    (
        .rexp_a_in(rexp_a      ),
        .rexp_b_in(rexp_b      ),
        .prod_exp (prod_exp_out)
    );

    // Force normalized mantissa
    // For numbers already normalized, we pass the extend mantissa
    // For denormalized numbers, we pass left shifted mantissa which
    //     set the MSB of mantissa to 1
    hsf2_lshift
    #(
        .DATA_WIDTH      ($bits(fp_ext_mant_t)),
        .SFT_AMOUNT_WIDTH($bits(lzc_t)        )
    )
    denorm_mant_a_lsft_inst
    (
        .data_in (ext_mant_a    ),
        .sft_in  (lzc_mant_a    ),
        .data_out(ext_mant_a_out)
    );

    hsf2_lshift
    #(
        .DATA_WIDTH      ($bits(fp_ext_mant_t)),
        .SFT_AMOUNT_WIDTH($bits(lzc_t)        )
    )
    denorm_mant_b_lsft_inst
    (
        .data_in (ext_mant_b    ),
        .sft_in  (lzc_mant_b    ),
        .data_out(ext_mant_b_out)
    );

    // For linter
    logic _unused_ok;
    assign _unused_ok              = &{1'b0, op_a_fp.sign, op_b_fp.sign};
end : g_subnorm_mul_small_e
`GENERATE_END
endmodule : hsf2_preproc
