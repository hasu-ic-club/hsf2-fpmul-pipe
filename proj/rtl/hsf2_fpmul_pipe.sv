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
// FILE NAME: hsf2_fpmul_pipe.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: Re-architected 3-stage pipeline (Preproc -> ALU -> Postproc)
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
// 0.2        O. Tsusaki    2026/11/23    Fix some corner cases in
//                                        different rounding modes.
//                                        Verficated by using new
//                                        parameterized regression test.
// 1.0        O. Tsusaki    2026/12/12    Re-slice pipeline to Preproc -> ALU -> Postproc
//                                        for PPA optimization, and add optional
//                                        EN_LAST_CTRL_PIPE control register parameter.
//-------------------------------------------------------------------------
// PURPOSE: Pipelined floating-point multiplier
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME    RANGE           DESCRIPTION                    DEFAULT VALUE
// EXPONENT_WIDTH    1-32            Exponent bit width             8
// MANTISSA_WIDTH    1-128           Mantissa bit width             23
// FP_ROUND_MODE     fp_round_mode_e Floating point rounding        FP_ROUND_MODE_TIES_TO_EVEN
//                                   mode
// EN_LAST_CTRL_PIPE BOOL_FALSE/     Enable or disable the control  BOOL_FALSE
//                   BOOL_TRUE       (handshake) signal register
//                                   in last stage of pipeline.
//                                   This increases the area but
//                                   breaks the path of the READY
//                                   signal, improves the timing
//                                   of cascaded modules.
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf2_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Pipelined floating-point multiplier
module hsf2_fpmul_pipe
import hs_ifr_misc_typedefs_pkg::*;
import hsf2_typedef_pkg::*;
#(
    parameter int             EXPONENT_WIDTH    = 8,
    parameter int             MANTISSA_WIDTH    = 23,
    parameter fp_round_mode_e FP_ROUND_MODE     = FP_ROUND_MODE_TIES_TO_EVEN,
    parameter bool_e          EN_LAST_CTRL_PIPE = BOOL_FALSE,
    `LP_MODULE int OP_WIDTH = 1 + EXPONENT_WIDTH + MANTISSA_WIDTH
)
(
    // Clock & reset
    input  logic                  clk,
    input  logic                  aresetn,

    // Operators input (handshake)
    input  logic [OP_WIDTH - 1:0] op_a_in,
    input  logic [OP_WIDTH - 1:0] op_b_in,
    input  logic                  op_valid,
    output logic                  op_ready,

    // Result output (handshake)
    output logic [OP_WIDTH - 1:0] result_out,
    output logic                  result_valid,
    input  logic                  result_ready,

    // Exception output (sync with result)
    output logic                  exception_out,    // Indicate the result has exception value (NaN/infinite)
    output logic                  nan_out,          // Indicate the result is NaN
    output logic                  inf_out           // Indicate the result is infinite
);

`HSF2_FP_TYPEDEF(EXPONENT_WIDTH, MANTISSA_WIDTH);
`HSF2_EXPONENT_TYPEDEF(EXPONENT_WIDTH);
`HSF2_EXT_MANT_TYPEDEF(MANTISSA_WIDTH);

localparam `HSF2_EXP_BIAS_U_DEF(EXPONENT_WIDTH);
localparam `HSF2_SUBNORM_MUL_UNFL_DETE(EXPONENT_WIDTH, MANTISSA_WIDTH);
localparam int EXT_MANT_WIDTH = MANTISSA_WIDTH + 1;
localparam int EXT_LZC_WIDTH  = $clog2(EXT_MANT_WIDTH + 1);
localparam int REXP_WIDTH     = hs_math_basic_pkg::max(EXPONENT_WIDTH, EXT_LZC_WIDTH) + 1;
localparam int REXP_SUM_WIDTH = SUBNORM_MUL_UNFL ? (REXP_WIDTH + 1) : (REXP_WIDTH + 2);
localparam int SFT_DATA_WIDTH = MANTISSA_WIDTH + 5;
localparam int SFT_AMT_WIDTH  = $clog2(SFT_DATA_WIDTH + 1);

typedef logic signed [REXP_SUM_WIDTH - 1:0] prod_rexp_t;
typedef logic        [SFT_DATA_WIDTH - 1:0] sft_data_t;
typedef logic        [SFT_AMT_WIDTH - 1:0]  sft_amt_t;

// Packed structures for inter-stage data path
typedef struct packed
{
    fp_ext_mant_t   ext_mant_a;
    fp_ext_mant_t   ext_mant_b;
    prod_rexp_t     prod_exp;
    preproc_flags_s flags;
} preproc_alu_dp_s;

typedef struct packed
{
    sft_data_t  sft_data;
    sft_amt_t   rsft_amount;
    fp_exp_t    exp_renorm;
    alu_flags_s flags;
} alu_postproc_dp_s;

typedef struct packed
{
    fp_s              result;
    exception_flags_s exception_flags;
} postproc_out_dp_s;

// Inter-stage handshake
logic             preproc_alu_hs_valid;
logic             preproc_alu_hs_ready;

