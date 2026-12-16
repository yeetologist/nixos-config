# TUF A15 CPU Curve Optimizer tests — 2026-12-15

ASUS FA507UI, Ryzen 9 8945H, Linux 7.3.5, RyzenAdj 0.19.0 and ryzen_smu 0.1.7. AC power, Balanced platform profile, CPU boost off. No power limits or fan curves changed.

Each pair runs CO 0, cools down to within 3°C above the baseline starting temperature, then runs the negative offset. The utility requests CO 0 afterward. These are **Curve Optimizer steps**, not mV. SMU acknowledgement does not verify the actual voltage or offset. Peak Tctl is sampled between batches (92°C cutoff). Energy is CPU package energy from RAPL, not wall or battery energy.

Workload: `tuf-bench compare --offset -5 --batches 100` (run as root, varying the offset and batch count). Each of 16 workers computes one PBKDF2-HMAC-SHA256 known-answer test per batch. Negative time and energy deltas mean less time and energy than that row's own CO 0 run. A passing run is not a long-term stability certification or a compile/render benchmark.

## Initial measurements

Before explicitly setting CO 0, 100 batches took 11.585 s, 388.74 J, 33.56 W, peak 71.0°C. Prior CO unknown.

All paired values below are **CO 0 → test**. All computations returned correct results. Each pair ended with an acknowledged CO 0 request.

| CO | Batches | Seconds | Time Δ | Package J | Energy Δ | Avg W | Peak °C | Kernel check |
|---:|---:|---|---:|---|---:|---|---|---|
| -5 | 100 | 11.232 → 11.022 | -1.9% | 383.70 → 372.24 | -3.0% | 34.16 → 33.77 | 71.8 → 72.4 | Clean |
| -10 | 100 | 12.365 → 10.665 | -13.7% | 402.63 → 325.90 | -19.1% | 32.56 → 30.56 | 73.8 → 73.2 | Watchdog timeout |
| -5 | 300 | 29.678 → 28.839 | -2.8% | 1017.54 → 972.20 | -4.5% | 34.29 → 33.71 | 77.6 → 77.9 | Clean |

At 16:57:45 WIB during the first -10 test: `clocksource: Watchdog remote CPU 1 read timed out`. No machine check observed. Causation unknown. The unusually slow paired baseline means the 19.1% reduction should not be extrapolated.

## Incremental follow-up

| CO | Batches | Seconds | Time Δ | Package J | Energy Δ | Avg W | Peak °C | Kernel check |
|---:|---:|---|---:|---|---:|---|---|---|
| -10 | 150 | 14.169 → 14.060 | -0.8% | 490.48 → 462.85 | -5.6% | 34.62 → 32.92 | 68.5 → 68.6 | Clean |
| -10 | 150 | 14.101 → 15.707 | +11.4% | 487.20 → 469.78 | -3.6% | 34.55 → 29.91 | 71.6 → 68.6 | Clean |
| -15 | 150 | 15.778 → 23.495 | +48.9% | 501.11 → 502.86 | +0.3% | 31.76 → 21.40 | 70.2 → 62.6 | Clean |
| -20 | 150 | 14.835 → 15.827 | +6.7% | 500.85 → 453.93 | -9.4% | 33.76 → 28.68 | 72.1 → 68.1 | Clean |
| -15 | 150 | 15.731 → 15.788 | +0.4% | 501.85 → 464.76 | -7.4% | 31.90 → 29.44 | 70.8 → 69.0 | Clean |
| -25 | 150 | 15.757 → 23.113 | +46.7% | 502.31 → 490.62 | -2.3% | 31.88 → 21.23 | 70.6 → 61.9 | Clean |
| -30 | 150 | 14.049 → 14.091 | +0.3% | 492.88 → 424.11 | -14.0% | 35.08 → 30.10 | 72.8 → 68.4 | Clean |
| -25 | 150 | 15.720 → 15.700 | -0.1% | 499.83 → 440.29 | -11.9% | 31.80 → 28.04 | 71.1 → 67.8 | Clean |
| -30 | 150 | 15.803 → 14.312 | -9.4% | 506.35 → 427.74 | -15.5% | 32.04 → 29.89 | 72.0 → 69.0 | Clean |

## Findings through CO -30

