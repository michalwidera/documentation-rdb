# FILE Clause

The `FILE 'name'` clause in the `SELECT` command names the result file. Without it, the file is named after the stream. A relative path starts at the directory given by the [`STORAGE`](../configuration-directives.md#what-the-directives-do) directive, and an absolute path is used as written. The clause does not rename the descriptor, which is always `<stream>.desc` in the `STORAGE` directory.

> **⚠️ Warning**
>
> The result file belongs to the engine. Without the `ROTATION` directive, starting the plan deletes it as a leftover of the previous run; with `ROTATION`, the file goes to an `.old<N>` archive. Do not point `FILE` at a file you want to keep: if nothing else in the plan uses it, the engine cannot tell that it is not one of its own results.

## One file, one owner

The engine refuses a plan in which a result file also belongs to:

- another stream, for example when two `SELECT` commands have the same `FILE`, or `FILE` gives the name of another stream;
- a `DECLARE` source, including when the stream name alone matches it, without a `FILE` clause;
- the counter of the `ROTATION` directive.

In this plan, both results go to `temp/result`:

```rql
STORAGE 'temp'
DECLARE v INTEGER STREAM src, 1/50 TEXTFILE 'samples.txt'

SELECT src[0]   STREAM raw   FROM src FILE 'result'
SELECT src[0]*2 STREAM twice FROM src FILE 'result'
```

```
xretractor: stream 'twice': file 'temp/result' is in use by stream 'raw'
```

To fix the plan, give the result another name in `FILE` or rename the stream.

The same check applies to startup, plan delivery to a service, `xqry --reset`, ad hoc queries, and `Engine.compile()` in Python. It takes place before any file changes, and a running server keeps its current plan. Startup exits with `EPROTO` (`71` on Linux). `xretractor -c` does not check files, so it accepts such a plan.

> **⚠️ Warning**
>
> Releases up to and including 0.1.16 do not have this check. In 0.1.16, a plan whose result points at a source file destroys that source: without `ROTATION` it deletes the file at startup, and with `ROTATION` it overwrites the end of the file with results and renames it to `.old<N>`. Before running a plan on these releases, check for repeated file names yourself.

## What counts as the same file

- **The whole family of result files:** data, `.shadow`, `.meta`, `.meta.shadow`, the `<stream>.desc` descriptor, and the retention segments `<name>_segment_<N>`. This is why streams `a` and `a_segment_0` cannot appear in one plan, even without `RETENTION`.
- **Names that differ only in letter case**, such as streams `raw` and `Raw`. On some file systems, including the macOS default, they are one file, and whether a plan is valid must not depend on the computer.
- **Different spellings of one path**, such as `result` and `sub/../result`, and a source given through a symbolic link.
- **In-memory results** (`VOLATILE`, `STORAGE MEMORY`) follow the same rule as results on disk.

The check does not restrict reading. Two declarations can read one source, and an ad hoc query can declare as its source a file that the running plan is writing.
