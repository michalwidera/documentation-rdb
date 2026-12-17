# DECLARE Read Options

The `DECLARE` command accepts four optional directives that affect how a declared file source is read and its lifecycle:

```rql
DECLARE field type STREAM name, rate BINFILE | TEXTFILE source
    [DISPOSABLE]
    [ONESHOT]
    [LOOP]
    [HOLD]
```

The directives are independent and can be combined in the order shown above, with one exception: `LOOP` and `ONESHOT` exclude each other. They apply to replayed files (`BINFILE`, `TEXTFILE`). The live source `DEVICE` takes only `ONESHOT` of them, with the meaning described below - see the [matrix](#options-and-source-kinds-matrix) at the end of the chapter. The read deadline of `DEVICE` is set by the separate `TIMEOUT` clause, described in the [DECLARE Command](declare-command.md#reading-a-device-source-and-timeout) chapter.

## ONESHOT

Without `ONESHOT` or `--until-eof`, a file is read in an infinite loop - once the end of the file is reached, the read position returns to the beginning. `ONESHOT` disables the loop: the file is read exactly once, and once exhausted the stream returns records with every field marked `NULL`. The record bytes are zeroed, but the null markers distinguish missing data from a numeric zero. Without `--until-eof`, exhausting the file neither ends the process nor deletes the file.

An empty looped `TEXTFILE` provides no record even after rewinding. Starting with the first read, the accessor returns `EIO` with zeroed bytes and every field marked `NULL`; it does not mark the source as exhausted. The service treats this absence as a `NULL` record rather than an `ONESHOT` end of file. With `ONESHOT` (including `--until-eof` without `LOOP`), the first read of an empty `TEXTFILE` marks the source as exhausted, provides a `NULL` record, and returns `EXIT_SUCCESS`. With `-u` the run ends after the first slot. Without looping, missing tokens in the final record become `NULL`, while fields already read retain their values. `ut_facctxtsrc` guards these cases.

For a read failure handled with a `NULL` record, `SourceBuffer` logs `Read failure from declared source` only on the first such failure of that source. Later slots do not repeat the message. This is a `WARN` message, compiled out in `Release`; `ut_sourceBuffer` guards the rule.

```rql
DECLARE measurement INTEGER STREAM burst, 0.1 BINFILE 'data.dat' ONESHOT
```

Use case: one-off loading of historical data into the system.

A `DEVICE` source has no file to rewind, so `ONESHOT` changes only the meaning of the end of data. Without `ONESHOT` the end of data means there is no writer: the slot gets a `NULL` record, and a writer connecting again resumes the data. With `ONESHOT` exhaustion is the first end of data after at least one byte was received; from then on the source returns only `NULL` records, also when another writer connects.

```rql
DECLARE sample INTEGER STREAM recording, 1/100 DEVICE '/tmp/recording.fifo' ONESHOT
```

The `--until-eof` (`-u`) option of `xretractor` reads all sources except declarations with [`LOOP`](#loop) as if every declaration carried `ONESHOT`, and stops processing once the first of them is exhausted. For a `DEVICE` source exhaustion is checked before the slot that would get a `NULL` record from beyond the end of data, so such a record reaches no stream.

The source must pass the [availability check](declare-command.md#file-kind-check) before execution. A missing file or failed open ends the run with an environment error, K4, and code `EIO`, including with `--until-eof`. A successfully opened FIFO without a writer follows the first-data waiting rule described above.

## LOOP

`LOOP` forces looped reading of the file also when the run uses `--until-eof` (`-u`). Without `-u` it changes nothing, because the file returns to its beginning after the end of data anyway. With `-u`, a declaration with `LOOP` does not get `ONESHOT`, is never counted as exhausted, and does not end the run - the end is set by the first exhausted source without `LOOP`.

```rql
DECLARE MLII INT, V1 INT STREAM ecg, 1/360 BFILE 'rec205'
DECLARE bp_coef INT[25] STREAM bpf, 1 TFILE 'bp_coef.txt' LOOP
```

A file containing one record of filter coefficients is a useful example. Without `LOOP`, `xretractor -u` would stop after the first period of the coefficient stream (1 s here). With `LOOP` it rereads the coefficients until the recording `rec205` ends. If all declarations specify `LOOP`, no source can trigger `-u`. Processing continues until the `-m` limit, an operator stop (a keypress without `-k` or a signal), or the time horizon.

The same rule applies to a declaration added by an Ad Hoc query to a service started with `--until-eof`, and to the engine embedded in Python when the plan was compiled with `until_eof=True` (the default of `compile()`, see [Python and Jupyter API](../appendices/python-jupyter-api.md)).

`LOOP` together with `ONESHOT` is a compile error (`DECLARE s: LOOP and ONESHOT exclude each other`). `DEVICE` does not take `LOOP`, because a live source cannot be rewound (`DECLARE s: DEVICE does not take LOOP; a live source never rewinds`). The ending rule is checked by the `untileof_stop` test.

## DISPOSABLE

When the source's storage is closed - at the end of the process or when the plan is replaced - the system deletes the input file named in the declaration itself, the stream descriptor (`.desc`) and the metadata files (`.meta`, `.meta.shadow`), if they exist. The deletion depends neither on the end of the data nor on `ONESHOT`: a file read in a loop is deleted at closing as well, even if it was not read to the end.

```rql
DECLARE temp INTEGER STREAM one_time, 0.1 BINFILE 'temp.dat' DISPOSABLE ONESHOT
```

The combination `DISPOSABLE ONESHOT` is useful for temporary one-off input, but it is not required.

## HOLD

The file is opened when the plan starts, but physical data reading is held until the first request for this stream's data - fetching data by a query or preparing a record for a client (e.g. an Ad Hoc query). Merely listing the plan does not release the hold. Until the stream is queried, the system shows zero values for it; the first record of the file is read in the next step after the release. The hold is one-off - it does not return when the consumers go away.

```rql
DECLARE sparse INTEGER STREAM optional_stream, 1.0 BINFILE 'sparse.dat' HOLD
```

Use case: keeping the start of a recording until it is first needed, e.g. on user request via `xqry`. The combination `ONESHOT HOLD` replays the file once, from the moment of the first request.

## Comparison table

| Directive     | Read loop | Deletes files at closing | Delayed read start |
| ------------- | :-------: | :----------------------: | :-----------------: |
| _(default)_   | yes       | no                       | no                   |
| `ONESHOT`     | no        | no                       | no                   |
| `LOOP`        | yes, also with `-u` | no             | no                   |
| `DISPOSABLE`  | yes       | yes                      | no                   |
| `HOLD`        | yes       | no                       | yes                  |

## Options and source kinds matrix

| Option       | `BINFILE` | `TEXTFILE` | `DEVICE` |
| ------------ | :-------: | :--------: | :------: |
| `ONESHOT`    | yes       | yes        | yes      |
| `LOOP`       | yes       | yes        | no       |
| `DISPOSABLE` | yes       | yes        | no       |
| `HOLD`       | yes       | yes        | no       |

`DEVICE` with `DISPOSABLE` or `HOLD` is a compile error naming the stream and the option, e.g. `DECLARE s: DEVICE does not take HOLD`; `LOOP` has its own message, given in [LOOP](#loop). The reasons: holding the reads does not stop the producer, it only builds up a backlog, and `DISPOSABLE` would delete the path of the device or FIFO, whose lifecycle does not belong to the reader. `ONESHOT` on `DEVICE` does not rewind a file, it only marks the end of data - see [ONESHOT](#oneshot).

The deprecated `FILE` form resolved as `DEVICE` (a `/dev/...` path) behaves the same: it refuses `DISPOSABLE`, `LOOP`, and `HOLD` and accepts `ONESHOT` - see [Deprecated FILE form](declare-command.md#deprecated-file-form).
