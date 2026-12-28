# xtrdb

The `xtrdb` program is an interactive tool for analyzing artifacts and substrates written by RetractorDB. It mostly works in interactive mode (a REPL), but it also offers a few startup options (e.g. `--help`, `--noprompt`, `--storagemap`).

> **⚠️ Warning**
>
> Interactive and batch `xtrdb` modes refuse to run while any `xretractor` instance in the lock directory is running, including named instances. Stop those instances or wait for them to finish. The tool reads the same `paths.lock_dir` TOML setting as the engine (by default, the process temporary directory), scans the `xretractor_service*.lock` family, and checks whether a lock is held. A stale lock file alone does not cause refusal. The bus of the current `RDB_NAMESPACE` is a second proof: a live instance slot causes refusal even when age-based temporary-directory cleanup deleted its lock file, when a new, unheld file has taken its place, or when the server runs in a different `PrivateTmp` ([#573](https://github.com/michalwidera/retractordb/issues/573)). An instance in a different `RDB_NAMESPACE` is recognized only through its lock file; the same applies when the bus segment is missing or cannot be attached. For a custom lock directory, run `xtrdb` with the same configuration as the server. The `--help` and `--storagemap` options return before this check; `--storagemap` only reads storage state.


The lock-file check opens entries without following symbolic links and in nonblocking mode. It skips disappeared entries, symbolic links, and objects that are not regular files, including FIFOs; such an entry alone does not establish that an engine is running. Any other open error, such as a regular file lacking read permission, causes refusal with exit code `1` and `cannot verify whether xretractor is running`. The tool does not treat the directory as free in that case and does not begin editing storage. The independent bus check still applies.

---

## Running it

```
$ xtrdb                    # interactive mode (with a prompt)
$ xtrdb -n                 # batch mode (no prompt, no "ok")
$ xtrdb --noprompt         # same as -n
$ xtrdb noprompt           # backward compatibility (legacy, positional argument)
$ xtrdb -s data_file       # show the storage structure for the given file
$ xtrdb --storagemap file  # same as -s
$ xtrdb -h                 # help and build information, then exit
```

The `-n/--noprompt` mode removes highlighting, the `.` prompt, and the `ok` message - useful when input comes from a file or a pipe. The legacy positional variant `noprompt` still works too.

```
$ xtrdb -n < script.xtrdb
```

The `-s/--storagemap` option only runs the data-file structure report and exits the program (without entering the REPL).

An unknown option or argument parsing error prints a diagnostic on stderr and exits with the code corresponding to `EINTR` (`4` on Linux).

Once started, the tool prints a `.` prompt and waits for a command. Every command ends with pressing Enter.

---

## Command overview

The `help` or `h` command shows the list of available commands:

```
$ xtrdb
.help
exit|quit|q                     exit
quitdrop|qd                     exit & drop artifacts (data, .desc, .meta)
storage [path]                  set storage path for database
policy [name]                   set storage policy
echo                            print message on terminal
system                          execute system command
#|rem [text]                    comment line
help|h                          show this help
append                          append payload to database
cap [value]                     set device stream backread capacity
desc|descc                      show schema (descc: compact single-line)
dropfile [file1] [file2] ... }  remove listed file(s), end with } on the same line
dump                            show payload memory
getpos [position]               show payload value, array elements have own positions
hex|dec                         type of input/output of byte/number fields
input [[field][value]]          fill payload, all fields; pairs may continue on next lines
list|rlist [count]              print first records
meta                            show meta index (null patterns) for open db
metaraw                         show internal meta file structure
open file [schema]              open or create database with schema
                                example: open test_db { INTEGER value STRING name[3] }
print|printt                    show payload (printt: single-line tabular)
purge                           remove all records from database
read|rread [n]                  read record from database into payload
rox                             remove on exit flip (data, .desc, .meta)
set [field][value]              set payload field value
setpos [position][value]        set payload value, array elements have own positions
size                            show database size in records
status                          show current payload status
write [n]                       from payload send record to database
```

### Command arguments

Arguments are given on the same line as the command. Only the schema in `open` and the further pairs in `input` may continue on the following lines.

When an argument is missing or wrong, `xtrdb` prints a message with the command name, skips the rest of the line, and reads the next one. The records, the payload buffer, and the result of `status` stay unchanged:

```text
.set b 300
set: '300' is not a valid BYTE value
.write abc
write: 'abc' is not a valid record number
```

A refused `open` also closes the store that was open before, so later commands answer `unconnected`.

> **⚠️ Warning** A script goes on after a refusal. `append` or `write` after a refused `set` stores the previous buffer content, so a script that changes data should check the output text.

Releases up to and including 0.1.16 do not check arguments. In them, a word given instead of a number ends the session without a message and with code `0`, and `write abc` first overwrites record 0. A number too large for a `BYTE` field is truncated (`300` gives `44`), a missing argument is taken from the next line, and `dropfile` without `}` also deletes files named in the commands that follow.

---

## Session management

| Command           | Description                                                             |
| ------------------- | ---------------------------------------------------------------- |
| `exit`, `quit`, `q` | Exit the tool. Written records remain on disk unless deletion was enabled through `rox`; changes made only in the payload buffer are not saved automatically. |
| `quitdrop`, `qd`    | Exit and delete all files of the open artifact: data, `.desc`, `.meta`, shadow files, and `RETENTION` segments. A data file referenced by `REF` in `.desc` outside the storage directory and `storage.ref_dirs` is kept - only `.desc` is deleted. A rotation archive is left unchanged, together with its `.desc`. |

---

## Environment configuration

| Command           | Description                                                                                        |
| ------------------- | ------------------------------------------------------------------------------------------- |
| `storage [path]` | Set the working directory. Subsequent `open` commands look for the file at this path.                  |
| `policy [name]`    | Set the storage policy (`DEFAULT`, `DIRECT`, `POSIX`, `MEMORY`, …). Must precede `open`. |

TOML configuration is loaded from the standard locations: `/etc/retractor/retractor.toml` (on macOS also [two further system layers](xretractor.md#configuration-file-toml)), then `$XDG_CONFIG_HOME/retractor/retractor.toml` or `~/.config/retractor/retractor.toml`. `xtrdb` has no `--config` option; for a custom lock directory or `storage.ref_dirs` setting, place those keys in one of these layers.

---

## Opening an artifact

```
open file_name
open file_name { TYPE field TYPE field ... }
```

If a `.desc` file exists, the schema is read from it. If not, the schema must be given in `{}`.

If the data file cannot be opened, `open` prints the reason (such as `cannot open output file`) and leaves the storage unopened instead of terminating the process. If the attempt created a new `.desc` file but failed to open the data file, that descriptor file is removed. After fixing the cause, `open` can be retried.

The `REF` field in an existing `.desc` points to the data file and may lead outside the directory set by the `storage` command - this is how the engine describes external `BINFILE`, `TEXTFILE`, and `DEVICE` sources, which `xtrdb` reads without restrictions. For a writable store (`DEFAULT`, `DIRECT`, `POSIX`, and others) whose `REF` points outside that directory, `open` refuses to open it: the diagnostic names the `.desc` and the data file, and refusal occurs before the file is created. Such writes can be allowed through the TOML configuration key `storage.ref_dirs` - a list of absolute directory paths where a `REF` from `.desc` may place the data file (see [xretractor options](xretractor.md#configuration-file-toml)). An invalid entry in this list stops `xtrdb` at startup with `Configuration error: storage.ref_dirs ...`. A `REF` supplied in the schema of `open name { ... }` is the operator's decision and is not subject to this restriction.

A name ending in `.old<N>`, such as `open measurement.old1`, opens a [rotation archive](../../data-processing-system-architecture/data-storage-format/rotation.md#opening-a-rotated-file-in-xtrdb) together with its index and shadow files. An archive is read-only: `write`, `append`, `purge`, `rox`, and `quitdrop` refuse, and `xtrdb` neither creates nor changes any file next to it.

Array field types: `STRING name[8]` means a text field 8 bytes long (array multiplicity = 8).

Examples:

```
.open str1                          # schema from the file str1.desc
.open dump.tmp { INTEGER value }    # schema given manually
.open results { INTEGER a FLOAT b STRING name[8] }
```

---

## Reading and writing records

| Command | Description                                                       |
| --------- | ---------------------------------------------------------- |
| `read N`  | Read record N (0-based) from the file into the payload buffer.     |
| `rread N` | Like `read`, but reads from the end of the file (reverse read).   |
| `write N` | Write the current payload to record N in the file.               |
| `append`  | Append the current payload as a new record at the end of the file.    |
| `purge`   | Delete all records from the file (truncate the file to 0 records). |

A negative index, or one outside the range of a result store, including an empty store, is rejected before reading: `read` and `rread` print `record out of range - read command`, leaving the payload and its previous state unchanged. When there are fewer than `N` records, `list` and `rlist` print all of them, followed by a single `record out of range - list command`. If the range check allows the request but the read itself reports a missing record or an error, the payload state changes to `error`; `list` and `rlist` then print `fetch error`. Declared sources (`BINFILE`, `TEXTFILE`, `DEVICE`) are read only sequentially: each `rread 0` fetches the next record, while `read` and `list` refuse to read a given position and set the state to `error`. The state can be checked with `status`.

On a declared source, `rread N` with `N` greater than zero reads the record `N` positions before the most recently fetched one. It fetches no new record and does not change the history. The history holds as many records as `cap` sets, one by default, so `N` must be smaller than that number. In releases up to and including 0.1.16, every such command reads the most recently fetched record instead of the earlier one.

A successful `write N` or `append` sets the payload state to `stored`. Attempting `append` on a declared `BINFILE`, `TEXTFILE`, or `DEVICE` source that supports only reading sets the state to `error`: the source data and record count remain unchanged, and `xtrdb` continues accepting commands. The payload state reported by `status` is separate from the process exit code; this refusal does not require an error exit.

Write failures returned by the storage layer, including I/O errors, also set the state to `error`: `write` prints `write: ...`, and `append` prints `append: ...`; the terminal continues accepting commands. A batch script should check diagnostics and payload state because process exit code 0 does not confirm that every command succeeded.

The write-state and read-only append-refusal contract is covered by the `it_xtrdb_write_status-run` integration test.

### A `.meta` index that disagrees with the data

On opening a store, `xtrdb` compares the number of records in the data file with the number described in `.meta`. They differ when `.meta` was deleted, truncated, or not copied along with the data. A process killed between writing a record and writing its index entry also leaves a difference, of one record. `xtrdb` prints a warning with both numbers to `stderr`:

```text
warning: 'measurement' holds 40 record(s), but its index 'measurement.meta' describes 30; NULL markers may be missing or misplaced, and writes are refused until purge
```

Reading still works and the exit code stays `0`. A record that the index does not describe is shown without `NULL` markers, so a zero may then be a `NULL` field. `write` and `append` refuse, because an appended record would receive another record's markers. Writing becomes possible again after `purge`, which deletes all records, or after restoring the correct `.meta` from a copy.

There is no warning for an in-memory stream (`VOLATILE`, `STORAGE MEMORY`), because it leaves only `.desc` on disk. `size` then reports zero records, and `meta` prints `meta file not found`. Releases up to and including 0.1.17 also leave `.meta`, which can be viewed with `meta`; in 0.1.17, appending to such a store requires `purge`.

Releases up to and including 0.1.16 do not compare these numbers: they show `NULL` as zero without a warning and accept writes.

---

## Browsing content

| Command | Description                                                                     |
| --------- | ------------------------------------------------------------------------ |
| `list N`  | Print the first N records (from the beginning), one row per record. |
| `rlist N` | Like `list`, but reads from the end of the file.                                |
| `print`   | Print the current payload in multi-line format.                                 |
| `printt`  | Print the current payload on a single line.                                 |
| `size`    | Print the record count and the size of a single record, in bytes.              |
| `dump`    | Print the raw bytes of the current payload in hex format.                    |
| `desc`    | Print the field schema of the open artifact (multi-line).                   |
| `descc`   | Print the schema on a single line (compact).                               |

---

## Editing the payload

| Command          | Description                                                                               |
| ------------------ | ---------------------------------------------------------------------------------- |
| `set field value` | Set the field with the given name in the payload buffer. An array field needs the values of all its elements, for example `set v 8 9 10`. |
| `setpos N value` | Set the element at position N in the payload buffer.                               |
| `getpos N`         | Print the value of the element at position N from the current payload, always in decimal. |
| `input`            | Set all fields at once: `input field value field value ...`. Further pairs may continue on the following lines. The buffer changes only when all of them are correct. |
| `status`           | Print the payload's state: `clean`, `fetched`, `changed`, `stored`, `error`.                      |
| `hex` / `dec`      | Toggle input/output of `BYTE`, `INTEGER`, `UINT`, and `RATIONAL` fields between hexadecimal and decimal. Record numbers and positions are always decimal. |

A position is the number of an element in the record, counted from 0. An array field takes as many positions as it has elements, and a `STRING` takes one. In the schema `{ INTEGER a INTEGER v[3] STRING s[8] INTEGER z }`, the field `a` has position 0, the elements of `v` have positions 1-3, `s` has position 4, and `z` has position 5.

### Value notation

A value is a single word in the notation of the field type and must fit in its range. The rule is the same for `set`, `setpos`, and `input`.

| Field type | Valid notation | Examples that are refused |
| --- | --- | --- |
| `BYTE`, `INTEGER`, `UINT` | An integer, for example `-7`. After `hex`, hexadecimal, also with a prefix, for example `0x1F`. | `1.5`, `12abc`, `256` for `BYTE`, `-1` for `UINT` |
| `RATIONAL` | `numerator/denominator`, for example `-3/4`. After `hex`, both numbers are hexadecimal. | `5`, `1/0` |
| `FLOAT`, `DOUBLE` | A decimal number with a point or an exponent, for example `1.5` or `2e-3`. | `1,5`, `nan`, `inf`, `1e39` for `FLOAT` |
| `STRING` | A word without spaces. Characters beyond the field length are dropped. | none |

In releases up to and including 0.1.16, `setpos` sets only `BYTE`, `INTEGER`, `DOUBLE`, and `STRING` fields, and `getpos` prints nothing for `UINT` and `RATIONAL` fields. A position outside the record or after an array field may end the program there with the message `FATAL: descriptor: no field named ''`.

---

## Null metadata (`.meta`)

| Command | Description                                                                                                             |
| --------- | ------------------------------------------------------------------------------------------------------------------ |
| `meta`    | Print the null and transmission-gap index from the `.meta` file - descriptively (segments with a record count and null pattern).  |
| `metaraw` | Print the raw binary structure of the `.meta` file - every RLE entry with its `count`, `gap`, `bitsetHex` fields.             |

`meta` shows segments with information about nulls and transmission gaps (`gap`). `metaraw` shows the raw binary structure of the `.meta` file.

---

## Other commands

| Command            | Description                                                                                     |
| -------------------- | ---------------------------------------------------------------------------------------------- |
| `rox`                | Toggle removal on exit: the first `rox` after `open` turns it on, the second turns it off. The same files are deleted and kept as with `quitdrop`. |
| `cap N`              | Set the backread buffer capacity for stream devices, from 0 to 65536.    |
| `dropfile f1 f2 … }` | Delete the listed files. The list is closed by `}` on the same line, separated by a space; without it, `dropfile` deletes nothing. |
| `echo text`         | Print text to the terminal (useful in scripts).                                        |
| `system command`   | Invoke a shell command.                                                               |
| `#` or `rem`        | A comment line (ignored). `#` doesn't even print a prompt.                           |

In releases up to and including 0.1.16, the first `rox` in a session does not turn removal on, and `rox` and `quitdrop` leave the `.shadow` file and the `RETENTION` segments behind. A new artifact with the same name then reads the old values. Delete these files manually before reusing the name.

---

## Messages and exit codes

The exit code only tells you whether the session started. Values are those of Linux.

| Message | Code | Cause and action |
| --- | --- | --- |
| `xretractor is running (...) - stop it before using xtrdb.` | `1` | An engine instance is running. Stop it or wait for it to finish; the parentheses give the lock file or the PID and name. |
| `cannot verify whether xretractor is running (lock ...: ...) - refusing to use xtrdb.` | `1` | The lock file cannot be checked, for example for lack of read permission. Run the tool from an account that can access it. |
| `ERROR: ...`, `Configuration error: ...` | `1` | A damaged TOML file or an invalid `storage.ref_dirs` entry. |
| `unrecognised option '...'` | `EINTR` (`4`) | Unknown command-line option. |
| `Descriptor not found: ...`, `Descriptor does not parse: ...` | `0` | `--storagemap` did not find the `.desc` file or cannot read it. |

Once the session has started, a command error neither ends the program nor changes the exit code, which stays `0`. A script must therefore check the output text and the result of `status`. Messages go to stdout, except the warning about a mismatched index, which goes to `stderr`.

| Command message | Cause | What to do |
| --- | --- | --- |
| `unconnected` | The command needs an open store and none is open. | Run `open`. In a script, look for an earlier `open: ...` refusal, because every later command then answers this way. |
| `?` | Unknown command. It also appears when a schema was given for a store that already has a `.desc`: the words of the schema are then treated as commands. | Check the spelling; for an existing store, use `open name` alone. |
| `<command>: missing ...` | An argument is missing on the command line, for example `set: missing BYTE value` or `read: missing record number`. | Add the argument on the same line. |
| `<command>: '...' is not a valid ...` | The word is not a decimal number (`record number`, `number of records`, `capacity`, `position`) or not a value of the field type (`BYTE value`). | Correct the argument; [value notation](#value-notation) gives the rules. |
| `set: unknown field '...'`, `input: unknown field '...'` | The schema has no field with this name. | Check the names with `desc`. |
| `setpos: position N is out of range - the record has M element(s), counted from 0` | The position is outside the record. The same applies to `getpos: ...`. | Count the elements of the fields shown by `desc`; the last one has a position one less than `M`. |
| `cap: capacity N is out of range 0..65536` | The backread buffer capacity is out of range. | Give a value within the range. |
| `dropfile: the list has to end with '}' on the same line - nothing removed` | The `dropfile` line has no closing brace. | Add `}` separated by a space. |
| `dropfile: cannot remove '...': ...` | The file could not be deleted, for example because the name is a non-empty directory. The other files on the list were deleted. | Check the name and the directory permissions. |
| `unrecognized or missing file:...` | The file name is missing on the `open` line. | Give the name before the schema brace, on the same line as `open`. |
| `open: no descriptor file for '...' and no schema - use: open ... { <schema> }` | There is no `.desc` file and no schema was given. | Check the name and the `storage` directory. For a DUMP file, give the schema in braces. |
| `open: schema for '...' is not closed with '}'` | Input ended before the end of the schema. | Add `}` separated by a space. |
| `invalid schema:...` | The schema contains an error; the preceding `Syntax error @Descriptor` message shows where. | Correct the field type or name, for example `INTEGER a`. |
| `open: descriptor parse failed in '...': ...`, `open: storage: empty descriptor file: ...` | The `.desc` file is damaged, empty, or contains no fields. | Restore it from a copy. A schema in braces does not replace an existing `.desc`. |
| `open: storage: unsupported storage type '...' - expected one of ...` | The name given in `policy` or in the `TYPE` field is not a known profile. | Use one of the names listed in the message. |
| `open: cannot open output file '...': ...` | A result store is opened for writing even if you only want to view it. `Permission denied` means no write permission, and `Too many levels of symbolic links` means a symbolic link in place of the data file. | Work on a copy of the files that you can write to. Replace the link with a regular file. |
| `open: Bitset size ... exceeds remaining buffer (... bytes) in ...` | The `.meta` file contains a damaged entry. | Restore `.meta` from a copy. Do not delete it: `open` would create an empty index, and the information about `NULL` values and gaps would be lost. |
| `warning: '...' holds N record(s), but its index '...' describes M; ...` | The `.meta` file describes a different number of records than the data file holds. | Reading is possible, but `NULL` markers may be wrong. Restore `.meta` from a copy; see [index that disagrees with the data](#a-meta-index-that-disagrees-with-the-data). |
| `append: storage: '...' holds N record(s), ...; purge the storage to write again` | A write to a store with a mismatched index. The same applies to `write: ...`. | Restore `.meta` from a copy, or run `purge` if the records are no longer needed. |
| `append: storage: '...' is a rotation archive, which is read-only`, `rox: a rotation archive is read-only` | An attempt to change an `.old<N>` archive. The same applies to `write: ...`, `purge: ...`, and `quitdrop`. | To change the data, copy the archive files to names without `.old<N>`. |
| `open: cannot open output file '....old<N>': No such file or directory`, `open: groupFile: no retention segments of archive '...'` | There is no archive with this number. | `xtrdb -s name` lists the archives. |
| `open: storage: '...' cannot be opened - a ... stream has no rotation archives` | `VOLATILE` streams and declared sources are not rotated. | Open the stream under its own name, without `.old<N>`. |
| `meta file not found: ...` | The store has no `.meta` file. For a declared source and an in-memory stream this is the correct state. | For a result store, check the `storage` directory and whether all files were copied. |
| `warning: unexpected meta payload alignment`, `truncated entry at index: ...` | `metaraw` found an incomplete entry at the end of the `.meta` file, usually after an interrupted write. | Earlier entries are valid and still used. Compare the record counts shown by `meta` and `size`. |
| `record out of range - read command`, `record out of range - list command`, `record out of range - Check append command.` | The index is negative or exceeds the number of records. | Check `size`. A new record is added by `append`, not `write`. |
| `read: storage::read: cannot read directly from a declared (DEVICE/TEXTSOURCE) storage` | A declared source cannot be read at a given position. | Repeat `rread 0`. |
| `read: ... (result=34: Numerical result out of range)` | The `MEMORY` ring no longer holds this record. The same applies to `write: ...`. | Choose a newer index or a larger `RETMEMORY` in the schema. |
| `append: read-only storage`, `purge: ... (result=95: Operation not supported)` | A declared source is read-only. | Change the data at the producer or work on a separate store. |
| `system command error: ...` | The shell command failed. The number is the status of the `system(3)` function: exit code `1` is shown as `256`. | Run the command directly in a shell. |

---

## Usage examples

### Previewing an artifact

```
$ xtrdb
.storage temp
.open str1
.size
.list 10
.quit
```

### Reading a DUMP file without a descriptor

Dump files created by `DO DUMP` have no `.desc` file - the schema must be specified manually:

```
$ xtrdb
.open results_alarm_dump.tmp { INTEGER value }
.size
.list 6
.quit
```

A dump has no `.meta` file either, so the `meta` and `metaraw` commands have nothing to show for it, and `open` prints the [mismatched index warning](#a-meta-index-that-disagrees-with-the-data). This means the printed values are everything the file carries: a zero in a dump may be a genuine zero, a `NULL` field, or a record the engine did not have, and a transmission gap leaves no marker there at all. The dump contract is described in [Alerting implementation](../../query-execution/alerting-implementation.md#the-dump-contract-values-only-no-null-and-no-gaps).

### Batch script

```bash
xtrdb noprompt << 'EOF'
storage /var/retractor
open sensor_dump.tmp { INTEGER a FLOAT b }
list 20
quit
EOF
```

### Inspecting null metadata

```
.open str1
.meta
.metaraw
```
