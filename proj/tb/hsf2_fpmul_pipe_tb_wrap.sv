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
// FILE NAME: hsf2_fpmul_pipe_tb_wrap.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.2
// VERSION DESCRIPTION: Add debug parameter outputs
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1        O. Tsusaki    2026/11/23    Initial version
// 0.2        O. Tsusaki    2026/12/11    Add debug parameter outputs
//-------------------------------------------------------------------------
// PURPOSE: Cocotb testbench DUV wrapper for HSF2
//          This wrapper solved the problem that FP_ROUND_MODE can no be passed
//          as an enumeratable item in some simulator
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME  RANGE           DESCRIPTION             DEFAULT VALUE
// EXPONENT_WIDTH  1-32            Exponent bit width      8
// MANTISSA_WIDTH  1-128           Mantissa bit width      23
// FP_ROUND_MODE   fp_round_mode_s Floating point rounding FP_ROUND_MODE_TIES_TO_EVEN
//                                 mode
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"
`include "hsf2_macros.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

module hsf2_fpmul_pipe_tb_wrap
import hsf2_typedef_pkg::fp_round_mode_e;
#(
    parameter int EXPONENT_WIDTH = 8,
    parameter int MANTISSA_WIDTH = 23,
    parameter int FP_ROUND_MODE  = 0,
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
    output logic                  exception_out,      // Indicate the result has exception value (NaN/infinite)
    output logic                  nan_out,            // Indicate the result is NaN
    output logic                  inf_out,            // Indicate the result is infinite

    // Following signals are for debug/testbench inspection only
    output logic [31:0]           tb_exponent_width,
    output logic [31:0]           tb_mantissa_width,
    output logic [31:0]           tb_fp_round_mode,
    output logic [31:0]           tb_pipeline_latency
);

hsf2_fpmul_pipe #(
    .EXPONENT_WIDTH(EXPONENT_WIDTH                 ),
    .MANTISSA_WIDTH(MANTISSA_WIDTH                 ),
    .FP_ROUND_MODE (fp_round_mode_e'(FP_ROUND_MODE))
) duv
(
    .clk          (clk          ),
    .aresetn      (aresetn      ),
    .op_a_in      (op_a_in      ),
    .op_b_in      (op_b_in      ),
    .op_valid     (op_valid     ),
    .op_ready     (op_ready     ),
    .result_out   (result_out   ),
    .result_valid (result_valid ),
    .result_ready (result_ready ),
    .exception_out(exception_out),
    .nan_out      (nan_out      ),
    .inf_out      (inf_out      )
);

assign tb_exponent_width    = 32'(EXPONENT_WIDTH);
assign tb_mantissa_width    = 32'(MANTISSA_WIDTH);
assign tb_fp_round_mode     = 32'(FP_ROUND_MODE);
assign tb_pipeline_latency  = 32'(3);

endmodule : hsf2_fpmul_pipe_tb_wrap
