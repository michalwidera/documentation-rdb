# Signal Filter Implementation

One of the most common tasks in digital signal processing is to separate a signal from noise. In this example we will build a finite impulse response (FIR) filter and watch it work on a live stream.

Filters can be analog or digital. A digital filter combines successive samples within a time window. Choosing a filter involves trade-offs. Some algorithms and methods may also be subject to legal restrictions \[[9](../references.md#9)].

### Designing the filter in Octave

First decide which frequencies to keep and which to attenuate. These ranges define the passband and stopband. I use [GNU Octave](https://octave.org) with the `signal` package to generate the coefficients. To run the example and plot the results, you will also need `xretractor`, `xqry`, and `gnuplot`. To draw the plan, install `dot` from Graphviz.

We will use the following specifications.

* Sample the input at 50 Hz.
* Pass frequencies from 0 to 2 Hz.
* Attenuate frequencies from 5 to 25 Hz.

At 50 samples per second, the source in RetractorDB must deliver a sample every 0.02 s (1/50 s).

The first argument of `remez(n, f, m)` is the **filter order**. The function returns `n + 1` coefficients. We need exactly 25 to match the `INTEGER[25]` field and the `source@(1,25)` window, so we choose `filtord = 24`.

```octave
pkg load signal
filtord = 24; % Filter order (24 gives 25 coefficients)
Fs = 50;      % Sampling rate 50 Hz
FNq = Fs/2;   % Nyquist frequency (25 Hz)
F1c = 2;      % Passband 0–2 Hz
F2c = 5;      % Stopband starts at 5 Hz
F3c = 25;     % Stopband ends at 25 Hz
f = [0, F1c/FNq, F2c/FNq, F3c/FNq];
m = [1, 1, 0, 0];
freqz(remez(filtord, f, m));
```

Save this code in a script or enter it directly in Octave. To plot the frequency response alongside the ideal response, run the following commands.

```octave
[h, w] = freqz(remez(filtord, f, m));
subplot(2,1,1);
plot(f, m, '', w/pi, abs(h), '');
xlabel('Normalized frequency')
ylabel('Gain')
grid on
subplot(2,1,2);
plot(f, 20*log10(m+1e-5), '', w/pi, 20*log10(abs(h)), '');
xlabel('Normalized frequency')
ylabel('Gain (dB)')
grid on
```

<figure><img src="../assets/czestotliwosci.svg" alt="Magnitude response of the order-24 FIR filter on linear and decibel scales against normalized frequency from 0 to 1"><figcaption><p>Fig. 56. Frequency response of the digital filter (order 24, 25 coefficients)</p></figcaption></figure>

On the horizontal axis, normalized frequency runs from 0 to 1, corresponding to 0 Hz through the Nyquist frequency of 25 Hz. The passband ends at 0.08 (2 Hz) and the stopband starts at 0.20 (5 Hz). The vertical axis shows linear gain above and gain in decibels below. The passband gain ranges from 0.979 to 1.021 (±0.19 dB). In the stopband it stays below 0.0214 (−33.4 dB).

The 25 floating-point coefficients are symmetric and sum to 0.9787. Here are the first few values.

```
octave:11> remez(filtord, f, m)
ans =
  -1.3915e-02
  -1.8598e-02
  -1.4766e-02
  -1.8988e-02
  -8.2637e-03
   1.0813e-03
…
```

Scale the coefficients by `32767 = 2^15 − 1` for a 16-bit fixed-point representation. Write one complete record to `filterremez.txt`.

```octave
c = floor(remez(filtord, f, m) * 32767);
fid = fopen('filterremez.txt', 'w');
fprintf(fid, '%d\n', c);
fclose(fid);
```

The `%d\n` format writes one integer per line. Octave's default `save` output includes headers and scientific notation that the `INTEGER` fields of a `TEXTFILE` source cannot read. The file should contain the following 25 symmetric coefficients, which sum to 32059.

```text
-456
-610
-484
-623
-271
35
753
1463
2398
3192
3953
4383
4593
4383
3953
3192
2398
1463
753
35
-271
-623
-484
-610
-456
```

### Implementation in RetractorDB

For the test signal we will read pseudorandom bytes from `/dev/urandom` at 50 Hz. Save both declarations and all three processing stages in `query.rql`.

```rql
DECLARE coef INTEGER[25] STREAM filter, 1 TEXTFILE 'filterremez.txt'
DECLARE data BYTE STREAM source, 0.02 DEVICE '/dev/urandom'

SELECT source[_] * filter[_] STREAM accRow FROM source@(1,25)+filter
SELECT accRow[0] STREAM output FROM SUMC(accRow)
SELECT int(output[0]/32767),source[0] STREAM outputAll FROM output+source
```

Three counts must agree. The file contains 25 coefficients, the `filter` field has type `INTEGER[25]`, and `source@(1,25)` spans 25 samples. By default, `TEXTFILE` reads consecutive whitespace-separated tokens and wraps at EOF (`src/rdb/lib/facctxtsrc.cc`). Each one-second read therefore loads the same vector `(-456, -610, …, -610, -456)`. With 26 numbers from an order-25 filter, the first read would take entries 0–24. The next would start at entry 25 and wrap. The vector would shift by one position on every read, changing the filter response after just one second.

If you replace the device with a finite `BINFILE` for an offline run with `xretractor -u` (`--until-eof`), add [`LOOP`](../query-language-construction/declare-command-read-options.md#loop) to the `filter` declaration. Otherwise the single coefficient record will end the run after one second.

The first query places the window directly in `FROM`. The compiler expands `source[_]` across the 25 slots, from the newest sample at `source[0]` to the oldest at `source[24]`, and generates 25 products with `filter[_]`. Symmetry (`c[k] = c[24 − k]`) gives linear phase and a constant group delay of 12 samples (0.24 s at 50 Hz). Reversing the window order leaves the convolution unchanged. The compiler extracts the window as substrate `STREAM_AGSE_1_25_source` (`origin=24`). Next, `SUMC(accRow)` sums the products. The final query joins the filtered value to the corresponding source sample (`origin=24`, `tail=49`).

The sum of absolute coefficients is 41835. For `BYTE` samples (0–255), the magnitude of `output[0]` is bounded by 10,667,925, well within the signed 32-bit range. Dividing by 32767 restores the intended gain. The DC gain is `32059/32767 ≈ 0.9784` (−0.19 dB), close to the floating-point sum of 0.9787. The passband gain is 0.978–1.021 and the stopband gain is at most 0.0215 (−33.4 dB).

For constant inputs of `100` and `200`, `int(output[0]/32767)` gives `97` and `195` respectively (before truncation, `3205900/32767 ≈ 97.84` and `6411800/32767 ≈ 195.68`). With varying input, the negative coefficients allow the result to range from −38 to 287. To reproduce the upper bound, feed 255 at each positive coefficient and 0 elsewhere. Reverse those values for the lower bound. Use `-p 50,-40,290` to show the full range.

The older `test/IntegrationTest/dsp/query.rql` divides by `/25/1000`, equivalent to dividing by 25000. This adds a gain of `32767/25000 ≈ 1.311` (+2.35 dB). The DC gain rises to `32059/25000 ≈ 1.282` (+2.16 dB) and the passband gain reaches 1.339. Constant inputs of `100` and `200` then give `128` and `256` respectively, the latter above the byte range.

`SUMC` returns a `RATIONAL`. The last query uses `int(...)` to truncate toward zero and return an `INTEGER`. Without that conversion, `xqry` prints exact fractions such as `3205900/32767`. Reading just the numerator would put the filtered trace far outside the plot.

Expanding `[_]` produces several screens of fields. To inspect the dependencies without the individual field programs, generate the graph in Fig. 57.

```bash
$ xretractor -c query.rql -p -d > out.dot && dot -Tsvg out.dot -o out.svg
```

<figure><img src="../assets/zaleznosc_strumieni_filtr_sygnalowy.svg" width="50%" alt="The window STREAM_AGSE_1_25_source and filter feed accRow. Its sum feeds output, which joins source in outputAll."><figcaption><p>Fig. 57. Stream dependencies in the FIR plan</p></figcaption></figure>

### Running the filter

Open two terminals in the directory containing `query.rql` and `filterremez.txt`. Start the server in the first.

```bash
$ xretractor query.rql
```

Plot the live output in the second. The example uses a 50-sample window and a vertical range of 0–256.

```bash
$ xqry -s outputAll -p 50:256 | gnuplot
```

<figure><img src="../assets/gnuplot_filtracja_sygnalu.png" alt="The blue input changes rapidly. The filtered red trace is smoother."><figcaption><p>Fig. 58. Signal filtering in RetractorDB</p></figcaption></figure>

The blue trace shows the pseudorandom input at 50 samples per second. The smoother red trace retains the low frequencies from 0 to 2 Hz and attenuates the 5–25 Hz band. You could say we have picked out the bass line. Figures 58 and 59 show an earlier run using `/25/1000`, so the red trace sits somewhat higher than the mean of about 125 we expect with `/32767` for uniformly distributed bytes.

The plot advances rapidly to the right as samples arrive. Figure 59 shows the filter in action.

<figure><img src="../assets/dsp-record (1).gif" width="75%" data-pdf-link="https://documentation.retractordb.com/usage-examples/signal-filter-implementation.html" alt="Animation of the live FIR input and output traces in gnuplot"><figcaption><p>Fig. 59. Real-time signal filtering</p></figcaption></figure>

> **_NOTE:_** The [test supplement](https://documentation.retractordb.com/tests/compilation-scenarios.html) describes `dsp` (`it_dsp`). It checks the compiled plan (`xretractor -c`) only. It never runs the pipeline or checks that the coefficients stay constant. At engine revision `3802afbb` the test and `examples/dsp/remex.m` still refer to the older order-25 design (26 coefficients), with `/25/1000` in the test query.
