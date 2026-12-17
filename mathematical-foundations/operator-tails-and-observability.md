# Tails, logical origins and operator observability

In the output of `xretractor -c`, two annotations can follow a stream's name and interval. `origin` gives the logical index of the first record. `tail` gives the delay between a record's indexed slot and its emission, in slots of that stream. The compiler omits annotations with a value of zero.

## Reading the start of a stream

Consider two streams with an interval of 1/10 s. Their headers in the plan listing look like this.

```text
merged(1/10)    tail=1    origin=2
shifted(1/10)   origin=2
```

Both streams start at index 2. For `shifted`, the first two slots are empty and the first record appears at the end of the third slot, at 0.3 s of logical time. For `merged`, it takes one more slot, until 0.4 s. In both cases the first stored record occupies position 0 in the buffer.

The number of initial slots without emission is `origin + tail`. The engine inserts no zeros or `NULL` records in those slots. A record containing a `NULL` value in the data occupies its own position in the stream.

The read maps for interleave, deinterleave, difference, and sum compute indices without floating-point rounding, using `__int128` intermediates. The read layer keeps the wider source index. If it points outside the records available in the epoch and the stream's retained history, the engine treats the record as unavailable.

## Tails of phase operators

Interleave `#`, de-interleaves `&` and `%`, and difference `-` may have intervals different from those of their inputs. Read `tail` in output slots. One slot represents 0.25 s at an interval of 1/4 s and 0.5 s at an interval of 1/2 s. [Model Implementation](model-implementation.md) gives three examples showing when de-interleaving returns the first record of each component.

## Windows and history

An [AGSE window](../query-execution/agse-sliding-window/) appears in the output only when it is complete. Skip windows that would extend before the start of the source when counting records. Use `origin` to find the first index. When comparing two plans, align records by logical index.

History capacity tells you how many producer records the engine must retain for consumers. The compiler computes it separately in the [`computeRequiredCapacities` pass](../query-compilation/compilation-passes.md#computerequiredcapacities).

A read outside available history internally returns an all-null record as a failsafe. A correctly compiled plan never materializes it: `logicalOrigin` skips slots without a definition, `startupLatency` skips slots not yet determined, and the history capacity retains every required index. The `it_k19_boundaries` test distinguishes this case from a genuine `NULL` located inside a full window. `storage::read()` and `storage::revRead()` report a missing record through a separate status and also set an all-null pattern, so a reducer absorbs such a record instead of folding zeros out of it (→ [Files](../data-processing-system-architecture/data-storage-format/files.md#reading-a-record-that-does-not-exist)).

The `it_k24_capacity` test checks history depth. The `ut_h10aGate` test compares the origins and tails of individual operators and their compositions with a reference model.