- **CO -30 was the most promising repeatable energy result.** Across two equal-work pairs, package energy totaled 999.23 J at CO 0 versus 851.85 J at -30 (14.75% less). Peak temperatures were 4.4°C and 3.0°C lower. Time changed by +0.3% and -9.4%; don't assume a speedup.
- **CO -25 (the Windows Turbo_Rust offset)** saved 2.3% and 11.9% energy. The first run took 46.7% longer; the repeat was within 0.1% of stock. A similar slowdown at -15 also failed to repeat. Both slow runs averaged about 21 W. Cause unknown. Other G-Helper settings were not replicated.
- Every follow-up computation matched the reference, every SMU request including the final **CO 0 reset** was acknowledged, and the kernel checks found no further watchdog or machine-check messages. No persistent offset was configured. The earlier timeout remains unexplained.
- These are short, stock-first comparisons on a live desktop. Background activity, governor behavior, and test order can affect results. The tests do not quantify battery runtime. Before using -30 for important work, validate with repeated clean builds and renders, per-core and idle/load transitions, and check for hardware errors. Retest separately if enabling CPU boost.

## Extension: CO -35 through -50

Same 16-thread test with 150 batches per worker. Values are CO 0 → test. A clean kernel check means no matching errors during the test window, not a guarantee of stability. Offsets are requested values; firmware may clamp them.

| CO | Batches | Seconds | Time Δ | Package J | Energy Δ | Avg W | Peak °C | Kernel check |
|---:|---:|---|---:|---|---:|---|---|---|
| -35 | 150 | 15.721 → 14.226 | -9.5% | 497.82 → 415.48 | -16.5% | 31.67 → 29.20 | 66.5 → 64.4 | Clean |
| -40 | 150 | 15.756 → 15.785 | +0.2% | 502.13 → 415.24 | -17.3% | 31.87 → 26.31 | 69.2 → 64.1 | Clean |
| -45 | 150 | 14.312 → 15.719 | +9.8% | 492.05 → 402.60 | -18.2% | 34.38 → 25.61 | 72.1 → 64.4 | Clean |
| -50 | 150 | 15.877 → 23.792 | +49.8% | 499.66 → 426.97 | -14.5% | 31.47 → 17.95 | 70.4 → 58.6 | Clean |
| -50 | 150 | 14.157 → 15.897 | +12.3% | 489.82 → 395.58 | -19.2% | 34.60 → 24.88 | 71.8 → 63.2 | Clean |

### Interpretation and final state

- **CO -40 is worth validating for compiling/rendering:** 17.3% less package energy and 5.1°C lower peak with 0.2% longer runtime in one pair. CO -35 also used less energy without a slowdown. Neither is proven stable.
- CO -45 took 9.8% longer. Both CO -50 runs were slower than their own baselines (+49.8%, +12.3%). The large slowdown did not repeat at the same magnitude. Together the -50 runs used 822.55 J instead of 989.48 J (16.9% less), but took 39.689 s instead of 30.034 s (32.1% longer). These short tests cannot identify the cause; do not infer throttling or long-term stability.
- All five pairs produced correct results with no kernel warnings observed during the extension. The SMU acknowledged all resets, including **CO 0 after the last -50 test**. No persistent undervolt. Test real builds/renders and low-load transitions before selecting a daily profile.

## CPU boost enabled — 2026-12-15

Two 16-thread attempts aborted at CO 0: asusd recorded external power false then true at 17:22:46 and 17:23:05. The platform briefly switched to Quiet. The cause is unknown. Reduced to four workers, checking for any further supply changes. Do not compare absolute results to the 16-thread boost-off tables.

Each row compares a new **boosted CO 0 → boosted test offset**. AC power, Balanced, **4 threads**, same known-answer routine, 92°C stop threshold. Boost switched on only for each comparison, with a CO 0 reset and boost off afterward. Energy and time deltas are relative to the boosted baseline, not the earlier boost-off results.

| CO | Batches | Seconds | Time Δ | Package J | Energy Δ | Avg W | Peak °C | Kernel check |
|---:|---:|---|---:|---|---:|---|---|---|
| -5 | 150 | 7.831 → 7.897 | +0.8% | 335.18 → 328.32 | -2.0% | 42.80 → 41.57 | 85.5 → 85.2 | Clean |
| -10 | 150 | 7.795 → 7.753 | -0.5% | 328.07 → 314.36 | -4.2% | 42.09 → 40.55 | 86.2 → 85.2 | Clean |
| -15 | 150 | 7.878 → 7.717 | -2.0% | 318.64 → 300.53 | -5.7% | 40.45 → 38.94 | 86.8 → 85.1 | Clean |
| -20 | 150 | 7.812 → 7.651 | -2.1% | 318.76 → 296.12 | -7.1% | 40.80 → 38.70 | 87.0 → 84.8 | Clean |
| -25 | 150 | 7.861 → 7.659 | -2.6% | 318.25 → 286.15 | -10.1% | 40.49 → 37.36 | 87.6 → 84.5 | Clean |
| -30 | 150 | 8.044 → 7.739 | -3.8% | 319.75 → 293.91 | -8.1% | 39.75 → 37.98 | 87.5 → 85.6 | Clean |
| -35 | 150 | 8.014 → 7.698 | -3.9% | 317.88 → 290.59 | -8.6% | 39.66 → 37.75 | 87.9 → 85.2 | Clean |
| -40 | 150 | 8.083 → 7.862 | -2.7% | 318.47 → 288.88 | -9.3% | 39.40 → 36.74 | 87.9 → 84.8 | Clean |

