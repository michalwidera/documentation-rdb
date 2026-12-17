# Usage Examples

This chapter presents short examples of using RetractorDB to solve concrete problems encountered when building monitoring systems.

Every example is complete - it includes a problem description, the RQL query design, how to run it, and how to interpret the results. The examples can be run on their own: the required data files and scripts are described step by step.

<div class="timeline">

- **[Signal filtering (FIR)](signal-filter-implementation.md)**

  This example demonstrates how to implement a **digital FIR filter** directly within an RQL query stream, without external DSP libraries. The topic is representative of a broad class of signal-processing problems: noise filtering, frequency-band separation, time-series smoothing.

  The example covers:

  - designing an order-24 filter with `remez` in GNU Octave's `signal` package for a sampling rate of 50 Hz, a 0–2 Hz passband, and a 5–25 Hz stopband,
  - scaling the 25 coefficients by 32767, rounding down, and writing one `INTEGER[25]` record to `filterremez.txt` for a looping `TEXTFILE` source,
  - convolving samples from `DEVICE '/dev/urandom'` with the filter using `source@(1,25)`, `[_]`, and `SUMC`, then restoring the gain with `int(output[0]/32767)`,
  - plotting the input and output in real time with `xretractor`, `xqry`, and `gnuplot` and inspecting the plan with Graphviz.

  The live plot shows how the filter smooths a pseudorandom input sampled at 50 Hz. The example explains how to keep coefficients constant across file boundaries and compares the gain with that in the older screenshots.

- **[ECG Signal Analysis (MIT-BIH)](ecg-visualization-mit-bih.md)**

  This example demonstrates using RetractorDB to **process clinical ECG signals** from the public MIT-BIH Arrhythmia Database (PhysioNet). It's a complex use case combining several of the system's mechanisms: multi-channel input streams, a multi-stage FIR filtering pipeline, an adaptive detection threshold, and real-time visualization.

  The example covers:

  - using Python 3 and `examples/ecg/build.sh` (`mitbih2rdb.py`) to convert MIT-BIH record 205 (format 212, `205.hea` and `205.dat`) into `rec205` (little-endian `int32`, `BINFILE`), `rec205.desc`, and `rec205-replay.rql`, then generating the `TEXTFILE` inputs `bp_coef.txt` and `d_coef.txt` with `gen_bp_coef.py` and `gen_d_coef.py`,
  - implementing a five-stage pipeline based on Pan–Tompkins for the `MLII` channel in `rec205-detect.rql`. A 25-tap FIR filter feeds a differentiating FIR filter, followed by squaring and scaling by `/1000`, integration over 30 samples, and adaptive thresholding based on a 180-sample average. The queries convert reducer results with `int(...)`,
  - plotting both ECG channels (`MLII` and `V1`) and the detection signal in `detect_out` with the newest samples on the right. The `ninja ecg` and `ninja ecg-detect-qrs` targets use `xretractor`, `xqry`, `scripts/xplot.sh`, and `gnuplot`,
  - estimating RR intervals from `detect_out`. Classifying PVC, VT, or APC requires comparison with the `205.atr` annotations or additional processing stages.

  The RQL detector processes `MLII` from a two-channel recording sampled at 360 Hz and displays its output alongside both raw channels without specialized DSP libraries.

- **[Candlestick Chart (OHLC)](candlestick-chart-ohlc.md)**

  This example demonstrates how to build **OHLC candles** (open, high, low, close) from a regular stream of samples and draw them live together with the samples they were built from. The same construction fits any signal viewed in intervals: quotes, sensor readings, load.

  The example covers:

  - smoothing noise with the record-window aggregate `AVG(... : 25)`,
  - a tumbling window with mirrored aggregation, `@(10,-10)`, which sets the candle boundaries and the order of its samples,
  - the `MAX` and `MIN` reducers in the `FROM` clause, and joining a candle with its samples into one record with the `+` operator,
  - visualization in the `xqry --gnuplot-ohlc` mode, started with the `ninja candlestick` target.

  The result is a chart of 25 candles of 10 samples, refreshed every 0.2 s, in which every candle stands exactly over the samples it was built from.

</div>
