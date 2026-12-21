# Node Signs

Every operator of the `FROM` clause is a blue ring with a symbol inside. Operators differ in the symbol, the number of inputs and what hangs below the ring. The drawing below contains every operator except the shift `>`, which appears in the [first example](README.md#first-example).

```rql
{{#include ../regen/notacja-operatory.rql}}
```

<figure><a href="../assets/notacja-operatory.svg"><img src="../assets/notacja-operatory.svg" alt="Plan with the operators +, -, @, min, Σ, # and the de-interleaves & and %: parameter badges below the rings, interval stamps and slashes with field counts on the tracks"></a><figcaption><p>Algebra operators in a plan drawn by <code>rql2svg</code></p></figcaption></figure>

## Operators

| Sign | Operator | Inputs | Below the ring | Result interval | Result fields | Instruction in `-c` |
| --- | --- | --- | --- | --- | --- | --- |
| `#` | interleave `A # B` | two: `a` from the top, `b` from the bottom | - | new stamp, Δa·Δb/(Δa+Δb) | the same as each input | `STREAM_HASH` |
| `+` | sum `A + B` | two: `a` from the top, `b` from the bottom | - | new stamp, min(Δa, Δb) | sum of the fields of both inputs | `STREAM_ADD` |
| `&` | left de-interleave `C & r` | one | badge `Δb = r` | new stamp, interval of component A | unchanged | `STREAM_DEHASH_DIV` |
| `%` | right de-interleave `C % r` | one | badge `Δa = r` | new stamp, interval of component B | unchanged | `STREAM_DEHASH_MOD` |
| `−` | difference (interval conversion) `A - r` | one | badge `Δ = r` | new stamp equal to `r` | unchanged, so no slash | `STREAM_SUBTRACT(r)` |
| `>` | shift `A > m` | one | badge `m = 2` | unchanged, so no stamp | unchanged | `STREAM_TIMEMOVE(m)` |
| `@` | AGSE window `A @ (k, w)` | one | badge `k = 1, L = 4` | new stamp | `\|w\|` | `STREAM_AGSE(k,w)` |
| `min`, `max`, `Σ`, `avg` | reductions `MIN(A)`, `MAX(A)`, `SUMC(A)`, `AVG(A)` | one | - | unchanged, so no stamp | 1 | `STREAM_MIN`, `STREAM_MAX`, `STREAM_SUM`, `STREAM_AVG` |

Some signs need a comment:

* The order of arguments matters for `#` and `+`, so the left argument always enters through the top port `a` and the right one through the bottom port `b`. A horizontal inlet into these nodes would be a drawing error.
* The de-interleave `&` recovers the left component of an interleave and `%` the right one. The badge gives the interval of the other component, as the argument in the query does. See the [operator definitions](../mathematical-foundations/algebra-of-regular-time-series.md) for formulas and conditions.
* The difference changes only the interval, not the schema. No slash follows its ring, and the stamp repeats the value from the badge.
* The shift changes neither the interval nor the number of fields. It changes the logical origin of the stream, which the drawing shows as an `O = +m` stretch (see [Edge Signs and Colors](edge-signs-and-colors.md#logical-origin-o-and-tail-w)).
* The badge of the AGSE window names the window size `L`. It corresponds to the parameter `w` in [AGSE Sliding Data Window](../query-execution/agse-sliding-window/README.md). The badge shows a negative size with a minus sign.
* A reduction folds all fields of a record into one value. The symbol in the ring matches the keyword, except that `SUMC` has the symbol `Σ`. Three-letter symbols use a smaller font so that they fit inside the ring.
* When a parameter is a `LET` constant, the badge shows its name, for example `m = lag` (see [State and Rules](state-and-rules.md)). A `VAR` variable cannot be an operator parameter, because a parameter fixes the shape of the plan at compile time.

An intermediate node created by the compiler, such as `STREAM_HASH_B_D`, is drawn as the operator ring alone. Only a stream named in the query gets a black ring with a label after the operator ring.

## Track anchors

Four signs are not operators. They mark where a track starts, branches, passes through a name or ends.

| Sign | Meaning | RQL construct |
| --- | --- | --- |
| green dot in a black outline at the start of a track | data source (ephemeris), always in the first column | `DECLARE ... STREAM x, Δ ...` |
| the same dot in the middle of a track | branch: the stream has several consumers (several `PUSH_STREAM(x)` instructions in `-c`); a track can split only at a dot | the same stream used in several queries |
| black ring without a symbol, with a label | stream named in the query; a query without an operator in `FROM` (for example `SELECT a*2 STREAM x FROM y`) is the black ring alone | `SELECT ... STREAM x` |
| red arrowhead | outlet: no other stream of the plan reads this stream, so the result leaves the plan; all outlets stand in the last column | stream without consumers in the plan |

A stream family `SELECT ... STREAM x[N]` gives N separate tracks with black rings `x[0]`, `x[1]` and so on. Track `x[0]` is at the top. The compiler lists the members of the family as `x$0`, `x$1` and so on.
