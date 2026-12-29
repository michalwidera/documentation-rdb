# xqry

The `xqry` program communicates with a running `xretractor` process through Boost IPC. It reads current records, displays plans and schemas, attaches individual RQL statements, replaces a complete plan, and stops a selected instance. Several `xqry` processes can run at the same time, including against different servers.

## Running it

```text
$ xqry -h
xqry - data query tool.

Usage: xqry [option]

Allowed options:
  -s [ --select ] arg            show this stream
  -t [ --detail ] arg            show details of this stream
  -a [ --adhoc ] arg             adhoc query mode
  -q [ --reset ] arg             replace the whole plan of the target instance
                                 with this RQL file
  -m [ --elimitqry ] arg (=0)    limit of elements, 0 - no limit
  -n [ --null ]                  if null row appear - skip it in output
  -l [ --hello ]                 diagnostic - hello db world
  -k [ --kill ]                  kill xretractor server
  -d [ --dir ]                   list of queries
  -v [ --vars ]                  list plan variables (VAR) with their current
                                 values
  -H [ --horizon ]               show the time left to the time horizon of the
                                 plan and the stream that sets it
  -y [ --yaml ]                  yaml output format for --dir, --detail, --vars
                                 and --bus
  -j [ --jsonl ]                 versioned JSON Lines API output
  -i [ --idle-timeout ] arg (=0) JSONL idle timeout in ms; 0 disables
  -r [ --raw ]                   raw output mode (default)
  -g [ --graphite ]              graphite output mode
  -f [ --influxdb ]              influxDB output mode
  -p [ --gnuplot ] arg           x,y - gnuplot output mode
  -z [ --gnuplot-rtl ]           gnuplot output: newest samples on the right
                                 (right-to-left scroll)
  -o [ --gnuplot-ohlc ]          gnuplot output: row = open, high, low, close,
                                 then the samples of that candle
  -e [ --config ] arg            config file (TOML); overrides search
  -h [ --help ]                  produce help message
  -c [ --needctrlc ]             force ctl+c for stop this tool
  -w [ --wait-server ]           poll until xretractor server is available
                                 before executing command
  -x [ --server ] arg            target xretractor instance name (default:
                                 resolved from the bus)
  -b [ --bus ]                   list live xretractor instances and their
                                 streams
```

## Selecting an instance

An explicit `--server name` selects an instance without automatic routing:

```bash
xqry --server measurements --dir
xqry --server measurements --select temperature
xqry --server measurements --kill
```

Without this option, the client reads the bus in the current namespace: the default `xrdbbus_v7`, or `xrdbbus_v7_<namespace>` when `RDB_NAMESPACE` is set. When exactly one instance is live, it is selected automatically. With several instances, `--select` and `--detail` are routed to the owner of the named stream. Instance-wide commands (`--hello`, `--dir`, `--vars`, `--horizon`, `--kill`, and `--reset`) are ambiguous and require `--server`. The combined `--bus` listing described below does not change this routing.

Ad hoc routing examines sources in `FROM`, or the stream in `ON` for a `RULE`. They must all belong to one server. A `DECLARE` has no addressee, so with several instances it also requires `--server`. A misspelled name and a query crossing server boundaries are rejected before a command is sent.

## Listing instances: `--bus`

`xqry --bus` discovers accessible buses of the current version without requiring `RDB_NAMESPACE` and prints a separate `NAMESPACE:` section for each bus with at least one live instance. It behaves the same way when `RDB_NAMESPACE` is set: the listing covers all accessible namespaces, while other commands still use the current namespace. `(default)` denotes the bus without a namespace, and `(unnamed)` denotes a backward-compatible instance started without a name. Sections are ordered by bus name, with the default first; instances within a section are sorted by name.

The client reads the shared-memory registries without contacting servers. It omits segments with no live instances. Shared-memory permissions limit discovery to buses accessible to the current account.

