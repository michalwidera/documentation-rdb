# Regenerating xretractor plans

Run `./regen/pic_and_qry.sh` from the documentation repository root. The script uses `../retractordb/build/Debug/src/retractor/xretractor`; to select another current executable, set `XRETRACTOR=/path/to/xretractor`. Before use the script runs `ninja xretractor` in the build directory, so figures always come from the current `src/`; an executable given through `XRETRACTOR` is not rebuilt.

Each `.rql` file is the source for at least one figure or code listing in the book.
The script writes listings to `regen/out/`, which mdBook inserts into the marked code
blocks using `{{#include ...}}`. DOT figures are written directly to `assets/`.
Every SVG drawn by Graphviz has a transparent background (`xretractor -p`). The graphical notation figures are drawn by `rql2svg` from the `retractordb` source tree (`tools/rql2svg/bin/rql2svg`) with the same `xretractor`; they have a white background, because a ring masks the track, and the explicit font `DejaVu Sans Mono`, so their bytes do not depend on the host fonts.

| Sources | Output in the documentation |
| --- | --- |
| `plan-basic.rql`, `runtime-plan.rql` | Figs. 27 and 29, plus the Fig. 27 listing |
| `dag-1.rql` - `dag-4.rql` | Figs. 33-36 |
| `alias.rql`, `compile-flow.rql`, `debug.rql` | Listings in the aliasing and compilation chapters |
| `wildcard.rql`, `underscore.rql` | Listings for expansion of `*` and `[_]` |
| `substrate-hash*.rql`, `substrate-shift.rql` | Listings in the substrates chapter |
| `dedup.rql`, `dedup_przed.dot`, `absorb-auto.rql`, `absorb-named.rql` | Figs. 37-40 |
| `filter.rql` | Fig. 57 |
| `sum-sequence.rql` | Listing for the summation sequence diagram |
| `notacja-plan.rql`, `notacja-operatory.rql`, `notacja-stan.rql` | `rql2svg` figures and the listing of the graphical notation chapter |

`dedup.rql` feeds `dedup_po.svg` (Fig. 38). The script draws Fig. 37 (`dedup_przed.svg`) from the hand-written `dedup_przed.dot`, because the compiler cannot show the plan before deduplication, not even with `RDB_OPT_DEDUP_SUBSTRATES=OFF`: the final topological sort indexes queries by name and merges both `STREAM_ADD_core0_core1` substrates into one node. After a change to `dedup.rql` or to the node style in `presenter::graphiz()`, the `.dot` file has to be updated by hand.
