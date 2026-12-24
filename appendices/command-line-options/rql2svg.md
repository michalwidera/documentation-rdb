# rql2svg

`rql2svg` draws the execution plan of an RQL query as an SVG file. It runs [`xretractor` with `-c`](../../query-compilation/compilation-debugging.md) and reads the compiled plan, including intermediate streams created by the compiler. It does not process any samples.

## Draw your first plan

After [installing release 0.1.17](../../system-installation/linux-releases.md), run these commands in an empty directory. The query file is enough to draw this plan. You can leave out the sample data file `input.txt`.

```bash
mkdir -p demo
cat > demo/plan.rql <<'RQL'
DECLARE a INTEGER STREAM src, 1/2 TEXTFILE 'input.txt'
SELECT a*2 STREAM dst FROM src
RQL
rql2svg demo/plan.rql --cards --outfile plan.svg
```

Open `plan.svg` in a browser. The green circle marks the source `src`. The interval `Δ = 1/2` means one sample every half second. The card below `dst` shows the expression `a*2`, which doubles the input value. The output keeps the same interval.

<figure><img src="../../assets/rql2svg-plan.svg" alt="The green source src feeds dst at an interval of 1/2. The field card shows a*2."><figcaption><p>Query plan for <code>demo/plan.rql</code> generated with <code>rql2svg --cards</code></p></figcaption></figure>

The chapter [Graphical Notation for Query Plans](../../graphical-notation/README.md) explains every sign in the drawing.

In the [example with three sources](../../query-compilation/compilation-debugging.md#query-plan-as-svg), compare the drawing with the text plan to see which streams feed the result.

## Files and options

You can pass several files or directories. The command searches each directory and its subdirectories for `*.rql` files. To compare the drawing with the query source, generate a gallery and open `index.html` in a browser.

```bash
rql2svg demo/ --index
```

This example writes `demo_plan.svg` and `index.html` in the current directory. The command replaces existing output files. If two different queries would produce the same filename, run the command separately for each query with different `--outfile` values.

| Option | Effect |
| --- | --- |
| `--outfile FILE` | Sets the output path for a single query. `--outfile -` sends only the SVG to standard output. |
| `--index` | Also creates an `index.html` gallery with the query sources. Incompatible with `--outfile`. |
| `--cards` | Adds field and rule cards. |
| `--alphabet` | Shows the [simplified view](../../graphical-notation/drawing-rules.md#simplified-view): no state layer, no logical origin and tail annotations, no port letters and no repeated stamps. Incompatible with `--cards`. |
| `--invert` | Draws light elements on a black background. |
| `--mono` | Removes accent colors. |
| `--font "IBM Plex Mono"` | Sets the font family in the SVG. |
| `--version` | Prints the tool version. |
| `-h`, `--help` | Displays help. |

## Diagnostics

Exit code `0` means success. With exit code `1`, the command produced output but found issues in the drawing. Warnings and font information go to standard error. Exit code `2` indicates an error. If any query fails to compile, the command writes no drawings for that invocation.

If you see `-c does not report field dimensions`, check the compiler version. `rql2svg` first checks `RQL2SVG_XRETRACTOR`, then looks for `xretractor` next to the `rql2svg` executable after resolving symbolic links, and finally searches `PATH`. Unset an incorrect override or point it to `xretractor` from the same release.
