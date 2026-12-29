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

## Field names with a single source

In a sum, the number in a field name is the position in the output schema. When `*` expands a single source, the numbers come from one counter shared by the whole plan.

```rql
DECLARE x INTEGER, y INTEGER STREAM src, 0.1 TEXTFILE 'src.txt'

SELECT * STREAM raw  FROM src
SELECT * STREAM copy FROM src
```

The compiler goes through the output streams by name and always expands a producer before its consumer. So `copy` comes first with the fields `src_0` and `src_1`, followed by `raw` with `src_2` and `src_3`, even though `raw` appears earlier in the file. Intervals are not yet resolved at this point, so when they differ, the numbers can follow a different order than the nodes in the `-c` listing. Another query with `*` can shift these numbers: after adding `SELECT * STREAM both FROM src`, the fields of `raw` are named `src_4` and `src_5`. The values, types, and record layout of `raw` do not change.

If a consumer reads fields by name, list them explicitly. The query `SELECT src[0], src[1] STREAM raw FROM src` gives the fields `raw_0` and `raw_1` regardless of the rest of the plan.

> **⚠️ Warning**
>
> In releases up to and including 0.1.17, the numbering depends on the order of queries in the file: in the example above, `raw` has the fields `src_0` and `src_1`, and `copy` has `src_2` and `src_3`. Such names can change after an engine upgrade, and a query that uses them in the same plan can read a different column without any error. Replace such references with indexes before upgrading. The new engine accepts files kept by `ROTATION`, and their `.desc` retains the old names.

Shifted numbers also affect queries within the same plan. Below, `second` reads the second column of `raw`, because that column is named `src_1`.

```rql
DECLARE x INTEGER, y INTEGER STREAM src, 0.1 TEXTFILE 'src.txt'
DECLARE level INTEGER STREAM aux, 0.1 TEXTFILE 'aux.txt'

SELECT *     STREAM raw    FROM src
SELECT src_1 STREAM second FROM raw
```

> **⚠️ Warning**
>
> After you add `SELECT * STREAM alarm FROM aux` to this plan, `second` reads the first column of `raw` instead of the second. The `alarm` stream is expanded before `raw` and takes number 0, so the name `src_1` moves to the first column. This also affects rule conditions: a `RULE` with `ON raw WHEN raw.src_1 > 35` then checks the first column instead of the second. The compiler reports no error or warning: it rejects the plan only when the schema has no field with the given name. Renaming a stream can have the same effect. Refer to fields created by `*` by index: `raw[1]` always means the second column.