logic             alu_postproc_hs_valid;
logic             alu_postproc_hs_ready;

// Inter-stage data path
preproc_alu_dp_s  preproc_out;
preproc_alu_dp_s  alu_in;

alu_postproc_dp_s alu_out;
alu_postproc_dp_s postproc_in;

postproc_out_dp_s postproc_out;
postproc_out_dp_s output_dp;

// Stage I: Operand preprocessing
hsf2_preproc #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH)
)
preproc_inst (
    .op_a_in       (op_a_in               ),
    .op_b_in       (op_b_in               ),
    .ext_mant_a_out(preproc_out.ext_mant_a),
    .ext_mant_b_out(preproc_out.ext_mant_b),
    .prod_exp_out  (preproc_out.prod_exp  ),
    .flags_out     (preproc_out.flags     )
);

// Pipeline slice between preproc and ALU
hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE              ),
    .CTRL_PIPE      (BOOL_FALSE             ),
    .DATA_PIPE      (BOOL_TRUE              ),
    .STROBE_UNIT    ($bits(preproc_alu_dp_s)),
    .DATA_TYPE      (preproc_alu_dp_s       )
)
preproc_alu_pipe_inst
(
    .clk       (clk                 ),
    .aresetn   (aresetn             ),
    .in_data   (preproc_out         ),
    .in_valid  (op_valid            ),
    .in_last   ('0                  ),
    .in_ready  (op_ready            ),
    .in_strobe ('0                  ),
    .out_data  (alu_in              ),
    .out_valid (preproc_alu_hs_valid),
    .out_last  (                    ),
    .out_ready (preproc_alu_hs_ready),
    .out_strobe(                    )
);

// Stage II: Core multiplication and renormalization pre-calculation
hsf2_alu #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH)
)
alu_inst (
    .ext_mant_a_in  (alu_in.ext_mant_a  ),
    .ext_mant_b_in  (alu_in.ext_mant_b  ),
    .prod_exp_in    (alu_in.prod_exp    ),
    .flags_in       (alu_in.flags       ),
    .sft_data_out   (alu_out.sft_data   ),
    .rsft_amount_out(alu_out.rsft_amount),
    .exp_renorm_out (alu_out.exp_renorm ),
    .flags_out      (alu_out.flags      )
);

// Pipeline slice between ALU and postproc
hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE               ),
    .CTRL_PIPE      (BOOL_FALSE              ),
    .DATA_PIPE      (BOOL_TRUE               ),
    .STROBE_UNIT    ($bits(alu_postproc_dp_s)),
    .DATA_TYPE      (alu_postproc_dp_s       )
)
alu_postproc_pipe_inst
(
    .clk       (clk                  ),
    .aresetn   (aresetn              ),
    .in_data   (alu_out              ),
    .in_valid  (preproc_alu_hs_valid ),
    .in_last   ('0                   ),
    .in_ready  (preproc_alu_hs_ready ),
    .in_strobe ('0                   ),
    .out_data  (postproc_in          ),
    .out_valid (alu_postproc_hs_valid),
    .out_last  (                     ),
    .out_ready (alu_postproc_hs_ready),
    .out_strobe(                     )
);

// Stage III: Jam right-shift, GRS rounding and packing
hsf2_postproc #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH),
    .MANTISSA_WIDTH(MANTISSA_WIDTH),
    .FP_ROUND_MODE (FP_ROUND_MODE )
)
postproc_inst (
    .sft_data_in   (postproc_in.sft_data       ),
    .rsft_amount_in(postproc_in.rsft_amount    ),
    .exp_renorm_in (postproc_in.exp_renorm     ),
    .flags_in      (postproc_in.flags          ),
    .result_out    (postproc_out.result        ),
    .exception_out (postproc_out.exception_flags)
);

// Pipeline slice between postproc and output
hs_dpath_skid_buffer #(
    .FULL_THROUGHPUT(BOOL_TRUE               ),
    // Last pipe's control signal register can be enabled by
    // user's option
    .CTRL_PIPE      (EN_LAST_CTRL_PIPE       ),
    .DATA_PIPE      (BOOL_TRUE               ),
    .STROBE_UNIT    ($bits(postproc_out_dp_s)),
    .DATA_TYPE      (postproc_out_dp_s       )
)
postproc_out_pipe_inst
(
    .clk       (clk                  ),
    .aresetn   (aresetn              ),
    .in_data   (postproc_out         ),
    .in_valid  (alu_postproc_hs_valid),
    .in_last   ('0                   ),
    .in_ready  (alu_postproc_hs_ready),
    .in_strobe ('0                   ),
    .out_data  (output_dp            ),
    .out_valid (result_valid         ),
    .out_last  (                     ),
    .out_ready (result_ready         ),
    .out_strobe(                     )
);

assign result_out    = output_dp.result;
assign exception_out = |output_dp.exception_flags;
assign nan_out       = output_dp.exception_flags.is_nan;
assign inf_out       = output_dp.exception_flags.is_inf;

endmodule : hsf2_fpmul_pipe