```text
$ xqry --bus
NAMESPACE: (default)
SERVER | PID    | MODE | QUERY               | STREAMS
-------+--------+------+---------------------+--------
alpha  | 249247 | N    | .../plans/alpha.rql | srca
       |        |      |                     | dsta
MODE: N=normal, R=realtime, F=no-clock, U=until-eof, M=llimitqry, X=xqrywait, S=service

NAMESPACE: bus_probe
SERVER | PID    | MODE | QUERY | STREAMS
-------+--------+------+-------+--------
probe  | 249249 | N    | -     | -
MODE: N=normal, R=realtime, F=no-clock, U=until-eof, M=llimitqry, X=xqrywait, S=service
```

The table shortens paths for readability. `--bus --yaml` preserves the complete path and keeps one `servers` list. Each entry has a `namespace` field: `null` means the default bus, and a named namespace is a quoted string.

```yaml
---
apiVersion: xqry/v1
servers:
  - name: alpha
    namespace: null
    pid: 249247
    modes: N
    query: "/home/user/plans/alpha.rql"
    streams:
      - srca
      - dsta
  - name: probe
    namespace: "bus_probe"
    pid: 249249
    modes: N
    streams: []
```

When no accessible bus has a live instance, table output on `stdout` is empty and YAML contains `servers: []`. The `xqry: no live xretractor instance` message goes to `stderr`.

## Stream list and details

`--dir` prints an aligned table:

```text
$ xqry --server alpha --dir
name  | duration | size | count | location      | cap
------+----------+------+-------+---------------+----
core0 | 1/10     | -1   | 0     | datafile2.dat | 4
str1  | 1/30     | 0    | 0     |               | 0
```

`duration` is the stream's exact interval, `size` the amount of stored data, `count` the record count, `location` the source file, and `cap` the history capacity computed by the compiler. A declared source has `size` equal to `-1`.

`--detail stream` shows the original query and its fields. The `--yaml` modifier switches `--dir`, `--detail`, `--vars`, and `--bus` to an `apiVersion: xqry/v1` document; it is not a command on its own. An unknown stream exits with code `2`.

Command responses are matched to the client's specific request. The `ipc.client_response_max_fails` time budget covers sending the command and receiving its response; a command queue that is full or locked by a stopped process causes a refusal when that deadline expires. A response abandoned by a killed client can be reclaimed without blocking later clients.

Waiting for command-queue space uses nonblocking send attempts and the shared deadline measured by a monotonic clock. A temporarily full queue can therefore accept the command if space becomes available before the deadline; it is not refused immediately. `ut_ipcClient` guards both outcomes.

A stopped server (`Ctrl+Z`, `SIGSTOP`, a debugger) may be holding the command queue mutex. One send attempt waits for it for at most 200 ms, and the client retries until the shared deadline, 3 s by default; the last attempt can exceed the deadline by those 200 ms. The command then ends as it does when the server does not respond, for example `xqry --dir` with exit code `110`, and the client log contains `command queue '...' stayed locked by a stopped process until the deadline`. If another client holds the mutex, the server recreates the queue and the retried attempt reaches the new one.

