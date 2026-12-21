# Rules of a Correct Drawing

The notation is useful only if an incorrect drawing looks incorrect at once. The twelve rules below describe a correct drawing. `rql2svg` checks them for every plan and prints violations on standard error with the rule number in square brackets, for example `[02]`. The drawing is still written, and the command exits with code `1` (see [Diagnostics](../appendices/command-line-options/rql2svg.md#diagnostics)).

| Rule | Statement |
| --- | --- |
| 01 Path | Every node lies on a path from a source to an outlet. A free track end is an error. |
| 02 Branching | A track splits only at a dot. Two tracks crossing without a dot only cross in the drawing and exchange no data. |
| 03 Binary ports | `#` and `+` have exactly two vertical inlets: `a` at the top and `b` at the bottom. |
| 04 Schema match | At `#` both inputs have the same number of fields. |
| 05 Defined interval | Every segment has an interval: its own stamp or an inherited one. A stamp stands only on a straight segment. |
| 06 Parameter under the node | A scalar value hangs in a badge below the ring, never as a second input line. |
| 07 Direction | The flow runs to the right, sources stand in one column on the left and outlets on the right. No track goes back to the left. |
| 08 Black test | A drawing without colors stays correct and readable. |
| 09 Control line | A thin control line may run to the left, but it never crosses a track and goes through the state bus. |
| 10 Read by name | Every cut-corner badge has a cell on the state bus, and every named rectangular badge has a row in the `LET` plate. |
| 11 A rule does not change a track | Removing a diamond changes no stream, unless its `DO SET` writes a variable that the plan reads. Then the control line must be drawn. |
| 12 Text order | When several rules write the same variable in one slot, the later one in the text wins. Diamonds carry order numbers. |

In dense plans, for example when one source has many consumers, the layout may not avoid unnecessary track crossings. The tool then reports warnings for rules 02 and 09, but the drawing still shows the plan faithfully.

## Simplified view

The `--alphabet` option draws a compact flow diagram, handy for a slide or a quick overview. The drawing below shows the same plan as the [first example](README.md#first-example).

<figure><a href="../assets/notacja-alfabet.svg"><img src="../assets/notacja-alfabet.svg" alt="The same plan F = ((B#D)+A)>2 in the simplified view: no stamps at the sources, no O and W, no port letters, and an outlet turned diagonally and labelled out"></a><figcaption><p>The plan of the first example drawn with <code>rql2svg --alphabet</code></p></figcaption></figure>

The simplified view leaves out part of the full drawing and relaxes rule 07:

* there is no state layer, no cards, no O and W signs and no port letters;
* sources have no stamps; a stamp stands only where an operator computes a new interval that no other sign already shows, so it is missing, for example, after a difference, whose badge gives the interval;
* a slash stands at a source with several fields and where the number of fields changes, but not at the interleave `#`;
* badges are shorter (`m=2`);
* a source stands right before its first consumer, so sources need not share one column;
* an outlet stands right after the end of its branch, usually turns at 45 degrees, and is labelled `out`.

Read exact intervals, field counts and the values of O and W from the full drawing or from the `xretractor -c` listing. The `--alphabet` option cannot be combined with `--cards`.

## What the notation does not show

* **Constructs without a sign.** The `MEMORY` and `VOLATILE` storage types, record windows of the `SELECT` list and ad hoc queries attached to a running plan have no sign of their own yet. A query with a record window looks like an ordinary query without an operator in `FROM`.
* **Relationships between operators.** That the de-interleaves `&` and `%` undo the interleave `#`, and the difference undoes the sum, is a property of the algebra, not a data flow in the plan. A separate diagram in [Graphical Representation](../mathematical-foundations/algebra-operator-relationships.md) shows these relationships.
* **Input from outside the plan.** The notation has a sign for a stream entering from outside: a red dot with a white core. RQL has no such construct yet, so `rql2svg` does not draw this sign.
* **Font in print.** Text in the drawing stays text and is not converted to curves. If the system lacks the font named in the SVG file, the browser substitutes another monospaced font.
