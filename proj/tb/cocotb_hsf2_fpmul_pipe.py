#+FHDR--------------------------------------------------------------------
# Copyright 2025-2026 Hasunosora IC Design Club
# SPDX-License-Identifier: Apache-2.0
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
#-------------------------------------------------------------------------
# FILE NAME: cocotb_hsf2_fpmul_pipe.py
# AUTHOR:    Onodera Tsusaki
# EMAIL:     apertureelectronic@outlook.com
#-------------------------------------------------------------------------
# RELEASE VERSION: 1.0
# VERSION DESCRIPTION: First Edition
#-------------------------------------------------------------------------
# RELEASES:
# VERSION    AUTHOR        RELEASE DATE  DESCRIPTION
# 1.0        O. Tsusaki    2026/12/11    First Edition
#-------------------------------------------------------------------------
# PURPOSE: Cocotb unit tests for hsf2_fpmul_pipe RTL module.
#
#-FHDR--------------------------------------------------------------------

from __future__ import annotations

from dataclasses import dataclass
from itertools import product

import cocotb

from floating_point import FloatingPoint, FloatingPointRoundingMode as Rounding
from fmul_testbench import FmulTestbench
from fmul_transactions import FmulInput
from hs_test.cocotb_utils import read_uint, settle, start_clock
from hs_test.sim_config import SimConfig, get_sim_config

@dataclass(frozen=True)
class Format:
    exp_bits: int
    mant_bits: int
    mode: Rounding
    # en_last_ctrl_pipe: bool
    latency: int

    @property
    def width(self) -> int:
        return 1 + self.exp_bits + self.mant_bits

    @property
    def exp_max(self) -> int:
        return (1 << self.exp_bits) - 1

    @property
    def min_normal(self) -> int:
        # Bit pattern of the smallest positive normal number (exp=1, frac=0).
        return 1 << self.mant_bits

    @property
    def sign_bit(self) -> int:
        return 1 << (self.exp_bits + self.mant_bits)

    @property
    def inf(self) -> int:
        return self.exp_max << self.mant_bits

    @property
    def aligned_width(self) -> int:
        # Matches RTL HSF3_MANTISSA_ALIGNED_TYPEDEF: (2 * M + 2) product bits + 2 guard/sticky.
        return 2 * self.mant_bits + 4

    @property
    def capacity(self) -> int:
        # Enabling last-stage control pipe turns the final slice into a 2-entry skid buffer.
        return self.latency # + int(self.en_last_ctrl_pipe)

    def encode_pow2(self, biased_exp: int) -> int:
        """Encode 2^(biased_exp - bias) as unsigned magnitude bits, or 0 on underflow."""
        if 1 <= biased_exp < self.exp_max:
            return biased_exp << self.mant_bits
        if 1 - self.mant_bits <= biased_exp <= 0:
            return self.min_normal >> (1 - biased_exp)
        return 0

async def _read_format(duv) -> Format:
    await settle()

    fmt = Format(
        exp_bits=read_uint(duv.tb_exponent_width),
        mant_bits=read_uint(duv.tb_mantissa_width),
        mode=Rounding(read_uint(duv.tb_fp_round_mode)),
        #en_last_ctrl_pipe=bool(read_uint(duv.tb_en_last_ctrl_pipe)),
        latency=read_uint(duv.tb_pipeline_latency),
    )

    assert 1 <= fmt.exp_bits <= 32 and 1 <= fmt.mant_bits <= 128, f"Unsupported RTL format {fmt}"
    assert fmt.latency > 0, f"Invalid pipeline latency {fmt.latency}"
    for port in (duv.op_a_in, duv.op_b_in, duv.result_out):
        assert len(port) == fmt.width, f"Port width {len(port)} disagrees with {fmt}"

    return fmt

async def _make_testbench(
    duv,
    tag: str,
    fmt: Format | None = None,
) -> tuple[FmulTestbench, Format, SimConfig]:
    if fmt is None:
        fmt = await _read_format(duv)

    cfg = get_sim_config()
    context = (
        f"E={fmt.exp_bits} M={fmt.mant_bits} mode={fmt.mode.name} "
        # f"ctrl_pipe={int(fmt.en_last_ctrl_pipe)} "
        f"seed={cfg.seed}"
    )
    cocotb.log.info("Test %s: %s", tag, context)

    def ref_model_mul(a, b):
        fp_a = FloatingPoint(fmt.mant_bits, fmt.exp_bits, a)
        fp_b = FloatingPoint(fmt.mant_bits, fmt.exp_bits, b)
        return FloatingPoint.mul(fp_a, fp_b, fmt.mode).get_binary()

    bench = FmulTestbench(
        duv,
        exponent_width=fmt.exp_bits,
        mantissa_width=fmt.mant_bits,
        pipeline_latency=fmt.latency,
        predictor=ref_model_mul,
        source_rng=cfg.make_rng(f"{tag}.source"),
        sink_rng=cfg.make_rng(f"{tag}.sink"),
        max_stall_cycles=int(cfg.extra.get("max_stall_cycles", 1024)),
        min_drain_cycles=int(cfg.extra.get("min_drain_cycles", 64)),
        context=context,
    )
    start_clock(duv.clk)
    return bench, fmt, cfg

