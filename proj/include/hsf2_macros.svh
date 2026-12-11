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
// FILE NAME: hsf2_macros.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.1a0
// VERSION DESCRIPTION: First Edition
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
//-------------------------------------------------------------------------
// PURPOSE: Macros for F2 floating point multiplier
//
//-------------------------------------------------------------------------
// PARAMETERS:
// PARAMETER NAME      RANGE       DESCRIPTION                 DEFAULT VALUE
// N/A
//-FHDR--------------------------------------------------------------------

`ifndef HSF2_MACROS_SVH
`define HSF2_MACROS_SVH

`define HSF2_MANTISSA_TYPEDEF(MANT_BW) typedef logic [MANT_BW - 1:0] fp_mant_t
`define HSF2_EXPONENT_TYPEDEF(EXP_BW) typedef logic [EXP_BW - 1:0] fp_exp_t

`define HSF2_EXP_BIAS_U_DEF(EXP_BW) longint unsigned EXP_BIAS_U = (64'd1 << (EXP_BW - 1)) - 64'd1
`define HSF2_SUBNORM_MUL_UNFL_DETE(EXP_BW, MANT_BW) bit SUBNORM_MUL_UNFL = (EXP_BW >= 3) && (EXP_BIAS_U >= 64'(MANT_BW + 2))

`define HSF2_EXT_MANT_TYPEDEF(MANT_BW) typedef logic [MANT_BW + 1 - 1:0] fp_ext_mant_t

`define HSF2_PROD_MANT_TYPEDEF(MANT_BW) typedef logic [MANT_BW * 2 + 2 - 1:0] fp_prod_mant_t

`define HSF2_FP_TYPEDEF(EXP_BW, MANT_BW) typedef struct packed \
{ \
    logic sign; \
    logic [EXP_BW  - 1:0] exp; \
    logic [MANT_BW - 1:0] mantissa; \
} fp_s

`endif // HSF2_MACROS_SVH