The reported boost frequency ceiling rose from 4.001 to 5.263 GHz (not an effective clock measurement). All eight four-thread pairs completed with correct answers, no further AC events and no kernel warnings observed. CO -25 recorded the largest paired package energy reduction (10.1%); -35 had the largest paired time reduction (3.9%). One pair per step is insufficient to rank close results. No full-load boosted result was obtained. Check the AC adapter and connection before retrying a boosted all-core workload. CO 0 reset acknowledged and boost verified off at the end.

## CO -50 anomaly retest — boost disabled

Rechecked the earlier 23.792 s anomaly using paired CO 0 → -50 runs, AC, Balanced, balance_power, 16 threads, 150 batches. GHz is the median of samples taken every 250 ms, averaging `cpuinfo_avg_freq` across 16 logical CPUs, excluding the first and last samples. This is a frequency indicator, not a direct measurement of work per cycle.

| CO | Batches | Seconds | Time Δ | Package J | Energy Δ | Avg W | Peak °C | Median GHz | Kernel check |
|---:|---:|---|---:|---|---:|---|---|---|---|
| -50 | 150 | 14.122 → 15.869 | +12.4% | 484.57 → 392.82 | -18.9% | 34.31 → 24.75 | 61.8 → 54.6 | 3.967 → 3.967 | Clean |
| -50 | 150 | 14.286 → 23.220 | +62.5% | 485.63 → 437.44 | -9.9% | 33.99 → 18.84 | 65.1 → 54.0 | 3.967 → 3.967 | Clean |

The ~23 s anomaly recurred (23.220 s versus 14.286 s, +62.5%). The other pair took 12.4% longer at -50. Both saved package energy but all four -50 pairs to date took longer than their own CO 0 controls. The same median reported frequency does not exclude short drops, scheduling or per-core effects. No external power events or kernel warnings observed; all known answers matched. Both resets to CO 0 were acknowledged, boost stayed off. Avoid -50 for latency-sensitive builds pending further diagnosis.

## Real Rust compilation: koma-server — 2026-12-15

`~/Documents/Github/koma-server` at `04cc97c`, rustc 1.99.1, Cargo 1.99.0. AC, Balanced, `balance_power`, boost disabled. Order shown below. Warmed the dependency cache once, then removed only the six local workspace packages from an isolated target before each `CARGO_INCREMENTAL=0 CARGO_PROFILE_DEV_DEBUG=0 cargo build --frozen -j16 --bin koma-server`. Each log confirmed all six packages rebuilt; no third-party recompilation. This is a dev rebuild plus link, not a cold build, release, or incremental edit. Package energy includes other CPU activity. Deltas use the mean of both stock controls.

| CO | Seconds | Time Δ | Package J | Energy saved | Avg W | Start → peak °C |
|---:|---:|---:|---:|---:|---:|---|
| 0 | 86.253 | -0.29% | 787.61 | 0.16% | 9.13 | 44.1 → 52.0 |
| -30 | 87.015 | +0.59% | 732.02 | 7.21% | 8.41 | 42.8 → 48.8 |
| -35 | 86.870 | +0.42% | 723.42 | 8.30% | 8.33 | 42.1 → 48.6 |
| -40 | 87.006 | +0.58% | 717.12 | 9.10% | 8.24 | 41.6 → 47.6 |
| 0 | 86.752 | +0.29% | 790.14 | -0.16% | 9.11 | 41.6 → 51.5 |

Stock mean: 86.5025 s, 788.875 J. All binaries matched the warm build SHA-256 `efff99bd252e76b68dce7aa89a4018745dcaa183bdcafd7a79633d3d90ddbfbe`. No AC transitions or matching kernel warnings detected. The SMU acknowledged CO 0 after every offset, and boost remained off. No project files changed. No server execution, tests or clippy; hashes verify reproducibility only.

