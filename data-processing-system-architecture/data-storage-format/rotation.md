# File Rotation Mechanism

By file rotation we mean the controlled closing of the current set of data and metadata files and moving them to historical versions (`.old<N>`), so that a new session can begin writing from a clean state without losing earlier measurements. This is done in order to separate successive acquisition sessions, preserve a full audit trail, and make it easier to diagnose problems over time. The goal of rotation is both to maintain operational tidiness (a current working set plus a session archive) and to make it possible to recover and compare historical data.

## Default behavior (without the `ROTATION` directive)

Without the `ROTATION` directive in the RQL script, `xretractor` **deletes** artifact files (binary data, `.desc`, `.meta`) on every startup and begins recording from scratch.

Rotation and deletion do not apply to ephemerides (`DECLARE`). That does not mean an ephemeride has no file at all: its data source (a text file, a device) is external to the system and untouchable, and next to it a `.desc` descriptor describing the read schema is created - `storage::attachDescriptor()` writes one for every stream, declared ones included. What an ephemeride does not get is a `.meta` index: for declared sources the `makeMetaIndex()` factory injects an **inert** variant (`metaData` with an empty file path) that keeps null patterns in memory and performs no I/O. It is therefore an absence of metadata persistence, not an absence of the index object itself.

## The `ROTATION` directive and the session counter

The `ROTATION` directive enables history-preservation mode. It takes the path to a file that stores a persistent session counter:

```rql
ROTATION 'rdb_counter'
```

The `PersistentCounter::create()` factory reads the value `N` from the file and writes `N+1`, reserving the next session number before returning the ready object and before archiving begins. `getCount()` still returns `N`, used in the current session's suffixes. A missing file means first use and number 0; an existing empty or unreadable file, or one that does not contain a valid nonnegative integer, stops startup. A process crash can consume a number without creating a complete archive set, so gaps in the numbering are allowed. The counter value does not prove that the preceding rotation completed.

Before startup, delivery to a running service, and `xqry --reset`, the counter is read without reserving a number. Confirmed file absence is valid; invalid contents read successfully (such as an empty file, `-1`, or text) cause a plan refusal. A failure to inspect, open, or read the counter, including a directory in place of its file, is an environment error. Startup and delivery distinguish them through `EPROTO` and `EIO` (`71` and `5` on Linux). On reset, both causes yield `Rejected:` before changing the plan; the current plan continues. Compile-only mode (`-c`) does not read the counter.

In a systemd unit, a plan refusal at startup clears the service query file, while an environment error preserves it for another start after repair. Outside a unit, the operator's file remains unchanged. Never substitute a guessed counter value: deliberately deleting it restarts rotation from 0 and may overwrite existing `.old<N>` archives.

The counter is written through a temporary file: its contents are synchronized with `fsync`, and `rename` then replaces the destination file. Failure before that replacement completes returns Result with `Errc::IO` from the factory; xretractor stops startup with code `EIO`, without clearing the service plan. A read failure or invalid contents detected only when creating the object, after the earlier check, receive the same treatment. After replacement, the engine attempts to `fsync` the directory; failure is reported at ERROR level, but neither rolls back the reservation nor stops startup. The `ut_persistentCounter::PersistentCounterTest.construction_reserves_next_value` test checks the saved value while the object is still alive; refusal classes are covered by `ut_persistentCounter` and `it_env_error_exit-run`.

## Changing field types with retained files

The `.desc` file gets no `.old<N>` suffix: one file describes the working store and all archives of the stream. With `ROTATION`, a `SELECT` stream must therefore have the same field types, sizes, and order as the retained `.desc`. Only field names may change. Any other difference causes the refusal `descriptor schema mismatch` at startup with code `71`, and the files stay unchanged. An ad hoc query is refused in the same way; `xqry` then returns code `2`.

The refusal also covers the `.desc` of a `SELECT` stream with a numeric array field, such as `INTEGER a[3]`, written by releases up to and including 0.1.8. Newer releases write a separate field for each element.

To change a field type, give the stream a new name, or move its `.desc` together with the archives to another directory.

Releases up to and including 0.1.16 do not refuse when the new type is wider. After a change such as `INTEGER` to `DOUBLE`, the engine stops on the first record with the error `program field type does not match descriptor type`, and a longer string is cut without warning to the length in `.desc`.

## Control flow during rotation

At a clean shutdown of session N, the data file, metadata index, and existing shadow files receive the same `.oldN` suffix. The diagram shows the archival order for disk storage; `MEMORY` stores and `DECLARE` sources do not participate in this rotation.

```mermaid
%% pdf-width: 100%
sequenceDiagram
    participant RQL as xretractor
    participant D as data file
    participant M as .meta file
    participant Old as .oldN files

    Note over RQL: session N starts, percounter = N
    Note over RQL: PersistentCounter writes N+1 before archiving
    RQL->>D: open storage
    RQL->>M: prepare index
    Note over RQL: operation - writing records
    RQL->>D: append records
    RQL->>M: update RLE index
    Note over RQL: clean session shutdown
    RQL->>Old: archive .meta.shadow if present
    RQL->>M: flushCurrentEntry()
    RQL->>Old: rename .meta to .meta.oldN
    RQL->>Old: accessor destructor - data and shadow under .oldN
```

_Fig. 25. File rotation sequence - session start and stop_

`storage::~storage()` calls `metaData::rotate(N, false)`: it flushes the pending RLE entry, archives the index, and detaches it from the file without creating a new active `.meta`. The `storageShadow` variant first archives an existing `.meta.shadow`. The accessor destructor then rotates the data and its shadow. Files with the same number belong to the same session and allow its values and `NULL` bits to be reconstructed.

