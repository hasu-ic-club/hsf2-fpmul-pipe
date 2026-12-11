# HSF2 Pipelined Floating Point Multiplier (FPMUL-PIPE)

[![License: MIT](https://img.shields.io/badge/License-SHL--2.1-blue.svg)](LICENSE)
[![Language: SystemVerilog](https://img.shields.io/badge/Language-SystemVerilog-informational.svg)](proj)
[![Package Manager: FuseSoC](https://img.shields.io/badge/Package%20Manager-FuseSoC-success.svg)](https://github.com/olofk/fusesoc)
[![CI Lint & Sim](https://github.com/hasu-ic-club/hsf2-fpmul-pipe/actions/workflows/ci-lint-sim-verilator.yml/badge.svg)](https://github.com/hasu-ic-club/hsf2-fpmul-pipe/actions/workflows/ci-lint-sim-verilator.yml)

HSF2 is a pipelined parameterized ANY-precision floating point multiplier designed for high-performance computing applications. 
It can be configured to support various floating point formats by adjusting the parameters for exponent and mantissa widths.

This IP is pipelined to achieve high throughput, making it suitable for applications requiring fast floating point arithmetic operations.

## Recent Updates
### Dec 12, 2026
Re-architected the 3-stage pipeline (`Preproc` → `ALU` → `Postproc`) to significantly improve fMax and reduce combinational area while preserving the 3-cycle latency (II = 1):

- **Stage I (`Preproc`)**: Split operand classification, subnormal normalization, and exponent summation into a dedicated preprocessing stage so mantissa multiplication no longer shares a cycle with pre-normalization. When `bias >= MANTISSA_WIDTH + 2`, subnormal x subnormal products are detected directly as tiny nonzero underflow, allowing operand swapping to share a single `hsf2_hblzc` and `hsf2_lshift` (with an automatic dual-path fallback for narrow-exponent formats such as `fp4_e2m1` and `e1m3`). Upgraded `hsf2_hblzc` to LSB zero-padding with power-of-2 block concatenation (eliminating the block adder and pad subtractor) and upgraded `hsf2_lshift` to a configurable radix-N (default radix-4) barrel shifter.
- **Stage II (`ALU`)**: Isolated the mantissa multiplier (`hsf2_cmul`) in the second stage and moved exponent adjustment, saturated subnormal right-shift amount calculation, and finite overflow pre-computation to run in parallel with multiplication.
- **Stage III (`Postproc`)**: Merged renormalization and post-processing into the final stage. Replaced the serial `hsf2_grs_rshift` with `hsf2_jam_rshift` (reused from HSF3, combining radix-4 shifting with parallel grouped sticky-bit generation) and simplified rounding/packing by computing the exponent carry in parallel with the mantissa incrementer without a post-rounding shift mux.
- Added the optional `EN_LAST_CTRL_PIPE` parameter (from HSF3) to enable control-signal registers in the final pipeline stage, breaking combinational `READY` paths in cascaded module chains.

### Dec 10, 2026
We've found some performance problems of our architecture design. We would optimize this in future.

We've migrated from the MIT License to the **SHL-2.1 License**!

Don't worry, SHL-2.1 is a hardware-focused license based on Apache License 2.0, designed to remain just as permissive as the MIT License while addressing the specific needs of hardware design.

For more details, please refer to the [License](#license) section.

### Nov 23, 2026

Version 0.2 includes the following fixes.

- Fixed the sign of zero products, including products that underflow to zero.
- Fixed underflow handling so tiny nonzero products can round to the smallest subnormal value in the appropriate directed rounding mode.
- Fixed overflow handling for all four rounding modes. The multiplier now returns infinity or the largest finite value with the correct sign and sets the result flags accordingly.
- Fixed special-value handling for formats with a one-bit exponent.
- Fixed out-of-range bit selections in the shifters and ALU for narrow formats.

We've updated the reference model and enabled a new regression flow. A single command now tests every exponent and mantissa width pair (`E`, `M`) in the regression matrix in all four rounding modes, giving us broader test coverage.

*Note: We have now introduced AI agent tools to assist with bug analysis, test script development, and documentation generation.  
All modifications and suggestions produced by AI are subject to our manual review and approval. We remain actively involved throughout the process, ensuring that we fully understand, verify, and maintain control over all AI-generated content and changes.*

## Features
- Fully pipelined architecture with II = 1
- Parameterized exponent and mantissa widths (`EXPONENT_WIDTH`: 1–32, `MANTISSA_WIDTH`: 1–128)
- Parameterized IEEE 754 rounding modes (`FP_ROUND_MODE`):
  - Round to Nearest, Ties to Even (`0`)
  - Round Toward Zero (`1`)
  - Round Toward Positive Infinity (`2`)
  - Round Toward Negative Infinity (`3`)
- Full IEEE 754 exception handling for NaN, Infinity, signed zeros, and subnormal operands/results
- Multi-simulator Cocotb verification (Verilator, Cadence Xcelium, Synopsys VCS) and multi-tool static lint (Slang, Verilator, Verible)


## Getting Started
### Environment Requirements
This IP is organized with [FuseSoC](https://github.com/olofk/fusesoc) and verified using **Pytest + FuseSoC + Edalize + Cocotb 2.0** (requires Python `>= 3.10`).

Install the Python environment with `uv` (recommended) or `pip`:

```bash
# Recommended: uv
uv sync

# Or standard pip inside a virtual environment
pip install -e .
```

External EDA tools expected on `PATH`:
- **Simulation**: `verilator` (default, `>= 5.x`), `xrun` (Cadence Xcelium), `vcs` (Synopsys VCS)
- **Static Lint**: `slang`, `verilator`, `verible-verilog-lint` (missing linters are automatically skipped)

### RTL Infrastructure Dependencies
This IP core depends on the [Hasunosora HDL Infrastructure Library](https://github.com/hasu-ic-club/hasunosora-hdl-infra).
The library is pre-configured in [`fusesoc.conf`](fusesoc.conf). Fetch or update it before running lint or simulation:

```bash
uv run fusesoc --config=fusesoc.conf library update
```
### Running Lint and Simulation with Pytest

Run commands from the repository root:

```bash
# Run everything (static lint + all Cocotb simulations on Verilator)
uv run pytest

# Run static lint only (Slang, Verilator, Verible)
uv run pytest -m lint
uv run pytest -m lint --lint-tools=slang,verilator

# Run Cocotb simulations only (default simulator: Verilator)
uv run pytest -m sim

# Filter by format or rounding mode
uv run pytest -m sim -k "fp32_rne"
uv run pytest -m sim -k "fp8"
uv run pytest -m sim -k "rtn"

# Switch simulator backend to Cadence Xcelium or Synopsys VCS
uv run pytest -m sim --tool=xcelium -k "fp32_rne"
uv run pytest -m sim --tool=vcs -k "fp32_rne"

# Choose a stimulus profile (defined in test/sim_config.yaml: quick, default, long)
uv run pytest -m sim --profile=quick
uv run pytest -m sim --profile=long -k "fp32_rne"

# Override RNG seed, random vector count, or extra simulation options
uv run pytest -m sim -k "fp32_rne" --seed=12345 --cycles=500
uv run pytest -m sim -k "e1m3_rne" --sim-opt exhaustive_bits=5 --sim-opt max_stall_cycles=2048

# Run a single Cocotb test function inside a case
COCOTB_TEST_FILTER=directed_extremes uv run pytest -m sim -k "fp32_rne"

# Dump waveforms (auto-selects format per simulator, saved under build/pytest/)
#   verilator -> dump.vcd | xcelium -> ida.db (fallback: waves.shm) | vcs -> waves.fsdb (fallback: waves.vpd)
uv run pytest -m sim -k "fp32_rne" --waves
uv run pytest -m sim -k "fp32_rne" --wave-format=fst
uv run pytest -m sim -k "fp32_rne" --tool=xcelium --waves
uv run pytest -m sim -k "fp32_rne" --tool=vcs --wave-format=vpd
```

#### Pytest CLI Options

| Option | Default | Description |
| --- | --- | --- |
| `--tool` | `verilator` | Simulator backend (`verilator`, `xcelium`, `vcs`, ...) |
| `--profile` | `default` | Stimulus profile in [`test/sim_config.yaml`](test/sim_config.yaml) (`quick`, `default`, `long`) |
| `--seed` | *(from config)* | Global RNG seed (integer or `random`) |
| `--cycles` | *(from config)* | Override `random_cycles` (number of random vectors per test) |
| `--sim-opt KEY=VALUE` | *(none)* | Repeatable override for `sim_config.yaml` options (e.g. `exhaustive_bits=6`, `max_stall_cycles=2048`, `min_drain_cycles=128`) |
| `--waves` | `false` | Enable waveform capture (`vcd` / `ida` / `shm` / `fsdb` / `vpd`) |
| `--wave-format` | `auto` | Explicit waveform format (`vcd`, `fst`, `ida`, `shm`, `fsdb`, `vpd`); implies `--waves` |
| `--lint-tools` | `slang,verilator,verible` | Comma-separated linters enabled for [`test/test_ip.py`](test/test_ip.py) (`test_core_lint`) |
| `--sim-config` | `test/sim_config.yaml` | Path to global simulation config YAML |
| `--cases` | `proj/tb/cases.yaml` | Comma-separated path(s) to custom `cases.yaml` manifest(s) |

### Standalone Execution via FuseSoC

You can also invoke the `lint` or `sim` targets directly through FuseSoC for arbitrary parameter combinations:

```bash
# Static Verilator lint
uv run fusesoc --config=fusesoc.conf run --target=lint hasunosora:arith:fpmul_pipe

# Standalone Cocotb simulation with Verilator
PYTHONPATH="$PWD/proj/tb" \
  uv run fusesoc --config=fusesoc.conf run --target=sim hasunosora:arith:fpmul_pipe \
  --tool=verilator --EXPONENT_WIDTH=8 --MANTISSA_WIDTH=23 --FP_ROUND_MODE=0
```

#### Core Parameters (`sim` Target)

| Parameter | Default | Description |
| --- | --- | --- |
| `EXPONENT_WIDTH` | `8` | Exponent bit width (1–32) |
| `MANTISSA_WIDTH` | `23` | Mantissa bit width (1–128) |
| `FP_ROUND_MODE` | `0` | `0`: RNE (ties to even), `1`: RTZ, `2`: RTP (+inf), `3`: RTN (-inf) |

## Testing

The regression manifest [`proj/tb/cases.yaml`](proj/tb/cases.yaml) covers **36 configurations**:
- **9 formats × 4 rounding modes**: FP64 (`11:52`), FP32 (`8:23`), FP16 (`5:10`), BF16 (`8:7`), FP8 E4M3 (`4:3`), FP8 E5M2 (`5:2`), FP4 E2M1 (`2:1`), `E=1` edge (`1:3`), and `M=1` edge (`3:1`)

Each configuration runs the same 5 Cocotb tests in [`proj/tb/cocotb_hsf2_fpmul_pipe.py`](proj/tb/cocotb_hsf2_fpmul_pipe.py) against the arbitrary-precision Python reference model [`proj/tb/floating_point.py`](proj/tb/floating_point.py), checking the product bits along with the NaN, infinity, and exception flags:

| Test Function | Description |
| --- | --- |
| `directed_extremes` | Checks signed zeros, NaNs, infinities, midpoint tie-breaking and sticky bits, overflow boundaries, subnormal rounding/promotion, underflow to zero, extreme exponent cancellation (huge × tiny), and denormalization right-shift boundaries. |
| `random_binary` | Generates uniform random operand bit patterns across the entire encoding space, including special values. |
| `random_finite` | Generates finite operands biased toward boundary exponents, near-overflow/near-min-normal product exponents, and denormalization right-shift boundaries, with input gaps (`0.85`) and output backpressure (`0.70`). |
| `exhaustive_small_width` | Checks every ordered pair of operand encodings for small formats up to `exhaustive_bits` total width (default `5` bits, covering `fp4_e2m1`, `e1m3`, and `e3m1`). |
| `flow_control` | Verifies exact pipeline latency and II = 1 streaming, stall stability and full-capacity buffering under output backpressure, and mid-flight reset flushing. |

Stimulus profiles (`quick`: 200 random vectors, `default`: 2000, `long`: 100000), `seed`, `reset_cycles`, `clk_period_ns`, `exhaustive_bits`, `max_stall_cycles`, and `min_drain_cycles` are configured in [`test/sim_config.yaml`](test/sim_config.yaml).

## Known Issues
There are some bugs of rounding mode in v0.1 version and we fixed them in v0.2.

Currently, we have not found any known issues with this IP core. If you encounter any problems or bugs, please report them by opening an issue in this repository.

## License
All hardware designs, RTL sources, constraints, and scripts in this repository are licensed under the Solderpad Hardware License, Version 2.1 (`Apache-2.0 WITH SHL-2.1`).

- See [LICENSE.SHL-2.1](LICENSE.SHL-2.1) for the Solderpad Hardware License v2.1 terms.
- See [LICENSE](LICENSE) for the underlying Apache License, Version 2.0 terms.

At your option, you may also treat this work as licensed under the standard Apache License, Version 2.0.

## Contributing
Contributions are welcome! If you find any issues or have suggestions for improvements, please open an issue or submit a pull request.