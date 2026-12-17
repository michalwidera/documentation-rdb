# Configuration Directives

Four configuration directives are available:

* STORAGE
* SUBSTRAT
* ROTATION
* DEFAULT VOLATILE

`STORAGE`, `SUBSTRAT`, and `ROTATION` each take a nonempty string in single quotes. The parser rejects `''`. `DEFAULT VOLATILE` takes no argument. You can write directive keywords in uppercase or lowercase, for example `STORAGE` or `storage`. Here are the three directives with arguments.

```rql
STORAGE 'temp_folder'
SUBSTRAT 'memory'
ROTATION 'rotation_counter.txt'
```

![Configuration directive syntax diagram](../assets/railroad-dyrektywy.svg)

_Fig. 11. Configuration directive syntax diagram_

The railroad diagram in Fig. 11 was generated from the `compiler_option` and `default_statement` rules in the system's ANTLR4 grammar (`RQL.g4`). The three upper branches (the `compiler_option` rule) have an identical structure: one of the keywords STORAGE, SUBSTRAT, or ROTATION (rounded green boxes), followed by a value enclosed in single quotes - arbitrary text (a directory path for STORAGE, a counter-file name for ROTATION), or the name of one of the predefined storage profiles (for SUBSTRAT). The bottom branch (the `default_statement` rule) is the keyword pair DEFAULT VOLATILE with no value.

## RQL source and plan identifiers

Write all directives **without a leading colon** in a `.rql` file. Examples are `STORAGE 'temp_folder'`, `SUBSTRAT 'memory'`, `ROTATION 'rotation_counter.txt'`, and `DEFAULT VOLATILE`. An initial colon as in `:STORAGE 'temp_folder'` causes a syntax error (`extraneous input ':' expecting {SELECT, DECLARE, STORAGE, ROTATION, SUBSTRAT, RULE, DEFAULT, LET, VAR}`). On Linux, `xretractor -c` exits with `EPROTO` (`71`).

When building the internal plan `qTree`, `RQLParser` prefixes the uppercase identifier with a colon and appends a trailing slash to the `STORAGE` path if needed. The text listing (`xretractor -c`) and the table (`-c --csv`) therefore show the three directives above and `DEFAULT VOLATILE` in this form.

```rasm
:DEFAULT	VOLATILE
:STORAGE	temp_folder/
:SUBSTRAT	memory
:ROTATION	rotation_counter.txt
```

The DOT dependency graph (`xretractor -c -d`) omits directive nodes.

The grammar (`RQL.g4`) allows `STORAGE`, `SUBSTRAT`, and `ROTATION` anywhere in the file. Placing them in the header makes them easier to find. `DEFAULT VOLATILE` may appear at most once and must precede all `DECLARE`, `SELECT`, and `RULE` statements. Other directives and `LET` and `VAR` declarations can appear on either side of it.

## What the directives do

`STORAGE` selects the output directory. At startup and on plan replacement, `xretractor` falls back to `storage.dir` in the [TOML configuration](../appendices/command-line-options/xretractor.md#configuration-file-toml), then to the process's working directory. Compile-only mode (`-c`) leaves the TOML setting out of the listing. An explicit `STORAGE` directive overrides `storage.dir` and, in Python, the `storage_dir` argument to `Engine`. If the TOML file specifies `storage.dir`, `xretractor` still checks that the directory exists and is writable when loading the configuration, even with `-c` or an explicit `STORAGE` directive.

Substrates are queries and their effects that arise from the compiler decomposing system commands based on time-series algebra expressions. These are queries visible in the query execution plan but not specified directly in the .rql file. They arise from the implementation of the query-execution-plan construction process.

Without `DEFAULT VOLATILE` or explicit `SUBSTRAT`, such queries materialize data on disk in `DEFAULT` storage. Without retention their files grow without bound; the TOML key `storage.default_retention` can also limit substrate history. Keeping intermediate results on disk can be useful during software development, while `SUBSTRAT 'memory'` keeps only the history needed by the plan in a bounded RAM buffer.

`SUBSTRAT` accepts the writable storage profiles `memory`, `default`, `direct`, `posix`, `posixshd`, and `generic`, regardless of case. The parser rejects any other value, including `''` and the read-only source names `device`, `binfile`, `textfile`, and the former `textsource`, with `is not a storage profile` or `requires a non-empty value`. See [Storage Types](select-command/storage-types.md) for the C++ classes, retention, and shadow support.

`ROTATION` changes what happens to files at shutdown. By default the system leaves recorded data in place at shutdown and removes artifact and substrate files on the next run. With `ROTATION` it keeps a counter in the specified file, increments it on each startup, and renames artifact and substrate files at shutdown by appending `.old` and the counter value. See [Rotation](../data-processing-system-architecture/data-storage-format/rotation.md).

## DEFAULT VOLATILE

```rql
DEFAULT VOLATILE
```

This directive (the `default_statement` rule) selects default in-memory storage for both named `SELECT` results and compiler-generated substrates. It may appear once in the header, before `DECLARE`, `SELECT`, and `RULE`. Explicit `SUBSTRAT` takes precedence for substrates regardless of the order of the two directives in the header. `PERSISTENT` or explicit `STORAGE` on a `SELECT` overrides the default for its result. `DECLARE` sources remain unchanged. For examples and the complete rules, see [VOLATILE and PERSISTENT](select-command/volatile-clause.md).
