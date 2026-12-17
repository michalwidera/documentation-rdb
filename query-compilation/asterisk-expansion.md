# Asterisk Expansion

In SQL, `SELECT *` expands the field list using the result schema. RQL uses `*` in a similar way. Consider the sum of two streams.

The example uses the same declarations as the rest of the chapter.

```rql
DECLARE a BYTE, b INTEGER STREAM core0, 0.1 TEXTFILE 'sensor_a.txt'
DECLARE c INTEGER, d FLOAT STREAM core1, 0.2 TEXTFILE 'sensor_b.txt'

SELECT *         STREAM merged FROM core0 + core1
SELECT merged[2] STREAM result FROM merged
```

Save the example as `query.rql` and compile it to obtain the following plan.

```bash
$ xretractor -c query.rql
```

```rasm
{{#include ../regen/out/wildcard.txt}}
```

For `core0 + core1`, the compiler expands `*` into four fields in operand order. It copies the fields of `core0` (`BYTE` and `INTEGER`) followed by those of `core1` (`INTEGER` and `FLOAT`). Each field name combines the source name with its zero-based position in the output schema. The fields are `core0_0`, `core0_1`, `core1_2`, and `core1_3`. In the `result` query, `merged[2]` reads the first field of `core1`, of type `INTEGER`.

Reverse the operands to `core1 + core0` and keep the rest of the query unchanged. Now `merged[2]` reads the first field of `core0`, of type `BYTE`. The field at that position in the combined schema determines the type.

> **ℹ️ Info**
>
> The `Pattern3` scenario checks `SELECT *` expansion for a single source with an output file and retention. See [Integration Tests](../appendices/integration-tests.md).