No large slowdown reproduced. CO -40 used the least package energy in this sweep, only 6.30 J less than -35. One run per offset is insufficient to distinguish close settings or establish stability. The savings are not whole-system battery percentages.

## 240 W charger: Koma rebuilds and interrupted sweep (2026-12-15)

Hybrid graphics, NVIDIA 615.78.08, Balanced, AC, same six local packages and Cargo settings as above. The newly warmed build differed from the older cache's binary for an undetermined reason. All three persisted builds below matched the new warm reference (`bfbfe0e8e01c1f7a9dfa416dc8f64e2994b68aed9c28bddd13f30fe709ca3590`). One run each, not stability tests.

| Boost | CO | Seconds | Package J | Average W | Sampled peak °C |
|---|---:|---:|---:|---:|---:|
| Off | 0 | 88.901 | 806.43 | 9.07 | 52.5 |
| On | 0 | 70.613 | 1504.20 | 21.30 | 86.0 |
| On | -30 | 69.909 | 1409.35 | 20.16 | 83.8 |

At CO 0, boost cut 18.288 s (20.6%) at 86.5% higher package energy. At boost on, -30 saved only 0.704 s vs stock; this difference is too small to claim a speedup from one run.

**Stopped after a hard freeze.** The live runner reported completion and reset for boosted -35, but its final result and reset were not in the surviving files after the unclean restart. Exclude this run. The freeze's timing relative to reset and its cause are unknown. Boosted -40 was not attempted for Koma. Do not treat any negative offset as validated. Next: verify normal stock operation, then compare repeated CO 0 builds with boost off/on, alternating order with matched starting temperatures. Stop on errors, power transitions or freezes; keep the undervolt sweep paused.

## Post-restart stock-voltage Koma comparison (2026-12-15)

Six rebuilds in alternating order, CO 0 requested for every run, Balanced, balance_power, AC, Hybrid. Same Koma commit, frozen dependencies, six local crates, non-incremental dev builds and 16-job cap as above. Start thresholds: 52°C for runs 1–3, 54°C for runs 4–6 after a cooldown timeout before build 4. Both pre-build cooldown timeouts excluded. The 92°C cutoff stayed unchanged. The desktop was in use, so compare within this series; RAPL includes non-build CPU activity. [CSV](tuf-rust-stock.csv)

| Run | Boost | Seconds | Package J | Mean W | Start → peak °C |
|---:|---|---:|---:|---:|---|
| 1 | Off | 108.025 | 1435.43 | 13.29 | 49.5 → 59.2 |
| 2 | On | 89.774 | 2290.90 | 25.52 | 52.0 → 87.1 |
| 3 | Off | 109.258 | 1612.81 | 14.76 | 52.0 → 63.1 |
| 4 | On | 88.629 | 2212.21 | 24.96 | 53.8 → 87.4 |
| 5 | Off | 107.631 | 1377.55 | 12.80 | 53.9 → 61.2 |
| 6 | On | 91.718 | 2370.41 | 25.84 | 53.6 → 89.0 |

Medians (off → on): 108.025 → 89.774 s, 1435.43 → 2290.90 J, 13.29 → 25.52 W, peak 61.2 → 87.4°C. Boost saved 18.25 s (16.9% less time) for 59.6% more package energy. All six hashes matched the 240 W reference. No per-run AC or kernel error check failed. Boost restored off. No negative offsets were tested. This does not establish why the earlier freeze occurred.

## Power-limited boost on the 240 W charger — 2026-12-15

Same Koma dev rebuild, stock CO 0, boost on, Hybrid, Balanced, `balance_power`. No fan or temperature settings changed. Stock STAPM / slow PPT / fast PPT read back at 65/70/80 W. Each temporary cap set all three to the same wattage. APU slow limit left at 54 W. Readbacks checked before, during and after compilation; these are firmware limits, not instantaneous package readings. Started at ≤55°C, cutoff 92°C. [Raw CSV](tuf-rust-power-limits.csv).

