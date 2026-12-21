# Edge Signs and Colors

A track always has the same width as the outline of a ring, so a node looks like a thickening of the track and the width encodes nothing. Three quantities describe a stream: its interval, its number of fields, and the pair O and W at its start. Each has its own sign with a number on the track, so you can read all three at once without judging anything by eye.

## Interval: the oval stamp

The stamp `Δ = 1/2` stands right after the node that sets the interval. A segment without a stamp has the interval of the previous segment. The value in the stamp matches the number in parentheses after the stream name in the `xretractor -c` listing, for example `F(1/3)`. The tool always writes it as a fraction, for example `Δ = 1/1000`. A stamp stands only on a straight segment of the track, because on a diagonal it would be hard to read.

Operators that do not change the interval, the shift `>` and the reductions, are not followed by a stamp.

## Number of fields: the slash with a number

A stroke across the track with a number next to it gives the number of fields of the stream. The slash stands where the number of fields is set: after a source, after the sum `+`, after the window `@` and after a reduction. Further segments carry the number without repeating it. A numeric array adds as many fields as it has elements, and `STRING[N]` is one field. In the [operator example](node-signs.md), stream `B` has the fields `b INTEGER` and `c INTEGER[3]`, so it has four fields.

At the interleave `#` a slash always stands on both inputs, because both streams must have the same number of fields. Two different numbers at one `#` ring mean an error in the plan, visible without reading the query.

## Logical origin O and tail W

Two signs describe the start of a stream. Both stand right after the node, on a short stretch of track of fixed length, with the number in a label above it. The length of the stretch does not depend on the value.

| Sign | Label | Value in `-c` | Meaning |
| --- | --- | --- | --- |
| dotted outline along both edges of the track | `O = +n` | `origin=n` | logical origin: the first record of the stream has index n, so the first n slots have no records |
| stripes across the track | `W = n` | `tail=n` | tail: the records exist, but their emission is delayed by n slots of the stream |
| plain track with a label | `O = 0` or `W = 0` | no `origin=` or `tail=` | the logical origin or the tail dropped to zero at this node |

Neither stretch means zeros or `NULL` records. [Tails, Logical Origins and Operator Observability](../mathematical-foundations/operator-tails-and-observability.md) explains both values in detail.

O and W signs stand only where the pair (O, W) changes relative to the input of the node. A segment without these signs has the O and W of its single input. That is why a drop to zero has its own label: in the [operator example](node-signs.md), stream `L` inherits the tail `W = 1`, while after the de-interleave `%` the label `W = 0` shows that `R` has no tail. After a source and after a node with two inputs, `#` or `+`, there is nothing to inherit, so a missing sign there means zero.

On one segment the signs always come in the same order: node, O, W, interval stamp, slash.

## Ports, diagonals and direction

The flow always runs to the right. Sources stand in the first column on the left and outlets in the last column on the right. A track changes level only at 45 degrees. All coordinates lie on an 8 px grid.

The binary operators `#` and `+` have two vertical ports labelled with letters: `a` at the top for the left argument and `b` at the bottom for the right one. Unary operators have their input on the left and their output on the right.

Two tracks crossing without a dot only cross in the plane of the drawing and exchange no data. A branch of a stream is always marked by a green dot.

## Colors

The notation uses four colors and white. Each color has one meaning.

| Color | Value | Where it appears |
| --- | --- | --- |
| blue | `#6699FF` | only the outline of a stream operator ring |
| black | `#101114` | tracks, stamps, slashes, badges, labels, the black ring of a named stream, and the whole state layer and cards |
| green | `#17A05C` | inside the dot of a source or branch |
| red | `#D33A2C` | contact with the outside: the outlet arrowhead and the arrowhead of `DUMP` and `SYSTEM` actions |

Colors follow a few rules:

* A color never encodes a number. Interval, number of fields, O and W are always written as numbers or shown by shape.
* Every color has a counterpart in shape. The `--mono` option turns all colors black, and the drawing can still be read in full: an operator ring has a symbol inside while the ring of a named stream is empty, a source dot is filled, and an outlet is an arrowhead. Every sign of the notation passes this black test.
* A color has one value, without shades, transparency or gradients.
* Green and red appear only on dots and arrowheads, never on a track or in the background of a badge.

The `--invert` option draws the plan on a black background, for example for a slide. Black and white swap, while blue, green and red stay the same.
