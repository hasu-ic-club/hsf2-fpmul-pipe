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
// FILE NAME: hsf2_postproc.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 1.0
// VERSION DESCRIPTION: Merge renorm and post-proc to single stage
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/3     First Edition
// 0.2        O. Tsusaki    2026/11/23    Add finite overflow process logic
//                                        to this stage. All overflow determination
//                                        logic are moved to this stage.
//                                        Adjust the priority of overflow branch
//                                        to fix the overflow behaviour in different
//                                        rounding mode.
// 1.0        O. Tsusaki    2026/12/12    Merge renorm and post-proc to single stage
//                                        for new architecture.
//                                        This unit will be the last stage of the
//                                        FPMUL pipeline, and it will connect to
//                                        ALU directly.
//-------------------------------------------------------------------------
// PURPOSE: Postprocess stage of pipelined floating point multiplier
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

// Postprocess stage of pipelined floating point multiplier
module hsf2_postproc
import hsf2_typedef_pkg::*;
#(
    parameter int             EXPONENT_WIDTH = 8,
    parameter int             MANTISSA_WIDTH = 23,
    parameter fp_round_mode_e FP_ROUND_MODE  = FP_ROUND_MODE_TIES_TO_EVEN,
    `LP_MODULE int OP_WIDTH       = 1 + EXPONENT_WIDTH + MANTISSA_WIDTH,
    `LP_MODULE int SFT_DATA_WIDTH = MANTISSA_WIDTH + 5, // {cout, ext_mant, G, R, S}
    `LP_MODULE int SFT_AMT_WIDTH  = $clog2(SFT_DATA_WIDTH + 1)
)
(
    // Result under process input
    input  logic [SFT_DATA_WIDTH - 1:0] sft_data_in,
    input  logic [SFT_AMT_WIDTH - 1:0]  rsft_amount_in,
    input  logic [EXPONENT_WIDTH - 1:0] exp_renorm_in,

    // Flags
    input  alu_flags_s                  flags_in,

    // Output
    output logic [OP_WIDTH - 1:0]       result_out,
    output exception_flags_s            exception_out
);

`HSF2_FP_TYPEDEF(EXPONENT_WIDTH, MANTISSA_WIDTH);
`HSF2_MANTISSA_TYPEDEF(MANTISSA_WIDTH);
`HSF2_EXPONENT_TYPEDEF(EXPONENT_WIDTH);
`HSF2_EXT_MANT_TYPEDEF(MANTISSA_WIDTH);

localparam fp_exp_t MAX_EXPONENT  = {EXPONENT_WIDTH{1'b1}};          // Exponent all 1 (overflowed)
localparam fp_exp_t EDGE_EXPONENT = MAX_EXPONENT - fp_exp_t'(1);     // This is the real valid maximum exponent

typedef logic [SFT_DATA_WIDTH - 1:0] sft_data_t;

// For linter
logic               _unused_ok;

// Shifted data
sft_data_t          rsfted_data;
fp_ext_mant_t       mant_pre_rnd;
grs_s               rsfted_grs;

// Final rounding
logic               grs_rnd_up;
logic               exp_carry;
logic               finite_ovfl;

// Rounded mantissa
fp_ext_mant_t       rnd_mant;

// Final result
logic               ovfl_to_inf;
fp_mant_t           result_mant;
fp_exp_t            result_exp;
fp_s                result_fp;

// Input shifting
hsf2_jam_rshift #(
    .DATA_WIDTH       (SFT_DATA_WIDTH),
    .SFT_AMOUNT_WIDTH (SFT_AMT_WIDTH ),
    .RADIX_EXP2       (2             ),
    .JAM_GRP_SIZE_EXP2(2             )
)
renorm_jam_rsft_inst (
    .data_in (sft_data_in   ),
    .sft_in  (rsft_amount_in),
    .data_out(rsfted_data   )
);

// Unpack the shifted data
assign mant_pre_rnd         = rsfted_data[3 +: MANTISSA_WIDTH + 1];
assign rsfted_grs           = rsfted_data[0 +: $bits(rsfted_grs)];

// GRS rounding
hsf2_grs_round #(
    .MANTISSA_WIDTH(MANTISSA_WIDTH),
    .FP_ROUND_MODE (FP_ROUND_MODE )
)
grs_rnd_inst
(
    .sign_in     (flags_in.result_sign),
    .ext_mant_in (mant_pre_rnd        ),
    .grs_in      (rsfted_grs          ),
    .rnd_mant_out(rnd_mant            ),
    .rnd_cout    (                    ),
    .rnd_up_out  (grs_rnd_up          )
);

assign exp_carry            = (&mant_pre_rnd[MANTISSA_WIDTH - 1:0]) && grs_rnd_up;
assign finite_ovfl          = flags_in.finite_ovfl || (exp_carry && (exp_renorm_in == EDGE_EXPONENT));

// Result output
assign result_exp           = exp_renorm_in + EXPONENT_WIDTH'(exp_carry);
assign result_mant          = rnd_mant[MANTISSA_WIDTH - 1:0];

assign ovfl_to_inf          = (FP_ROUND_MODE == FP_ROUND_MODE_TIES_TO_EVEN) ||
    ((FP_ROUND_MODE == FP_ROUND_MODE_TOWARD_POSITIVE) && !flags_in.result_sign) ||
    ((FP_ROUND_MODE == FP_ROUND_MODE_TOWARD_NEGATIVE) && flags_in.result_sign);

always_comb begin : result_mux
    if (flags_in.result_nan) begin
        // Generate a NaN number
        result_fp.sign        = '0;
        result_fp.mantissa    = $bits(fp_mant_t)'(1);
        result_fp.exp         = MAX_EXPONENT;
    end
    else if (flags_in.result_inf) begin
        result_fp.sign        = flags_in.result_sign;
        result_fp.mantissa    = '0;
        result_fp.exp         = MAX_EXPONENT;
    end
    else if (finite_ovfl) begin
        if (ovfl_to_inf) begin
            result_fp.sign     = flags_in.result_sign;
            result_fp.exp      = MAX_EXPONENT;
            result_fp.mantissa = '0;
        end
        else begin
            result_fp.sign     = flags_in.result_sign;
            result_fp.exp      = EDGE_EXPONENT;
            result_fp.mantissa = '1;
        end
    end
    else begin
        result_fp.sign        = flags_in.result_sign;
        result_fp.mantissa    = result_mant;
        result_fp.exp         = result_exp;
    end
end : result_mux

assign result_out           = result_fp;

// Exception flags output
assign exception_out.is_nan = flags_in.result_nan;
assign exception_out.is_inf = !flags_in.result_nan && (flags_in.result_inf || finite_ovfl && ovfl_to_inf);

// For linter
assign _unused_ok           = &{1'b0, rsfted_data[SFT_DATA_WIDTH - 1], rnd_mant[MANTISSA_WIDTH]};

endmodule : hsf2_postproc
