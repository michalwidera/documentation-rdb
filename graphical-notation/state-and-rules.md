# State and Rules

Rings and tracks show the stream algebra of the `FROM` clause. A plan also has a second, scalar domain: field expressions in the `SELECT` list, `LET` constants, `VAR` variables and `RULE` rules. The notation adds no new color for it. It uses black shapes and a thin 3 px line, which in the scalar domain ties an element to its place in the plan. Field and rule cards are drawn with the `--cards` option.

```rql
{{#include ../regen/notacja-stan.rql}}
```

<figure><a href="../assets/notacja-stan.svg"><img src="../assets/notacja-stan.svg" alt="Plan with state: source core0, shift > with the badge m = lag, stream str1 with a field card, two rules raise and alarm as diamonds on a rail, a VAR bus with the cell lim = 2 and a LET plate with the rows prog and lag"></a><figcaption><p>Plan with constants, a variable and rules drawn with <code>rql2svg --cards</code></p></figcaption></figure>

## Field card

A field card hangs on a thin line below the black ring of a named stream. Its header holds the stream name and interval, and each row holds one item of the `SELECT` list, written as in the query. The card shows the source text, not the stack program that the compiler derives for the field and prints in `-c` under its name.

The two domains stay apart: a scalar operator, such as `+` in `core0[0] + 1`, never lies on a track, and a stream operator with a blue ring never goes into a card. A stream family `x[N]` has one shared card with the header `x[0..N-1]`. When there is no free room for a line between the card and the ring, only the name in the header ties the card to the ring. Long items are not wrapped; the card gets wider.

## LET constants

A constant has a value fixed at compile time, so it is drawn as a plain rectangle, like a parameter badge. The `LET` plate on the right of the drawing lists all constants of the plan in query order, with their values as written in the source. In the example these are `prog = 100` and `lag = 2`.

The `-c` listing already substitutes the value of a constant, for example `STREAM_TIMEMOVE(2)`. `rql2svg` recovers the name from the query text, so the badge shows `m = lag` and the rule card shows the rectangular badge `?prog`. If two constants with the same value appear in the same part of the query and cannot be told apart, the badge shows the number and the tool prints a warning. A constant has no line, because nothing changes it.

## VAR variables

A variable can change its value while the plan runs, so its sign is a rectangle with a cut corner. Variable definitions lie on the state bus, a rectangle with a dashed outline and the header `VAR`. Each variable has a cell on the bus with its initial value, for example `lim = 2`. The bus exists only in a plan that has variables.

A plan reads a variable by name, `?NAME`, only in the `SELECT` list, in the `WHEN` condition and on the right-hand side of `DO SET`. That is why the cut-corner badge `?lim` appears in a field card or a rule card. No line runs from the cell on the bus to the badge: only the name ties them together. [A variable cannot be an operator parameter](../query-language-construction/var-command.md), because a parameter fixes the shape of the plan at compile time.

## Rules

A rule creates no stream, so it is not a ring and has no track. It is a diamond on a thin rail that leaves the ring of the stream named in `ON`. The rule name stands below the diamond, and the diamond holds the rule's number in the order of the query text. When the plan has only one rule, the diamond holds `?`.

A rule has exactly one action. Two actions under the same condition are therefore two rules and two diamonds, like `raise` (1) and `alarm` (2) in the example. On the rail the `DO SET` rules come first, followed by the rules with external actions. With `--cards`, a rule card hangs below the rule name: the `WHEN` condition broken before each top-level `AND` and `OR`, and the `DO` action in the last row.

## Actions

| Action | Sign |
| --- | --- |
| `DO SET ?V = ...` | thin line with an open arrowhead from the diamond to cell `V` on the state bus: a write to the plan state |
| `DO DUMP a TO b` | red solid arrowhead labelled `DUMP a TO b`: the action leaves the plan, like an outlet |
| `DO SYSTEM '...'` | red solid arrowhead labelled `SYSTEM` |

A control line may run to the left, against the direction of flow, but it never crosses a track, because it goes through the state bus. When several rules write the same variable in one slot, the rule that comes later in the query text wins. Several arrowheads then reach one cell, and the numbers in the diamonds show which rule wins.

## A loop through state

The example closes a loop: the rule `raise` writes `lim = 4`, and the field card of `str1` reads `?lim`. No line runs back along the track; the name shows the dependency, because the same cut-corner badge appears in the card and on the bus. A write [becomes visible in the next slot](../query-language-construction/var-command.md#updates-become-visible-in-the-next-slot), so the `str1` record of the current slot still carries the previous value.

Removing a diamond changes no stream, unless the rule writes a variable that the plan reads. Then the `DO SET` line is the only record of this dependency in the drawing and must be drawn.

## A plan with several blocks

Streams that no track connects form separate blocks of the plan. When the plan has variables, the state bus becomes the axis of the drawing. Blocks lie alternately below and above it, starting with the first block below the bus. Diamonds always hang on the bus side and field cards on the opposite side, so no control line crosses a track. This way the bus can connect streams with different intervals without any stream operator.