def _directed_vectors(fmt: Format):
    # Part 1: Cartesian product of special values and boundary magnitudes (both signs).
    min_subnormal = 1
    max_subnormal = fmt.min_normal - 1
    max_finite = fmt.inf - 1
    min_nan = fmt.inf | 1
    max_nan = fmt.inf | max_subnormal
    magnitudes = {0, min_subnormal, max_subnormal, max_finite, fmt.inf, min_nan, max_nan}
    if fmt.exp_max > 1:
        one = fmt.encode_pow2(fmt.exp_max // 2)
        magnitudes.update((fmt.min_normal, fmt.min_normal + 1, max_finite - 1))
        magnitudes.update((one - 1, one, one + 1))
    signed = sorted(magnitudes | {value | fmt.sign_bit for value in magnitudes})
    for a, b in product(signed, repeat=2):
        yield FmulInput(a, b)

    if fmt.exp_max == 1:
        return

    # Part 2: Midpoint tie-breaking, overflow rescue, subnormal rounding, underflow, and extreme exponent cancellation.
    bias = fmt.exp_max // 2
    half, one, two = (fmt.encode_pow2(bias + offset) for offset in (-1, 0, 1))
    one_plus_ulp = one | 1
    one_plus_3ulp = one + 3
    just_below_one = one - 1
    # Below 1.0, normal spacing is 0.5 ulp (so 1 - 1 ulp is two steps down);
    # for E=2 (bias=1), 1.0 borders subnormals directly where one step is already 1 ulp.
    one_minus_ulp = one - (2 if bias > 1 else 1)
    one_and_half = one | (fmt.min_normal >> 1)
    one_and_half_plus_ulp = one_and_half + 1
    one_and_half_plus_2ulp = one_and_half + 2
    half_plus_ulp = half + 1
    half_ulp_at_one = fmt.encode_pow2(bias - fmt.mant_bits - 1)
    cases = {
        (one, one),                                       # exact identity, no shift, no rounding
        
        # Midpoint tie-breaking & sticky bit (in [1, 2) and [2, 4))
        (one_plus_ulp, one_plus_ulp),                     # G=0, S=1 (lowest product bit sets sticky only)
        (one_plus_ulp, one_minus_ulp),                    # product just below 1.0 with low sticky bit
        (one_plus_ulp, one_and_half),                     # exact midpoint, LSB=1, G=1, S=0 (RNE rounds up)
        (one_plus_3ulp, one_and_half),                    # exact midpoint, LSB=0, G=1, S=0 (RNE rounds down)
        (one_plus_ulp, one_and_half_plus_ulp),            # just above midpoint, LSB=0, G=1, S=1 (rounds up)
        (one_and_half, one_and_half_plus_2ulp),           # exact midpoint after 1-bit norm shift (in [2, 4))

        # Overflow & near-overflow boundary
        (max_finite, one),                                # exact max finite, no overflow
        (max_finite, just_below_one),                     # near-overflow boundary, stays finite
        (max_finite, one_plus_ulp),                       # minimal overflow (inf in RNE/RUP, max_finite in RTZ/RDN)
        (max_finite, two),                                # exponent overflow
        (max_finite, max_finite),                         # extreme exponent overflow (2 * emax, checks exp wraparound)

        # Subnormal rounding, promotion & tininess before vs. after rounding
        (fmt.min_normal, just_below_one),                 # exact midpoint at min_normal (tininess before vs. after rounding)
        (max_subnormal, one_plus_ulp),                    # subnormal rounds up to min_normal (tininess boundary)
        (max_subnormal, one),                             # exact subnormal pass-through
        (min_subnormal, one),                             # smallest subnormal pass-through (max CLZ shift)
        (max_subnormal, two),                             # exact subnormal-to-normal promotion
        (min_subnormal, two),                             # subnormal shift without promotion

        # Underflow to zero & extreme underflow
        (min_subnormal, just_below_one),                  # between 0.5*min_subnormal and min_subnormal
        (min_subnormal, half_plus_ulp),                   # just above 0.5*min_subnormal (RNE rounds up to min_subnormal)
        (min_subnormal, half),                            # exact half of smallest subnormal (RNE -> 0, RUP/RMM -> min_subnormal)
        (max_subnormal, max_subnormal),                   # subnormal * subnormal deep underflow with sticky
        (min_subnormal, min_subnormal),                   # extreme underflow (checks shift-count saturation, no wrap)

        # Extreme exponent cancellation (huge * tiny)
        (max_finite, fmt.min_normal),                     # exact cancellation to normal range (4 - 2*ulp)
        (max_finite, max_subnormal),                      # huge normal * max subnormal -> normal result
        (max_finite, min_subnormal),                      # huge normal * min subnormal -> checks no premature FTZ
    }

    # Denormalization right-shift boundaries
    #   1     : just enters subnormal range
    #   M     : MSB lands on min_subnormal (LSB)
    #   M + 1 : MSB lands on guard bit (exact 0.5 * min_subnormal midpoint)
    #   M + 2 : completely shifted out into sticky bit (checks shift saturation / sticky)
    denorm_shifts = (1, fmt.mant_bits, fmt.mant_bits + 1, fmt.mant_bits + 2)
    for shift in denorm_shifts:
        scale = fmt.encode_pow2(bias - shift)
        if scale:
            cases.add((fmt.min_normal, scale))        # sticky = 0 (exact tie at shift = M + 1)
            cases.add((fmt.min_normal | 1, scale))    # sticky = 1 (low bit must survive into sticky)

    for (a, b), sign_a, sign_b in product(
        sorted(cases), (0, fmt.sign_bit), (0, fmt.sign_bit)
    ):
        yield FmulInput(a | sign_a, b | sign_b)
        # Also test swapped multiplicands (b * a) when A and B differ.
        if a != b or sign_a != sign_b:
            yield FmulInput(b | sign_b, a | sign_a)


def _random_finite_vectors(fmt: Format, rng, count: int):
# Mix 4 equal buckets:
    #   0: uniform finite exponents
    #   1: boundary exponents (subnormal / min normal / bias / max normal)
    #   2: near-overflow and near-min-normal product exponents (normalization & tininess edges)
    #   3: denormalization right-shift boundaries around 1 .. mant_bits + 2
    max_exp = fmt.exp_max - 1
    bias = fmt.exp_max // 2
    edges = sorted({0, min(1, max_exp), bias, max(0, max_exp - 1), max_exp})
    boundary_prods = (0, 1, 2, max(0, max_exp - 1), max_exp, max_exp + 1)
    denorm_shifts = sorted({
        1, 2, max(1, fmt.mant_bits - 1), fmt.mant_bits, fmt.mant_bits + 1, fmt.mant_bits + 2
    })

    for index in range(count):
        exp_a, exp_b = (rng.randint(0, max_exp) for _ in range(2))
        sign_a, sign_b = (rng.choice((0, fmt.sign_bit)) for _ in range(2))
        bucket = index % 4
        if bucket == 1:
            exp_a, exp_b = (rng.choice(edges) for _ in range(2))
        elif bucket in (2, 3):
            if bucket == 2:
                target_exp = rng.choice(boundary_prods)
            else:
                target_exp = 1 - rng.choice(denorm_shifts)
            exp_sum = target_exp + bias
            lo = max(1, exp_sum - max_exp)
            hi = min(max_exp, exp_sum - 1)
            if lo <= hi:
                exp_a = rng.randint(lo, hi)
                exp_b = exp_sum - exp_a
            else:
                # Narrow-exponent fallback (e.g. E=2 where normal*normal cannot reach target_exp)
                exp_a = 0 if target_exp <= 0 else max_exp
                exp_b = rng.choice((0, min(1, max_exp))) if target_exp <= 0 else max_exp

        a = (exp_a << fmt.mant_bits) | rng.getrandbits(fmt.mant_bits)
        b = (exp_b << fmt.mant_bits) | rng.getrandbits(fmt.mant_bits)

        yield FmulInput(a | sign_a, b | sign_b)


@cocotb.test()
async def directed_extremes(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpmul.directed_extremes")
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(_directed_vectors(fmt))


@cocotb.test()
async def random_binary(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpmul.random_binary")
    rng = cfg.make_rng("fpmul.random_binary.vectors")
    vectors = (
        FmulInput(*(rng.getrandbits(fmt.width) for _ in range(2)))
        for _ in range(cfg.random_cycles)
    )
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(vectors)


@cocotb.test()
async def random_finite(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpmul.random_finite")
    rng = cfg.make_rng("fpmul.random_finite.vectors")
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(
        _random_finite_vectors(fmt, rng, cfg.random_cycles),
        source_probability=0.85,
        ready_probability=0.70,
    )


@cocotb.test()
async def exhaustive_small_width(duv) -> None:
    fmt = await _read_format(duv)
    cfg = get_sim_config()
    limit = int(cfg.extra.get("exhaustive_bits", 5))
    assert 0 <= limit <= 7, f"exhaustive_bits must be between 0 and 7, got {limit}"

    if fmt.width > limit:
        cocotb.log.info(
            "E=%d M=%d width=%d exceeds %d-bit exhaustive limit; skipping",
            fmt.exp_bits,
            fmt.mant_bits,
            fmt.width,
            limit,
        )
        return

    bench, _, _ = await _make_testbench(duv, "fpmul.exhaustive_small", fmt)
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(
        FmulInput(a, b) for a, b in product(range(1 << fmt.width), repeat=2)
    )


@cocotb.test()
async def flow_control(duv) -> None:
    bench, fmt, cfg = await _make_testbench(duv, "fpmul.flow_control")
    stall_vectors = [
        FmulInput(fmt.inf, 0),                                 # invalid (inf * 0 -> qNaN, NV)
        FmulInput(fmt.inf, fmt.min_normal | fmt.sign_bit),     # signed inf (-inf, no flags)
        FmulInput(1, 1),                                       # subnormal underflow (+0, UF|NX)
        FmulInput(1, fmt.sign_bit),                            # signed zero (-0, exact)
        FmulInput(fmt.inf | 1, fmt.min_normal),                # sNaN propagation (qNaN, NV)
        FmulInput(fmt.inf - 1, fmt.inf - 1),                   # overflow (+inf, OF|NX)
        FmulInput(fmt.min_normal, fmt.inf - 1),                # huge * tiny -> positive normal
        FmulInput(fmt.inf - 1, fmt.sign_bit | 1),              # huge * (-min_subnormal) -> negative normal
    ]
    assert len(stall_vectors) > fmt.capacity, (
        f"Need > {fmt.capacity} stall_vectors to trigger backpressure"
    )

    # 1. Full-throughput streaming without backpressure: verify exact latency and II = 1.
    await bench.reset(cycles=cfg.reset_cycles)
    stream_rng = cfg.make_rng("fpmul.flow_control.stream")
    await bench.run(_random_finite_vectors(fmt, stream_rng, 32))
    assert bench.scoreboard.checked == 32 and bench.stalled_input == 0, bench.context
    assert bench.first_out_cycle - bench.first_in_cycle == fmt.latency, bench.context
    assert bench.last_out_cycle - bench.first_out_cycle + 1 == bench.scoreboard.checked, (
        bench.context
    )

    # 2. Fill pipeline under output backpressure until stalled, hold 4 cycles, then release.
    await bench.reset(cycles=cfg.reset_cycles)
    pending: FmulInput | None = None
    remaining: list[FmulInput] = []
    for idx, vector in enumerate(stall_vectors):
        if not await bench.step(vector, ready=False):
            pending = vector
            remaining = stall_vectors[idx + 1 :]
            break
    assert pending is not None, f"{bench.context}: pipeline did not stall under backpressure"
    for _ in range(4):
        assert not await bench.step(pending, ready=False), bench.context
    assert (
        bench.accepted == fmt.capacity and bench.stalled_input and bench.stalled_output
    ), bench.context
    await bench.run([pending, *remaining])
    assert bench.scoreboard.checked == len(stall_vectors), bench.context

    # 3. Reset with transactions in flight and confirm stale results are flushed.
    await bench.reset(cycles=cfg.reset_cycles)
    for vector in stall_vectors[: fmt.capacity]:
        assert await bench.step(vector, ready=False), bench.context
    assert bench.scoreboard.pending == fmt.capacity and bench.scoreboard.checked == 0, bench.context
    await bench.reset(cycles=cfg.reset_cycles)
    await bench.run(
        [
            FmulInput(0, 0),
            FmulInput(1 | fmt.sign_bit, 0),
            FmulInput(fmt.inf | 1, 1),
        ]
    )
    assert bench.scoreboard.checked == 3, bench.context