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
// FILE NAME: hsf2_typedef_pkg.sv
// AUTHOR:    Onodera Tsusaki
// EMAIL:     apertureelectronic@outlook.com
//-------------------------------------------------------------------------
// RELEASE VERSION: 0.3
// VERSION DESCRIPTION: Fix some lint problems
//-------------------------------------------------------------------------
// RELEASES:
// VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
// 0.1a0      O. Tsusaki    2025/12/2     First Edition
// 0.2        O. Tsusaki    2026/11/23    Add flag signal 'finite_overflow'
//                                        between renorm and post-proc stage.
// 0.3        O. Tsusaki    2026/12/09    Fix some lint problems
//-------------------------------------------------------------------------
// PURPOSE: Type definitions for pipelined floating point multiplier
//
//-FHDR--------------------------------------------------------------------

`include "hs_ifr_global.svh"

`ifndef USE_DEFAULT_NETTYPE_WIRE
`default_nettype none
`else
`default_nettype wire
`endif

// Type definitions for pipelined floating point multiplier
package hsf2_typedef_pkg;
    typedef enum
    {
        FP_ROUND_MODE_TIES_TO_EVEN,
        FP_ROUND_MODE_TOWARD_ZERO,
        FP_ROUND_MODE_TOWARD_POSITIVE,
        FP_ROUND_MODE_TOWARD_NEGATIVE
    } fp_round_mode_e;

    typedef struct packed
    {
        logic guard;
        logic round;
        logic sticky;
    } grs_s;

    typedef struct packed
    {
        logic result_sign;
        logic result_inf;
        logic result_zero;
        logic result_nan;
        logic prod_cout;
        grs_s grs;
    } alu_flags_s;

    typedef struct packed
    {
        logic result_sign;
        logic result_inf;
        logic result_nan;
        logic finite_ovfl;
        grs_s grs;
    } renorm_flags_s;

    typedef struct packed
    {
        logic is_nan;
        logic is_inf;
    } exception_flags_s;
endpackage : hsf2_typedef_pkg