During `--select`, a locked response queue means the same to the client as an empty one, so the ordinary silence limit decides when reception ends. Releases up to and including 0.1.17 wait for both mutexes without a limit: `xqry` hangs until the server is resumed or killed. See [IPC queue mutex timeout](../production-builds-and-research-variants.md#ipc-queue-mutex-timeout) for changing the 200 ms limit.

Response matching includes the client's PID, process start stamp, and request number. The client sends its stamp in `db.start`; the server reads it itself only for older clients that do not supply a nonzero value. Restricting visibility of the client's process entry, for example with `hidepid`, therefore does not change the response owner for a new client. Concurrent requests from several threads in one process retain their own responses: receiving one does not free a response for another request that is still pending. Coverage is provided by `ut_ipcResponses` and `ut_ipcServer`.

A custom IPC client must not send INFO-format directives such as a `#include` line. The server rejects a message containing a line that starts with `#` after optional whitespace before the parser can read the referenced file; it neither executes the command nor sends a response. A `#` inside a value, such as the interleave operator in an ad hoc query, remains allowed.

## Plan variables: `--vars`

`xqry --server measurements --vars` (short `-v`) lists `VAR` variables in declaration order:

```text
name  | type     | value
------+----------+------
COUNT | INTEGER  | 42
GAIN  | FLOAT    | 0.5
RATIO | RATIONAL | 1/3
```

`type` is the declared type; `value` is the value committed at the end of the last slot, with NULL printed as `null`. Reads occur between slots and return a consistent snapshot of all variables. Before the first slot, these are the declaration values. `LET` constants are not listed.

With `--yaml`, the response is:

```yaml
---
apiVersion: xqry/v1
variables:
  - name: COUNT
    type: INTEGER
    value: 42
  - name: GAIN
    type: FLOAT
    value: 0.5
  - name: RATIO
    type: RATIONAL
    value: 1/3
```

A plan without VAR prints only the table header and separator; an idle instance prints `no active plan`. Both exit with 0 and both return `variables: []` in YAML. No running server remains an IPC error. With several instances, supply `--server` because the command addresses a whole plan. `--vars --jsonl` is refused with code `22`.

This command only reads; `xqry` has no direct variable assignment. Updates are requested by a `DO SET` rule, including one attached ad hoc. An accepted `--reset` restores declaration values. See [VAR and DO SET](../../query-language-construction/var-command.md) for details. Coverage: `it_var_xqry-run`.

## Plan horizon: `--horizon`

`xqry --server measurements --horizon` (short form `-H`) queries the [timeline horizon](../../query-execution/query-tree-traversal-algorithm.md#timeline-horizon). The report gives `remaining` in whole seconds, with days, hours, and minutes where needed. `horizon` and `time` are the limit and current logical time in seconds, and `stream` gives the fastest stream's name and interval. At the `--xqrywait` startup gate before the timeline is built, the report gives time `0`. An idle instance returns `no active plan` with code `0`.

Use `--server` when several instances are running. The report is plain text. Combining it with `--jsonl` exits with code `22`.

## Receiving data

| Option | Meaning |
| --- | --- |
| `-s` / `--select stream` | Subscribes to current records of the stream. |
| `-m` / `--elimitqry N` | Stops after receiving N records, unless the server ends the stream earlier; `0` means no limit. With a positive limit, a keypress does not interrupt reception, even without `--needctrlc`. |
| `-n` / `--null` | In raw format, suppresses printing records in which all values are `NULL`; these records still consume the `--elimitqry` budget. |
| `-c` / `--needctrlc` | Requires Ctrl+C instead of stopping on any keypress. |

Each subscription receives its own response queue, either newly created or drained from the server pool. When the server stops or replaces its plan, it attempts to send an end marker, then removes the queue name even if sending fails. A full queue may reject the marker; a queue lock abandoned after a client's death or held by a stopped client also does not stop cleanup. Receiving the marker ends reception; a missing marker, including after a sudden failure, is detected by the `timing.query_no_data_timeout_ms` timeout. `ut_ipcServer` guards the final send and cleanup.

See [Runtime errors](../../query-execution/runtime-errors.md) for queue overflow and abandonment, memory limits, rename failures, system responses, and corrective actions.

### Subscribing at a plan epoch boundary

A subscription belongs to one plan epoch. If the server closes that epoch between reading the stream parameters and registering the client, for example during `--reset` or instance shutdown, it refuses registration and removes the prepared response queue. It does not carry a late subscription into the new plan, even if that plan contains a stream with the same name.

If the stream still exists after the plan swap, in presentation formats `xqry` reports that the `show` command was refused and records the reason in the client log, for example `plan epoch ended while subscribing to stream 'dst'; repeat the command`. For presentation formats, the result is `clientQueueMissing`, and the exit code corresponds to `ENOSR` (`no_stream_resources`). In `--jsonl` mode, the client emits an `error` event with code `client_queue_missing` and the reason in the `message` field. If the stream is absent from the new plan, the missing-stream diagnostic takes precedence.

The client does not retry the subscription automatically. Once the plan swap has finished, run `xqry --select stream` again, checking that the stream name and schema in the new plan match your expectations.

Refusal at the epoch boundary and successful resubscription are covered by the `it_subscribe_epoch_race-run` integration test.

### Reception or rendering failure

An exception in the receive/render loop for presentation formats ends the subscription with a client error, even if some records have already been printed. The client stops reception, waits for the receiving thread to finish, and returns `renderFailed`. Standard error shows `select loop failed in the client; reason in the client log`, while the client log contains the stream name and the cause of the exception. The exit code corresponds to `EINTR` (`interrupted`). Records received before the failure are a partial result and do not indicate successful completion of the subscription. In releases up to and including 0.1.17, an exception in the receiving thread after some records had arrived ended `xqry` with exit code `0`.

Diagnostics and the exit code for this path are covered by the `it_select_loop_failure-run` integration test.

### Presentation formats

| Option | Format |
| --- | --- |
| `-r` / `--raw` | Undecorated text, used by default. |
| `-g` / `--graphite` | Graphite-compatible rows. [Graphite output](#graphite-output) describes how values are written. |
| `-f` / `--influxdb` | InfluxDB line protocol. [InfluxDB output](#influxdb-output) describes how values are written. |
| `-p` / `--gnuplot x,y` or `x,ymin,ymax` | Data and commands for feeding gnuplot directly. `x` is the number of samples in the window. The Y axis spans 0 to `y`, or `ymin` to `ymax`. `x > 0` and `ymin < ymax` are required. |
| `-z` / `--gnuplot-rtl` | A gnuplot modifier that puts the newest samples on the right. |
| `-o` / `--gnuplot-ohlc` | A gnuplot modifier that draws a candlestick chart: the record is open, high, low, close, followed by that candle's samples. |

Only one format may be selected. `--gnuplot-rtl` and `-o` / `--gnuplot-ohlc` require `--gnuplot` and can be combined. In `--gnuplot-ohlc` mode the first `-p` parameter counts samples, not candles; the record layout and the drawing rules are described in the [Candlestick Chart (OHLC)](../../usage-examples/candlestick-chart-ohlc.md) example. Raw format sends all array-field elements and preserves the `NULL` map per element.

In OHLC output, records without valid candle values do not produce candles, but may still produce a sample line. If the current window has no valid candles, `xqry` sends only the sample series; if it has no valid samples, only the candle series. A window with no valid points sends no empty `plot` command to gnuplot.

### Graphite output

`--graphite` prints a separate row for each value: `stream.field value time`, with the reception time in seconds. Array elements are named `field.0`, `field.1`, and so on.

```text
r.avg 1.5 1798072543
```

Graphite accepts only numbers. `RATIONAL` is therefore printed as the quotient, for example `3/2` as `1.5`, while `NULL`, NaN, infinity, and a string that is not a number produce no row.

Releases up to and including 0.1.16 print `RATIONAL` as `3/2`, and NaN, infinity, and strings unchanged. Graphite does not accept rows with a fraction, NaN, or such a string.

### InfluxDB output

`--influxdb` prints one [line protocol](https://docs.influxdata.com/influxdb/v1/write_protocols/line_protocol_reference/) line per record: the stream name, the fields, and the reception time in nanoseconds. Array elements have the keys `field_0`, `field_1`, and so on.

```text
measurement state="inlet, left",temp=21.5,mean=1.5 1798069549445447297
```

| Value | Output |
| --- | --- |
| `STRING` | In double quotes. `"` and `\` are preceded by `\`, and a newline becomes the two characters `\n`. |
| `BYTE`, `INTEGER`, `UINT`, `FLOAT`, `DOUBLE` | A number without the `i` suffix, so the database takes it as a float. |
| `RATIONAL` | The quotient, for example `3/2` as `1.5`. The `--raw` format shows the exact fraction. |
| `NULL`, NaN, and infinity | The field is omitted, because the format cannot represent it. A record without any field produces no line. |

Releases up to and including 0.1.16 do not produce valid line protocol for strings, `RATIONAL`, NaN, and infinity: they print them as `x,y`, `3/2`, `-nan`, and `-inf`.

## Ad hoc commands

`--adhoc` attaches exactly one `SELECT`, `DECLARE`, or `RULE` to the active plan:

```bash
xqry --server measurements --adhoc \
  "SELECT AVG(value : 10) STREAM avg10 FROM sensor"
```

Compiler directives and several statements in one request are rejected. Logical origin, source declarations, rules, and resource claims are described in [Ad Hoc Queries](../../query-execution/ad-hoc-queries.md).

## Replacing the complete plan: `--reset`

`--reset file.rql` sends the file contents and replaces the complete plan of the selected instance. This differs from ad hoc attachment: a complete set may contain several statements, rules, and the `STORAGE`, `SUBSTRAT`, `ROTATION`, and `DEFAULT VOLATILE` directives.

```bash
xqry --server service --reset plan.rql
```

Before changing the active model, the server parses and compiles the set, checks that [no result goes to a file of another stream, a source, or the counter](../../query-language-construction/select-command/file-clause.md#one-file-one-owner), checks retained `.desc` files (always for `DECLARE` sources, and under `ROTATION` for `SELECT` outputs and substrates), checks the existence, kind and read permission of `DECLARE` sources, checks retained storage compatibility and whether disk output files can be opened, and reserves its stream names, storage files, and rotation counter. File validation does not create them; a refusal, such as `descriptor parse failed` with the file path and error location or `cannot open output file`, neither stops the old plan nor changes the service startup file. An accepted plan becomes active at the end of the current slot, the server attempts to end old subscriptions with a marker under the rules described in the receiving-data section, and artifacts from the previous epoch are cleaned up according to startup and rotation rules. An empty file switches the server to idle state.

The file check is preliminary: a path may change between the `OK` response to `--reset` and the actual storage open. A late open failure during the plan swap is not currently returned to the client as a refusal and may stop the server; `OK` does not guarantee that this later operation will succeed.

If the target is a service instance, the server also attempts to write the accepted text to its startup file. A failed write is logged and does not stop the new plan, but a restart may restore the previous contents. The `OK` response does not guarantee plan durability; see the [service and plan replacement contract](xretractor.md#service-and-plan-replacement).

### Plan acceptance not confirmed

The server responds to `--reset` only after checking the whole plan. The client waits for that response for at most `ipc.client_response_max_fails` times 10 ms, 3 s by default. If none arrives, it exits with code `71` and this message:

```
xqry: plan reload not confirmed at reset-commit: server not found; the server may still have accepted the plan, check it with 'xqry -d'
```

This is not a refusal: the server may have accepted the plan after that time ran out. Before repeating the command, use `xqry -d` to see whether the streams of the old or the new plan are running. If checking a plan takes longer, for example on a slow machine, increase `ipc.client_response_max_fails` in the client configuration.

A `plan reload not confirmed` message with the `reset-begin` or `reset-chunk` stage means that the plan did not reach the server in full. Such a command does not change the running plan.

Releases up to and including 0.1.17 report a missing response as a refusal with an empty reason: `plan reload refused at reset-commit:`.

### The `DO SYSTEM` rule does not pass through this channel

A plan carrying a `DO SYSTEM` rule is refused as a **whole**, naming the rule and the reason:

```
$ xqry --reset with-system-rule.rql --server service
xqry: plan reload refused at reset-commit: Rejected: rule 'evil' on stream 'alpha' uses DO SYSTEM; ...
```

The reason is the same one that makes the ad-hoc channel refuse it: `DO SYSTEM` runs an arbitrary shell command under the instance's account, and the IPC channel carries no authorship, so it does not make the sender of a reset the operator of the service. Such a rule may only be asked for in the plan file the instance starts from. The refusal covers the whole set rather than the single rule, because accepted contents are written to the service's startup file, whose start-up passes no such check - a rule cut out in flight would come back armed after the next restart.

An operator who deliberately hands this channel over sets `service.unrestricted = true` in the TOML configuration (→ [xretractor](xretractor.md#configuration-file-toml)). The instance then leaves a warning in the log at every start, and the ad-hoc channel stays closed regardless of that value.

## JSON Lines for applications

`--jsonl` exposes versioned machine-readable output for `--hello`, `--dir`, `--detail`, and `--select`. It requires an unambiguous server; applications should always specify it.

```bash
xqry --server laboratory --jsonl --hello
xqry --server laboratory --jsonl --dir
xqry --server laboratory --jsonl --detail temperature
xqry --server laboratory --jsonl --select temperature --elimitqry 10
```

Each stdout line is a complete JSON object with `version: 1` and an `event` field. Supported events are `pong`, `streams`, `schema`, `record`, `end`, and `error`. Diagnostics go to `stderr`. `--idle-timeout N` specifies in milliseconds how long a subscription may wait without a record; zero disables the limit. Without a limit, the client does not detect that the server dropped it or died abruptly, and keeps waiting.

Mutating commands, `--bus`, YAML, other output formats, `--null`, and `--wait-server` cannot be combined with JSONL. The complete contract and ready-made Python and C++ clients are described in [Stream Monitoring API](../stream-monitoring-api.md).

## One command at a time

`--select`, `--detail`, `--adhoc`, `--reset`, `--dir`, `--vars`, `--horizon`, `--bus`, and `--hello` are distinct commands; passing several at once exits with code `22`.

Use `--kill` alone, or with `--select -m N` to stop the server after receiving `N` records. With another command, with `--select` without a positive `-m`, or with `-m N` alone, the client refuses with code `22` and sends nothing to the server. To run another command and stop the server, call `xqry` twice.

In releases up to and including 0.1.16, `--kill` with another command executes only one of the two. For example, `--kill --adhoc` stops the server without attaching the query and returns code `0`.

## Waiting for a server

`--wait-server` polls IPC availability according to `timing.server_startup_wait_s` and `timing.server_startup_poll_ms`. With an explicit name, it waits for that instance. Without a name it repeats routing: historically it waits for an unnamed instance, but after one named instance appears, it selects that instance automatically. Ambiguity with several servers is reported immediately. `--bus` needs no server and ignores waiting.

Readiness requires openable IPC objects and a live instance on the bus. If the bus is unavailable, the held IPC identity lock is checked instead. Objects left behind after a crash alone do not mean the server is ready.

Typical test pattern:

```bash
xretractor query.rql --name test --llimitqry 100 --noanykey --xqrywait &
xqry --server test --wait-server --select stream --elimitqry 10
```

## Exit codes

A script should distinguish causes by exit code and read the details from `stderr`. The values are those of Linux; the same error name can have a different number on another system.

| Code | Value | When it occurs |
| --- | --- | --- |
| - | `0` | The command completed. This includes `--bus` with no instance, `--dir`, `--vars`, and `--horizon` for an instance without a plan, and `--select -m N --kill` when the records arrived and the server has already finished. |
| `EPERM` | `1` | No command was given (`no argument.`). In `--jsonl` mode, every `error` event ends with this code. |
| `ENOENT` | `2` | Unknown stream, an instance without a plan for `--select` or `--detail`, an `--adhoc` refusal, or a missing `--reset` file (`cannot open plan file: ...`). |
| `EINTR` | `4` | Client-side failure: an unknown option or a rejected IPC object (`Std: ...`), invalid configuration, or a receive/render exception. |
| `ECHILD` | `10` | No server with that name (`IPC: No such file or directory`), or it did not appear within the `--wait-server` time (`server not available after ... seconds`). |
| `EINVAL` | `22` | Argument refusal, ambiguous instance selection, or an invalid `RDB_NAMESPACE`. |
| `ENOMSG` | `42` | `no data in stream`: the subscription ended without a single record. |
| `ENOSR` | `63` | `server did not create the client response queue`: the server refused the subscription or did not create the queue. |
| `EPROTO` | `71` | A `--reset` refusal (`plan reload refused at ...`), plan acceptance [not confirmed](#plan-acceptance-not-confirmed) (`plan reload not confirmed at ...`), or no valid response to `--hello`. |
| `ECONNABORTED` | `103` | `server dropped this client: it did not keep up with the stream`: the server is running but dropped a receiver that was too slow or stopped. |
| `ETIMEDOUT` | `110` | The server did not respond in time, also to `--kill`, or it is running but the stream went silent. The message gives the cause. |
| `ECANCELED` | `125` | `server is shutting down`: the command coincided with instance shutdown. |

The three causes of silence (no server, a dropped client, and a silent stream) are distinguished only after the client has received at least one record. If it received none, the result is `ENOMSG`. [Runtime errors](../../query-execution/runtime-errors.md#xqry-client-errors-and-jsonl-events) lists the causes and corrective actions for each verdict.

### Exit code after `--kill`

Code `0` means that the server accepted the command and is shutting down. Code `110` means only that there was no confirmation: the server may be hung, killed, or already shutting down. A hung server carries out the pending command once it resumes, so check whether the process is still running before you start it again. If the server was already gone when you ran the command, the code is `10`.

`--select -m N --kill` also returns `0` when the server finished after delivering the records. After `SIGKILL` the server's IPC objects remain, so the client waits for a response and returns `110`.

In releases up to and including 0.1.16, `--kill` returns `0` even without a response and prints only `server not found` to `stderr`. There, `--select -m N --kill` exits with code `4` when the server finished after delivering the records.

### Argument refusals

The client checks its arguments before sending anything to the server. All refusals below exit with `EINVAL` (`22`). Messages marked "stdout" go to standard output, the others to `stderr`.

| Message | Correction |
| --- | --- |
| `Only one output format could be selected.` (stdout) | Keep one of `--raw`, `--graphite`, `--influxdb`, `--gnuplot`, `--jsonl`. |
| `gnuplot mode need {x,y} or {x,ymin,ymax} parameters.` | Give two or three integers separated by commas or colons, for example `-p 200,10`. |
| `gnuplot mode need x > 0.` (stdout) | The number of samples in the window must be positive. |
| `gnuplot mode need ymin < ymax.` (stdout) | Swap the Y axis limits. In the `x,y` form the lower limit is zero, so `y` must be positive. |
| `--gnuplot-rtl requires --gnuplot/-p mode.`, `--gnuplot-ohlc requires --gnuplot/-p mode.` | The modifier works only with `--gnuplot`; add `-p`. |
| `only one command at a time (...)` | Split the commands into separate invocations. Watch out for single-dash options: `-yaml` means `-y -a ml`, which is an ad hoc query. |
| `--kill works alone or with --select and --elimitqry` | Run the other command in a separate call, then `--kill`. With `--select`, add `-m N`. |
| `--yaml/-y requires --dir/-d, --detail/-t, --vars/-v or --bus/-b` | `--yaml` only changes the format and needs one of these commands. |
| `--jsonl requires a command` | Add `--hello`, `--dir`, `--detail`, or `--select`. |
| `--jsonl supports --hello, --dir, --detail or --select with nonnegative limits` | Remove the command or option that JSONL does not support, or the negative limit. |
| `--idle-timeout applies only to --jsonl` | Add `--jsonl`; in the other formats, `timing.query_no_data_timeout_ms` sets the silence limit. |
| `... live instances (...); use --server <name>` | Several instances are running and the command selects none. Choose a name from the list in the message. |

## Version information

The information below the help list contains the branch name, commit hash, compiler version, build time and type, and the log path. The format is described in [xretractor - Version Information](xretractor.md#version-information).