| Order | Limit | Seconds | Package J | Mean W | Start → peak °C | Time vs control | Energy vs control |
|---:|---|---:|---:|---:|---|---:|---:|
| 1 | Stock | 91.004 | 2345.71 | 25.78 | 51.1 → 86.8 | +0.0% | +0.0% |
| 2 | 35 W | 91.409 | 2294.32 | 25.10 | 55.0 → 82.6 | +0.4% | -2.2% |
| 3 | 30 W | 92.338 | 2271.70 | 24.60 | 55.0 → 78.4 | +1.5% | -3.2% |
| 4 | 25 W | 85.719 | 1888.21 | 22.03 | 55.0 → 84.8 | -5.8% | -19.5% |
| 5 | Stock | 71.533 | 1481.79 | 20.71 | 54.6 → 91.6 | +0.0% | +0.0% |
| 6 | 25 W | 72.162 | 1346.09 | 18.65 | 52.0 → 82.6 | +0.9% | -9.2% |
| 7 | 30 W | 72.093 | 1386.29 | 19.23 | 52.9 → 82.6 | +0.8% | -6.4% |
| 8 | 35 W | 72.327 | 1427.20 | 19.73 | 52.9 → 82.4 | +1.1% | -3.7% |

The two uncapped control times differed by 19.47 s and background activity varied. Compare only within each four-run block. Run 4 appears transitional (median all-CPU frequency 2.46 GHz vs ~2.66 in runs 1–3 and ~1.48 in runs 5–8). Do not attribute its speedup to the cap. In the second block all caps finished within 0.8 s of stock, with 25 W saving the most package energy (9.2%) and reducing the sampled peak by 9°C. One measurement per cap per block; neither peak nor savings are guarantees. This measures package energy, not total laptop consumption or sustained rendering. All eight binary hashes matched the 240 W reference. No kernel warnings or AC changes observed. Stock limits restored, boost verified off; no persistent changes.

## 15–25 W boost sweep vs boost disabled — 2026-12-15

Koma rebuilds as above, same stock CO 0, AC, Balanced, balance_power. Disabled controls used 65/70/80 W firmware defaults. Enabled caps set STAPM and both PPT limits equally, with readback during compilation. [Raw CSV](tuf-rust-low-power.csv). Times and energy compared with mean of first and last control; ambient desktop activity is included in CPU package measurements.

| Order | Boost | Seconds | Package J | Mean W | Start → peak °C | Time vs off | Energy vs off |
|---:|---|---:|---:|---:|---|---:|---:|
| 1 | Off | 107.825 | 1248.61 | 11.58 | 47.8 → 58.5 | +0.2% | -7.9% |
| 2 | 25 W | 93.184 | 1960.51 | 21.04 | 51.6 → 74.4 | -13.4% | +44.6% |
| 3 | 15 W | 103.272 | 1539.65 | 14.91 | 55.0 → 67.9 | -4.1% | +13.6% |
| 4 | 20 W | 95.616 | 1764.03 | 18.45 | 54.6 → 74.6 | -11.2% | +30.1% |
| 5 | 18 W | 96.872 | 1726.52 | 17.82 | 54.9 → 77.4 | -10.0% | +27.4% |
| 6 | 22 W | 94.273 | 1924.26 | 20.41 | 55.0 → 79.5 | -12.4% | +42.0% |
| 7 | Off | 107.474 | 1462.34 | 13.61 | 55.0 → 62.6 | -0.2% | +7.9% |

The controls averaged 107.650 s and 1355.47 J. Control times were within 0.4 s but energy varied by 17.1%. At 20 W, rebuilds took 2.43 s longer than 25 W and used 10.0% less package energy. 18 W was only 1.26 s slower than 20 W. One sample per cap: small differences are not conclusive. Boost disabled used the least package energy. All seven builds matched the 240 W reference; no persistent tuning. Stock limits and boost off verified afterward.

## 20 W boost with Curve Optimizer — 2026-12-15

Koma rebuilds as above, 20 W STAPM / slow / fast PPT verified, boost on, AC, Balanced and balance_power. One build per requested all-core CO offset. [CSV](tuf-rust-20w-co.csv).

| CO | Seconds | Package J | Avg W | Start → peak °C | Median GHz* | Time vs CO 0 | Energy vs CO 0 |
|---:|---:|---:|---:|---|---:|---:|---:|
| 0 | 96.824 | 1907.18 | 19.70 | 48.25 → 71.0 | 2.746 | +0.0% | +0.0% |
| -15 | 82.776 | 1496.12 | 18.07 | 51.00 → 81.5 | 2.058 | -14.5% | -21.6% |
| -30 | 94.080 | 1855.47 | 19.72 | 50.75 → 69.6 | 2.845 | -2.8% | -2.7% |

*Median of sampled averages across all 16 logical CPUs, including idle ones, not active compiler-thread clocks. The -15 run finished fastest and used least energy but had a substantially different frequency sample and higher peak. Single samples on a live desktop do not isolate the cause or prove stability. All three binaries matched the 240 W reference. No kernel warnings or AC transitions were logged. SMU acknowledged reset to CO 0, boost verified off and 65/70/80 W limits restored.