If startup finds empty data but a nonempty index left by an older engine, `detectStartupState()` resets the orphaned index. It does not assign it the current session number. This also happens when gap detection is disabled. Shutdown archiving is not a transaction over the entire file family; interrupting the process during renames can leave an incomplete set.

## Files left by an interrupted session

A normal shutdown archives the session's files itself. After `kill -9`, a power loss, or adding `ROTATION` to a plan that previously ran without it, the files keep their working names. The next start archives them before opening the stores, so the new session begins with empty files and no archive mixes data from two sessions.

* The archive gets the number of the interrupted session, one less than the value stored in the counter file.
* If the counter has not assigned a number yet, or an archive of any of these files already has that number, the engine reserves the first free one. It never overwrites existing archives.
* The data, `.meta`, their `.shadow` files, and retention segments are archived. `.desc` stays.
* Files of in-memory streams (`VOLATILE` and `STORAGE MEMORY`) are deleted.

The same rule applies to `xqry --reset` and to a stream [attached ad hoc](../../query-execution/ad-hoc-queries.md#attaching-a-stream-again).

Releases up to and including 0.1.16 append new records to the files they find. The archive then contains data from two sessions, and a stream that reaches into history, such as `src>2`, yields only `NULL`.

## Rotation failures and archive durability

Data, data-shadow, metadata, and metadata-shadow renames use `rotateStorageFile`. After a successful `rename`, the engine calls `fsync` on the containing directory; if the source and destination directories differ, it attempts to synchronize both. Failure to inspect a path, rename a file, open a directory, call `fsync`, or close the descriptor is reported at ERROR level, including in Release, with the path and cause. Overwriting an existing archive also produces an ERROR message, but is not blocked: its previous contents are lost.

Directory synchronization persists file-name entries. It does not replace `fsync` of the archived file's contents or provide a transaction over the complete data and metadata set. If the rename succeeds but subsequent directory synchronization fails, the engine does not undo the rename. After a failure, check archive completeness and rotation diagnostics independently of the counter value.

Failed metadata rotation does not reset the unarchived index. With `reopen=true`, which prepares for further writing, it returns Result with an `Errc::IO` error instead of creating an apparently valid empty index. Storage shutdown uses `reopen=false`: it detaches persistence and returns success, while rotation diagnostics remain in the log. If the metadata shadow stayed under its active name after a failed rotation, the main index also stays under its active name; if the shadow was renamed and only directory synchronization failed, the main index can be archived. Destructor errors do not by themselves change the process exit code, so a successful exit code does not confirm complete rotation. The `ut_storageRotation` test checks operation order, diagnostics, and failure paths.

## What ends up in `.old<N>` files

| File | When it is created |
| ---- | -------------- |
| `<name>.oldN` | Session N shutdown - the accessor renames the data file |
| `<name>.shadow.oldN` | Session N shutdown - the shadow accessor renames the existing data shadow file |
| `<name>.meta.oldN` | Session N shutdown - the index flushes its pending entry and renames the metadata file |
| `<name>.meta.shadow.oldN` | Session N shutdown - `storageShadow` archives the existing metadata shadow |

The `ROTATED FILES` section of `xtrdb -s` groups files by their suffix number. For archives produced after fix #322, the `.oldN` and `.meta.oldN` pair belongs to the same session. Older archives are not automatically renumbered: they may retain the former one-session mismatch and require a provenance check before analysis.

## Example: sequence of three sessions

After three completed sessions (0, 1, 2), and after writing begins in a fourth (3), an example set without shadow files looks like this:

```text
measurement.old0         - data from session 0
measurement.meta.old0    - metadata from session 0
measurement.old1         - data from session 1
measurement.meta.old1    - metadata from session 1
measurement.old2         - data from session 2
measurement.meta.old2    - metadata from session 2
measurement              - current data (session 3)
measurement.meta         - current metadata (session 3)
```

`xtrdb -s measurement` groups the archives under `[0]`, `[1]`, and `[2]`. Group `[3]` appears only when the current session closes. This example illustrates names and their meaning without assuming fixed file sizes.

## Opening a rotated file in `xtrdb`

Rotated files can be examined with the `open` command in `xtrdb`'s interactive mode. The `open` command automatically strips the base name (removes `.old<N>`) and looks for the descriptor `<base_name>.desc`:

```
$ xtrdb
. open measurement.old1
ok
. print
...
```

From the base name, `xtrdb` finds the other files of the same session: `measurement.meta.old1` and, if they exist, `measurement.shadow.old1` and `measurement.meta.shadow.old1`. For a stream with `RETENTION`, these are the segments `measurement_segment_<n>.old1`. The archive therefore shows the same records, `NULL` markers, and overwrites as the store did before rotation.

An archive is opened read-only, and `xtrdb` does not create, change, or delete any file next to it. A number without archive files makes `open` refuse. When `measurement.meta.old1` is missing or describes a different number of records than the data, `xtrdb` prints a [warning](../../appendices/command-line-options/xtrdb.md#a-meta-index-that-disagrees-with-the-data).

Releases up to and including 0.1.16 look for the index under the name `measurement.old1.meta`. There, every `NULL` field of an archive reads as zero, `RETENTION` segments read as an empty store, and unneeded files such as `measurement.old1.meta` and `measurement.old1.shadow` are left in the directory. They can be deleted if nothing was written to the archive with those releases.
