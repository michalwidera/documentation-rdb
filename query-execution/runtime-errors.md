# Runtime errors

This chapter describes diagnostics for starting and executing a plan, accessing data and storage, running rules, and communication between `xretractor`, `xqry`, and `xtrdb`. It also covers draining and reusing response queues. RQL authoring errors belong to the separate [Syntax and compilation errors](../query-language-construction/syntax-and-compilation-errors.md) chapter. Successful compilation does not confirm that sources, disk space, shared memory, or the permissions needed during execution are available.

The tables quote characteristic diagnostic fragments. Names, PIDs, sizes, and system causes are filled in at run time. The same client symptom, such as a timeout, can have several causes; identifying it also requires the server log.

## Establishing the effect of an error

Keep the full diagnostic, exit code, instance name, plan, and output of `xretractor --build-info`. Check the instance and client logs for the same period. Outside service mode, logs are created in the process temporary directory; the program reports the effective location. For a systemd unit, also check its journal, for example `journalctl -u xretractor.service`.

| Situation | System response | Next action |
| --- | --- | --- |
| Plan refused before startup, for example an incompatible retained descriptor | `EPROTO` (`71` on Linux). In a systemd unit, startup refusal clears the service plan file. | Correct the plan or its retained files, then deliver it again. |
| Environment failure, such as a missing source or storage I/O error | Usually `EIO` (`5` on Linux); during execution, `FATAL (environment):` or `Engine error (IOError)`. The service plan file is preserved. | Repair access, capacity, or the storage device before restarting. |
| An engine error returned within a slot, other than I/O | `FATAL:` and `Engine error (...)`; the process exits with code `1`, and the unit attempts to clear its plan file. This also applies to a returned `EvalError`. | Keep the cause and a minimal example; check the types and restrictions described below. |
| A Boost.Interprocess exception escaping the execution loop | `IPC::interprocess exception`, exit code `ECHILD`. | Check the preceding IPC diagnostic, resources, and version compatibility. |
| An unexpected standard exception in the execution loop | `IPC Fail.` and its cause; exit code `EINTR`, with the unit plan-clearing path. | The prefix alone does not establish a transport failure; lack of memory is one possible cause. Keep the full diagnostic. |
| Reset, ad hoc, or subscription refusal before acceptance | The error returns to the client; the existing plan may continue running. | Remove the cause and deliberately retry the command. |
| A handled warning or local error, such as one client's damaged queue or a failed `SYSTEM` command | The response depends on the operation; ERROR level alone does not mean process termination. | Use the corresponding section to establish whether a record, subscription, write, or the entire execution was lost. |

In the standard Release configuration, `SPDLOG_WARN` macros are compiled out, while ERROR and CRITICAL remain. This affects warnings about source data, RT settings, and the queue pool, among others. Some RT diagnostics are printed directly to stdout in Release too. Absence of a warning in the log does not confirm valid data or met deadlines. See [Plan refusal versus environment failure](../appendices/command-line-options/xretractor.md#plan-refusal-and-environment-failure) for the service policy.

After SIGABRT or an OOM kill, the process does not perform ordinary cleanup. The current systemd unit runs `xretractor-stop-post`, which attempts to clear the plan and reports `cleared plan after ...` or `cannot clear plan after ...`. This protection requires the installed unit and helper. Check the unit journal, memory limits, and the abort cause; restarting alone does not remove the cause. This policy does not clear an operator's plan file when running outside the unit.

## Configuration, locks, and instance collisions

| Diagnostic or symptom | Cause and response | Remedy and prevention |
| --- | --- | --- |
| `Configuration error:` with a TOML file or key name | Unavailable or malformed configuration, an invalid directory, or a disallowed setting; the program refuses to run. | Check every loaded configuration layer and access as the service account. Correct the indicated key; do not rely solely on the configuration of the user launching the client. |
| `Invalid config ... Using default ...` | Some numeric settings are replaced with defaults; this warning is not a general policy of accepting malformed TOML. | Set a valid value explicitly. Invalid `storage.default_retention` leaves streams without that default retention; invalid `sources.timeout_s` refuses startup. |
| `cannot acquire lock`, `IPC identity lock ... is held`, `is already running` | Another instance holds a lock or a live bus entry has the same identity; the new process does not take over its resources. | Use a different name and disjoint resources, or stop the owner normally. Changing `TMPDIR` or the lock directory does not separate the same explicit IPC identity. |
| `Stream ... is already served`, `Storage file ... is already written`, `Rotation counter file ... is already used` | The plan conflicts with another instance's resources; startup, delivery, or plan replacement is refused. | Separate stream names, writable files, and the rotation counter. A different process name alone is insufficient. |
| `cannot register on the xrdbbus bus: ...` | The plan or instance does not fit the bus registry: `plan has ... streams, the bus slot holds 148`, `stream name is longer than 207 characters`, `counter file path is longer than 255 characters`, or `all 32 bus slots are held by live instances`. Startup exits with `EBUSY` (`16`). An ad hoc query gets `Rejected: cannot register adhoc streams on the xrdbbus bus: ...`, and the running plan does not change. | Split the plan between instances (declarations count toward the limit too), shorten the name or path, or stop an unneeded instance listed by `xqry --bus`. `xretractor -c` does not register the plan, so it may not report these limits. |
| Lock-file verification refusal: type, owner, links, or a system error | Exclusive ownership cannot be confirmed safely. | Check the owner and lock directory; use a regular file meeting the requirements. Do not remove a running process's lock. |
| `CRITICAL ERROR: Lost service lock!` | The instance lost the checked lock and ends execution. | Check file removal or replacement by administrators and cleanup tools; preserve the lock's identity throughout the process lifetime. |

An empty service plan and a `no active plan` response are valid idle states. A plan containing only directives can instead reach execution and report `plan holds no streams - only directives`; add an actual stream. See [Multiple instances and the bus](../data-processing-system-architecture/multiple-instances-and-bus.md) for naming and locking rules.

## Plan time horizon

The `time horizon of the plan reached` diagnostic gives the next slot, limit, and stream with the shortest interval. In `stop` mode the engine exits with code `1`. In `restart` mode, watch for new epoch log entries and renew subscriptions. The messages `the plan intervals have no common time base` or `more than int64 steps of the common time base` require a change to the set of intervals. Use `xretractor -c --horizon plan.rql` to check in advance. [Timeline horizon](query-tree-traversal-algorithm.md#timeline-horizon).

| Message | Cause and effect | What to do |
| --- | --- | --- |
| `restart at the time horizon refused: ...` | In `restart` mode the engine checks the plan again before a new epoch, and this time refused it, for example because a source disappeared. The process exits with code `1`, and the systemd unit clears its plan file. | Remove the cause given after the colon and deliver the plan again. |
| `time line: the current slot ... s is already past the time horizon ... s of the new interval set (fastest interval ... s)` | An interval added ad hoc moved the horizon to before the engine's current time. The process exits with code `1`. Usually the ad hoc command itself is refused earlier (`Rejected: the time horizon of the plan with this query is ...`), and the plan keeps running. | Choose a longer interval, or start a new epoch with the whole plan through `--reset`. |

## Sources, storage directory, and descriptors

| Diagnostic fragment | Scenario and effect | Recommended action |
| --- | --- | --- |
| `source file does not exist`, `cannot inspect source`, `cannot read source`, `cannot open TEXTFILE source` | A file disappeared, is not mounted, or is inaccessible to the process account. Pre-start checking reports an environment failure and leaves previous results untouched. | Prepare sources before startup; check the path and directory traversal permissions as the service account. `-c` alone does not check input availability. |
| Source-kind mismatch for `BINFILE`, `TEXTFILE`, or `DEVICE` | Regular files, FIFOs, and character devices are not interchangeable. The plan or the object actually opened is rejected. | Use `BINFILE` or `TEXTFILE` for a file and `DEVICE` for a FIFO or character device. Control the object type created by the producer. |
| `storage: directory ... does not exist`, `is not a directory` | The `STORAGE` directory is missing or the path denotes a different object; this is a plan refusal, including for MEMORY streams. | Create the directory before startup and set appropriate permissions. The engine does not create it from the directive. |
| `cannot open output file`, `cannot inspect output file` | Access denied, a directory instead of a file, a final-component symbolic link, or a path changed after preflight. | Check the account, mount, and free space; use suitable regular files. A symbolic link in place of a storage file is recognizable by the ending `Too many levels of symbolic links`; startup then exits with `EIO` (`5`). `O_NOFOLLOW` protects the final name, not the entire directory chain. |
| `descriptor schema mismatch`, malformed/empty `.desc`, unsupported `TYPE`, or mismatched `REF` | A retained descriptor describes a different record, source, or storage profile. Refusal prevents interpreting bytes with an incompatible schema. | Restore a matching plan and file family. Starting a new store after archiving old data must be a deliberate decision. Do not edit only `.desc` to conceal a byte-format mismatch. |
| Writable `REF` refused outside permitted directories | A descriptor directs writes outside the storage directory and `storage.ref_dirs`. | Correct `REF` or explicitly configure a trusted directory. External read-only sources have a different contract. |
| `descriptor parse failed in '...': ...`, `storage: empty descriptor file: ...` | A retained `.desc` has a syntax error (a zero-length file is reported the same way) or describes no field. Plan refusal, code `EPROTO` (`71`). | Restore `.desc` from a copy together with the data. The descriptor of a `DECLARE` source has no data of its own: after you move it out of the storage directory, startup writes a new one from the plan. |
| `TEXTFILE stream '...': unsupported field type ... for field '...'` | A retained `.desc` of a text source contains a type that `TEXTFILE` does not read, such as `RATIONAL`. Such a field cannot be declared in a plan, so the file did not come from the current declaration. Plan refusal, code `EPROTO` (`71`). | Establish where the file came from and treat it like a damaged source descriptor. |
| `Stream '...' keeps its files under ROTATION, but ... was written with ... and the plan asks for ...` | `ROTATION` retains the stream's files, and the plan asks for a different `STORAGE` or `RETENTION` than the one recorded in `.desc`. Plan refusal, code `EPROTO` (`71`); the files stay unchanged. | Put the form given in the message back in the plan, or archive and remove the stream's whole file family to start it afresh. |
| `... - open-files limit RLIMIT_NOFILE is ... (hard ...), the plan has ... streams` | File descriptors ran out while the model was being built; the model keeps about two per stored stream. Code `EIO` (`5`); the service plan is preserved. | `xretractor` raises the soft limit to 1024 by itself if the hard limit allows it. Raise the hard limit, for example `LimitNOFILE=` in the systemd unit, or split the plan. |

Preflight does not reserve paths for future operations. A directory or permission change after reset acceptance may surface only when the new model is built. See [Storage files](../data-processing-system-architecture/data-storage-format/files.md), [DECLARE](../query-language-construction/declare-command.md), and [Ad hoc queries](ad-hoc-queries.md).

## Invalid data, missing input, and NULL values

| Diagnostic or symptom | Execution response | Prevention |
| --- | --- | --- |
| `invalid numeric token ... read as NULL` | An invalid number in TEXTFILE becomes NULL. One invalid array element makes its entire descriptor field NULL. The warning identifies the file, record, field, and token, only for the first occurrence in that accessor. | Validate the complete token and type range before writing the source; check negative UINT, BYTE above 255, extra characters, `inf`, and `nan`, among others. Correct all invalid records, not just the first reported one. |
| `Read failure from declared source ... Returning null row.` | After a read failure other than an EILSEQ content error, the buffer forwards the record and NULL map returned by the accessor; it does not stop the entire execution for that reason. The warning occurs once per source. | Check earlier source diagnostics, the producer, and the storage device. Startup required an available source; later NULL values do not permit a missing file at startup. |
| `DEVICE ... no writer (end of file)`, `read failed ... due records are all-null` | A missing producer or device read error gives NULL in due records. Returning data is reported as `data resumed`. | Start the producer, check the connection, and set `TIMEOUT` or `sources.timeout_s` for the actual record delivery time. The accessor does not automatically open a new object substituted at the same path. |
| `writer left after ... bytes ... incomplete record dropped` | The producer closed the device partway through a record; that fragment is discarded. | Write complete binary records matching the schema and check producer errors and short writes. |
| `awaitRecords: poll failed ... no further wait in this slot` | There is no further device wait in this slot; their accessors determine data availability. | Check the system cause and device descriptors. Increasing the timeout does not repair a `poll` error. |

With `--until-eof` (`-u`), the first declared source without `LOOP` to run out of data ends the run normally. The option forces `ONESHOT` only on these sources, including ad hoc declarations. Files marked `LOOP` keep wrapping. If all sources specify `LOOP`, the run continues until the `-m` limit, an external stop, or the time horizon. A `DEVICE` source rejects `LOOP`. With `-u` or explicit `ONESHOT` it is exhausted at the first end of data after at least one byte has arrived. With `-u` the check precedes the slot, so no stream receives a synthetic `NULL` record beyond EOF.

Without `-u`, files loop by default. Explicit `ONESHOT` returns `NULL` records after EOF and leaves the process running. An empty looping `TEXTFILE` returns `EIO` and `NULL` records without marking the source as exhausted. With `ONESHOT`, including `-u` without `LOOP`, the first read exhausts the empty file. See [Read Options](../query-language-construction/declare-command-read-options.md#loop).

An operator can remain silent during its startup tail. A `NULL` result, for example after division by zero, does not by itself stop the process. Distinguish it from a returned `EvalError`.

Stopping at the end of data with `--until-eof` has code `0`. With `--verbose`, the program then prints `End of input on stream '...'. Stopping.` to stdout, naming the source that was exhausted first; without it, the program ends without a message.

## Computation errors and internal state

`Operator ... not defined for ...`, `math functions require numeric operand`, `toLogicValue: ... not supported`, and `aggregation not supported for this field type` identify an operation unavailable for the operand types. If the error returns while executing a slot, `xretractor` stops the plan through its engine-error path. Check field types, function arguments, and rule conditions against [Field expressions and scalar functions](../query-language-construction/select-command/field-expressions-and-scalar-functions.md). The parser or compiler should reject most invalid constructions earlier; a repeatable execution-only failure should be reported with a minimal plan and input.

`internal record count mismatch`, a missing attached payload, an index beyond buffer capacity, an inconsistent execution mask, and `RDB_ASSERT` diagnostics indicate a violated internal condition. Do not guess a repair by changing storage bytes. Keep the version, plan, descriptors, input, and log; stop automatically repeating the failing run and report the defect. Not every internal check ends the process: `Engine invariant violated while handling command` can return `engine error: ...` to the client without terminating the server. Continued operation in that case does not confirm a correct state.

`getRow ... timeOffset beyond history` or `fetchForward ... record ... not available` concern a requested record that storage cannot provide; some such paths return NULL rather than an exception. Check retained history, retention, logical origins, and whether the source supplied the necessary data. Increase history resources only after confirming that capacity is actually the cause; see [Plan dimension limits](../query-compilation/plan-size-limits.md).

## Storage writes, metadata, rotation, and DUMP

| Diagnostic fragment | Scenario and response | Action |
| --- | --- | --- |
| `::write ... failed`, `made no progress`, `::pread ... failed`, `partial read`, a `stat`, `file_size`, or segment-open error | Storage is full, read-only, unavailable, or a file was truncated. A propagated storage I/O error ends `xretractor` with EIO. | Check the system cause, space and inodes, mounts, and permissions. Do not modify a running instance's files. Keep a copy before repairing a partial write. |
| `trailing bytes; truncating ...` | A POSIX/POSIXSHD accessor found an incomplete record or shadow entry and attempts to truncate the tail to a format boundary. `lseek`/`ftruncate` failures are reported separately. | Investigate earlier interrupted writes and device health. Truncation does not reconstruct the lost tail; prevent sudden power loss and concurrent file editing. |
| Failure to open or rewrite `.meta` / `.meta.shadow` | A corrupt or unavailable index may refuse opening, detach metadata persistence, or return I/O, depending on the operation. | Preserve data and indexes together; check format and permissions. Do not assume every metadata error stops the process or that every metadata-write failure propagates. |
| `Rotation counter file ...`, `Cannot reserve rotation number`, `Rotation counter ... NOT saved` | Invalid counter contents refuse the plan at preflight; unavailability or a late reservation error is an environment failure. | Restore a verified counter and access to its directory. Deleting the counter restarts numbering at 0 and can overwrite existing archives. |
| `saved, but directory fsync failed`, `Rotation of ...` failures | A reservation or archive operation lacks full durability confirmation. Not all these failures stop startup or the stream. `overwrote existing archive ... previous content is lost` reports actual loss of the previous archive. | Check files and the counter after stopping, device health, and earlier diagnostics; continued operation alone does not confirm successful archiving. |
| `dumpManager::createDumpFile: failed to remove/create`, seek failure, `write to ... failed after ... bytes` | A dump could not be created or written. A propagated DUMP failure ends execution as I/O with EIO, preserving the service plan. | Prepare the directory and space; inspect the named path. A partial write can leave the beginning of a record in the file; the operation is not rolled back. |
| `Stream ... grows without bound on disk` | A warning about unbounded growth; it does not itself end execution. | Choose `RETENTION capacity segment_count`, MEMORY storage, or a suitable substrate profile for the plan's purpose. Monitor capacity for metadata and dumps too. |
| `Read failed: record ... outside retention window of ... records, written ...` and its counterpart `Write failed: ...` | A read or overwrite concerns a record that the `MEMORY` ring no longer holds. The entry goes to the log; `xtrdb` shows `read: ...` with the cause `Numerical result out of range` instead. | Read newer records or increase the stream's `RETENTION`. If the entry appears in the `xretractor` log for a plan accepted by the compiler, report it together with the plan. |

A successful data write does not establish a transaction with metadata or synchronize the entire result to durable storage. A plan preserved after EIO is not a checkpoint. After repair, verify the last complete records and how input will be processed again. See [Files](../data-processing-system-architecture/data-storage-format/files.md), [Rotation](../data-processing-system-architecture/data-storage-format/rotation.md), and [Alerting implementation](alerting-implementation.md).

## SYSTEM rules and real-time settings

`system() call failed`, `system() command exited with status: ...`, and `system() command did not terminate normally` concern the command launched by a `DO SYSTEM` rule. The engine logs the error and continues processing rules; it does not automatically retry the failed command. Check the command as the service account, its environment, paths, and dependencies. The child program's code is not the exit code of `xretractor`. A long synchronous command can delay a slot; move lengthy work into a separate process accepting short requests.

`mlockall failed`, `SCHED_FIFO failed`, unavailable RT policy, or CPU affinity failure mean weaker execution conditions, generally with continued operation. Check permissions and limits for locked memory and priorities, available CPUs, and host configuration. Choose a priority within the supported range; increasing it alone does not remove I/O cost or overload. Platforms lacking the relevant facility use an explicitly weaker path. Correct-value tests and exit code 0 do not prove deadlines were met; see [Query tree traversal algorithm](query-tree-traversal-algorithm.md) for scheduling and measurement.

## The bus and safe IPC opening

| Diagnostic | Cause and response | Action |
| --- | --- | --- |
| `xrdbbus: cannot access/create/map`, `stayed undersized`, `was never initialized`, `foreign or incompatible layout` | Access failure, a damaged segment, or an incompatible layout. Startup may fall back to operating without global name and resource protection; this is not a safe state for an arbitrary collection of instances. | Check the account, versions, and shared memory. Repair or remove the named segment only after stopping every instance mapping it. |
| `ENOTRECOVERABLE`, `Running WITHOUT name uniqueness`, bus mutex failure | The mutex or locking protocol prevents use of the registry. Reset can be refused before acceptance; a late activation failure has a different effect. | Keep the segment diagnostic. Do not remove it from under running processes: that would split the resource registry. |
| `process entry ... is unreadable ... treated as alive` | Owner liveness cannot be reliably determined, for example because of `hidepid` or `ProtectProc`; its claims are retained. | Check process visibility as the server account. Lack of access to `/proc` alone does not justify deleting resources. |
| `IPC object ... untrusted owner`, `mode ... required 0600`, `not a regular object with a single link`, `name no longer identifies ...`, untrusted directory | Owner, mode, type, or identity verification refused the object. A foreign command queue or response segment blocks startup; a foreign client queue blocks its subscription. | Run the client with the same effective UID as the server, including when using root. Check the directory and object provenance without broadening access to other accounts. |
| `IPC startup refused`, `IPC resources could not be created`, `Startup aborted: IPC resources unavailable.` | The server could not safely clean up its predecessor or create its IPC; startup failed. | Check the preceding cause: owner, permissions, name collision, capacity, and version compatibility. |
| `IPC communication thread stopped, server no longer accepts commands` | An exception ended the communication thread; commands can no longer be served, after readiness was announced, it does not invoke the startup-failure callback. Processing may continue without command handling. | Keep the cause and check the actual process state; restore the instance after resolving the problem. |

Live instances' objects are protected by locks and the bus. `xretractor --cleanup` handles abandoned resources within this mechanism's limits; it does not enumerate every client queue left after SIGKILL. See [Multiple instances and the bus](../data-processing-system-architecture/multiple-instances-and-bus.md) for the procedure and limitations.

## IPC capacity and oversized responses

| Diagnostic fragment | Cause and effect | Prevention |
| --- | --- | --- |
| `shared memory too small: fixed reservation needs ...` | Insufficient space for fixed instance objects; refusal before execution. | Check `xretractor -c --shmbudget plan.rql`, Linux `/dev/shm` capacity, and the container limit. Separate instance names do not increase capacity. |
| `response queue for stream ... needs ... shared memory has ... free` | There is insufficient space for a new subscription queue. The server first releases idle pool entries if no ready queue of the correct capacity exists. | Limit clients or deliberately reduce `ipc.queue_buffer_seconds` / `ipc.min_queue_elements`, allowing for the increased overflow risk. Increase shared-memory capacity if the workload requires it. |
| `serialized row is ... does not fit the ... response queue slot; subscribers ... receive no data` | The serialized row exceeds the 1024 B slot. Emission is skipped; the error occurs once per stream, while the server keeps processing the plan. | Subscribe to a narrower projection or reduce arrays and strings. Increasing queue element count does not increase one row's size. Consider artifact storage for the complete result. |
| `IPC response ... a response slot holds ... replaced with an error` | A command response exceeded 128 KiB; the client receives an error instead. This is a different limit from a subscription row slot. | Limit response/expanded-plan size; keep a reproducer if a valid plan exceeds the limit. |
| `all ... response slots are held by live clients` | All 16 command-response slots are occupied; the new response is dropped. Slots of confirmed dead clients can be reclaimed. | Limit concurrent requests, ensure clients receive responses and finish requests, and check stuck processes. |
| `command queue ... stayed full until the deadline`, `server not found` | The command could not enter the queue or a response did not arrive before the common deadline. `server not found` does not establish process absence. | Check server state and load, the IPC log, and client count. Increase `ipc.client_response_max_fails` only for a justified waiting time. |

The `--shmbudget` report is an estimate rather than a space reservation. Queue capacity depends on stream rate and buffering settings. Other instances and queues retained in the pool also consume space.

## Full, abandoned, and reused client queues

The server sends each record without waiting for space. A full queue or detected abandoned mutex immediately unregisters the subscription; the communication thread handles later release or pooling. A slow client, blocked output pipe, stopped receiver process, and a client killed suddenly can therefore produce a similar final symptom: no further records.

The server can also detect a client's death before its queue fills. At subscription time, it enables liveness probing only when the PID and nonzero start-time witness supplied by the client match a visible, live process that is not a zombie. A missing witness, an identity mismatch, for example across PID namespaces, or an unreadable process entry does not enable probing; that subscription remains subject to the full-queue and abandoned-mutex checks.

Successive probe rounds start at least one second apart. The communication thread inspects at most one client per loop turn. Confirmed process absence or a different start time under the same PID unregisters the subscription and releases or pools its queue outside the registry lock. Zombies and unreadable entries remain watched; zombie status alone does not confirm that all process threads have stopped using the mapping. For a terminated process reaped by its parent, recognition normally takes the probe interval plus the time to traverse the client list; this is not a hard one-second guarantee. PID reuse permits removing the old subscription, but a process still present under that PID prevents pooling its queue.

| Level and diagnostic fragment | Meaning and response | Recommended action |
| --- | --- | --- |
| ERROR `response queue of client ... abandoned by a process that died holding its lock` | An owner died inside the queue's critical section; its mutex cannot be recovered. The server disables this subscription and cleans up the queue. | Use normal client termination; investigate crashes or forced SIGKILL. A new subscription receives a functioning queue. |
| WARN `queue erased on timeout, procId=...` | The queue was sent for removal after unregistering the client; it failed pool eligibility or reuse failed. | Check the preceding cause and reception rate. `timeout` names this logging path; `broadcast` triggers it on a failed nonblocking send, not by measuring a record's age. |
| WARN `queue pooled on timeout, procId=...` | A queue from a confirmed absent process was moved into the pool; it may still need further draining. | This entry describes a handled disconnection. Memory retained by the pool is expected; repeated disconnections require investigating the client. |
| WARN `queue pooled on client death, procId=...` | The probe detected the client's death, unregistered it, and moved the queue into the pool without waiting for it to fill. Draining may still be in progress. | No action is needed after an expected client exit. If unexpected, check its exit code and log; pool memory remains occupied until reuse or release. |
| WARN `queue erased on client death, procId=...` | The probe detected the original process's absence, but the queue failed pool eligibility, for example because the PID now belongs to another process or receiving or renaming failed. The server closed the mapping and attempted to remove the name. | Check earlier diagnostics if the client's exit was unexpected. The entry describes cleanup of one subscription, not termination of the plan. |
| WARN `response queue '...' not drained for reuse: ...` | Receiving while draining threw an exception, such as an unrecoverable mutex error. The queue will not be reused; the server closes the mapping and attempts to remove its name. | Check the appended cause. Do not manually reconstruct queue counters; retry a needed subscription after investigating the failure. |
| WARN `response queue '...' not empty after receiving its capacity; not reused` | A receive budget equal to queue capacity was exhausted while the queue remained nonempty. The server abandons reuse and releases it. | Keep the log and version; check custom clients or external writes to the queue. A properly unregistered queue should receive no new records. |
| WARN `broadcastOutOfBusiness: end marker not sent ...`, `queue erased on out-of-business` | Shutdown or reset ends the epoch; the end-marker send is attempted once and can fail. Subscription cleanup continues. | A client should handle both an end marker and silence/timeout. After reset, check the new schema and subscribe again. |
| ERROR `command queue ... abandoned ... recreating it` | A client died holding the command queue mutex; the server attempts to recreate the queue. Requests in the old queue may be lost. | Check every command result and server state before retrying a plan-changing operation. |

The pool holds at most two entries per instance. For instance `alfa`, their names are `brcdbr.alfa.p0` and `brcdbr.alfa.p1`; an unnamed instance uses `brcdbrp0` and `brcdbrp1`. A queue is handed to the next client only after draining and with exactly the same capacity. Draining uses batches of up to 256 messages: the first under the client name, then one batch for the oldest unready entry on successive communication-loop turns. A live process, zombie, or uncertain process inspection prevents its queue from entering the pool. A new client receives none of its predecessor's retained records.

To prevent disconnections, receive data continuously and keep the client's output flowing. A larger buffer helps with short delays but does not resolve a sustained rate mismatch and consumes more memory. An unregistered subscription is not automatically resumed; another `xqry --select` starts live reception and does not replay the gap. Store results if complete history is required.

### Queue-pool rename refusal

Reuse preserves the object and mapping by changing its name. Controlled refusals have the form `IPC object '...': ... (owner UID ..., expected UID ...)`; if the owner cannot be determined, they use `owner UID unavailable`. A general operation error may omit UID information.

| ERROR fragment | Cause | Response and operator action |
| --- | --- | --- |
| `cannot inspect object for rename` | The source object could not be checked, for example because its entry disappeared or access was denied. | Reuse is abandoned; check the directory and external object removal. |
| `rename target already exists` | The destination name is occupied, including by an object belonging to a different UID. | The existing destination remains untouched; check its provenance and owner. |
| `cannot inspect rename target` | Destination inspection produced a result other than confirmed absence. | Check the system cause and access to the IPC directory. |
| `rename to '...' failed` | The system rejected the rename or the operation threw an exception. | Check the reported cause, permissions, and IPC filesystem state. |

When returning an abandoned queue to the pool, rename failure leads to ordinary release. When taking a queue from the pool, the server releases the failed entry and attempts to create a new queue; that creation can fail too. Refusing the rename operation itself preserves source and destination, but its caller can subsequently clean up its own object. A foreign-account leftover at a pool name does not by itself block server startup. Owner, single link, mode 0600, and trusted namespace are checked as for other IPC objects.

## xqry client errors and JSONL events

| Presentation-format verdict | Symbolic code | Typical cause and action |
| --- | --- | --- |
| `stream unknown to the server` | `ENOENT` | Wrong name, a different server, or a stream removed by reset; check `--server`, `--dir`, and the schema. |
| `server did not answer within the timeout` | `ETIMEDOUT` | No response; check the process, IPC, and load, not just files in `/dev/shm`. |
| `server did not create the client response queue` | `ENOSR` | `show` refusal, insufficient memory, IPC verification failure, or epoch closure. The cause from `error.response` is recorded in the client log. |
| `server dropped this client: it did not keep up with the stream` | `ECONNABORTED` | The server is running, but this client's queue filled up and the subscription was removed. Receive faster, keep the output unblocked, or subscribe to a narrower stream, then repeat the command; the gap is not replayed. |
| `stream delivered nothing within the timeout; the server is alive` | `ETIMEDOUT` | The subscription is still active, but the stream went silent after earlier records. Check its source. If records arrive less often than the limit, increase `timing.query_no_data_timeout_ms`. |
| `no data in stream` | `ENOMSG` | Reception produced no record; check the source, startup tail, emitted stream, and `timing.query_no_data_timeout_ms`. |
| `server has no plan loaded (idle); load one with --reset` | `ENOENT` | An idle instance; deliver a plan if it should process data. A successful inventory of an idle instance can itself exit with code 0. |
| `server is shutting down` | `ECANCELED` | The command coincided with shutdown; wait and check the new instance or plan. |
| `select loop failed in the client; reason in the client log` | `EINTR` | Receive/render exception; check the client log. Already printed records are a partial result. |

After `timing.query_no_data_timeout_ms` without a new record, the client sends the server a `hello` command and only then decides whether the server is unresponsive, has dropped the client, or the stream is merely silent. This distinction requires at least one received record; without one, the verdict is `no data in stream`. Numeric values and argument refusals are in the [xqry exit code table](../appendices/command-line-options/xqry.md#exit-codes).

`response queue ... did not appear after ... attempts` distinguishes `budget exhausted` from `aborted by client`; the latter does not prove the server failed to create the queue. An `incompatible layout` response segment requires checking client/server versions and their resources. Resolve ambiguous routing with explicit `--server`; a query using streams from different instances does not create a distributed plan.

In `--jsonl`, errors are `error` events with `code` and `message`, and the error exit code is `1`. Codes include `server_no_response`, `stream_not_found`, `no_active_plan`, `server_stopping`, `client_queue_missing`, `client_dropped`, `disconnected`, `idle_timeout`, `protocol_error`, and `communication_error`. `idle_timeout` applies to the explicit `--idle-timeout` silence limit and does not establish whether the server is running; if the silence was caused by dropping the client, the code is `client_dropped`. Without this limit, JSONL does not detect a drop and keeps waiting; `protocol_error` includes a record from an unexpected stream. An `end` event with reason `limit` or `server_stopped_or_reloaded` is a successful termination. API clients additionally have their own subprocess-start and protocol-decoding errors, described in the [Stream monitoring API](../appendices/stream-monitoring-api.md).

## Command, reset, and ad hoc import refusals

| Diagnostic or family | Scenario and response | Recommended action |
| --- | --- | --- |
| `IPC command rejected: INFO directive`, `missing or invalid db.id`, `IPC message dropped` | A custom client sent a malformed or disallowed message. The server discards it; these cases may produce no response. | Use a supported client and format; do not send INFO directives such as an `#include` line. `#` inside an RQL value has a different context. |
| `command processor failure: ...`, `command handler failure: ...` | A handled handler exception returns through `error.response`; the server can still accept commands. | Check the full cause on both client and server. After a timeout of a state-changing operation, check its effect before retrying. |
| `plan epoch ended while subscribing ... repeat the command` | Reset or shutdown closed the epoch before registration; the prepared queue is removed. | Wait for the swap, confirm the name and schema, and subscribe again. |
| `reset-begin/chunk/commit rejected`, `Rejected: ...` | Wrong chunk count/order, missing or incomplete transfer, oversized plan, too many transfers, or a reset already in progress. | Serialize plan changes; use `xqry --reset`. Restart an interrupted transfer from the beginning and wait when overloaded. |
| `AdHoc rejected: ...`, `DO SYSTEM` refusal, or resource collision | The command could not be attached safely; newly imported nodes and claims can be rolled back. | Remove the reported cause. Ad hoc always refuses `DO SYSTEM`; reset requires explicit `service.unrestricted` for it. Do not enable it merely to bypass an unexplained refusal. |
| `Plan reload failed ... falling back to idle mode` | Reparsing/compilation while installing an accepted plan failed; the old model has already been dismantled. | Check the active plan and deliver a corrected version. |
| `Plan is running but could NOT be persisted`, service-startup-file write failure | The new plan is running but could not be preserved for restart. | Repair access to the startup file and deliver the verified plan again; check its persisted contents before restarting. |

Reset `OK` means acceptance, not completion of all later opens or durable storage. A late model-construction error can terminate the process without restoring the old model. Likewise, ad hoc rollback is not a general transaction for every I/O effect; late accessor-open refusal handling does not cover the GENERIC profile. See [Ad hoc queries](ad-hoc-queries.md) and [Service and plan replacement](../appendices/command-line-options/xretractor.md#service-and-plan-replacement).

### Delivering a plan to a running service

`xretractor plan.rql` started next to a running systemd unit does not start a second instance. It replaces that service's plan file and requests a restart. What to do next depends on the stage at which the operation stopped.

| Message | Code | Service state and action |
| --- | --- | --- |
| `...; nothing was changed`, with `Refused before delivery: ...` in the log | `EPROTO` (`71`) for a plan error, `EIO` (`5`) for the environment | The service runs its old plan and its file is untouched. Remove the cause given in the message and repeat the command. |
| `... is already served by ...`, `... is already used by ...`, or `... is already written by ...` ending with `nothing was changed`, with `Refused before any change: ...` in the log | `EBUSY` (`16`) | An instance other than this service uses the resource. Separate the stream names, storage files, or rotation counter. |
| `Failed to write query file to service: ...` | `EIO` (`5`) | The file is replaced atomically, so the previous plan remains and the service was not restarted. Check free space and write permission in the directory of the given file. |
| `Failed to restart service unit '...' (service manager rc=...).`, for a system unit also `A system unit restart requires privileges (run with sudo).` | `EPERM` (`1`) | **The service file already contains the new plan**, but the process still runs the old one. Restart the unit with suitable privileges. If the new plan must not take effect, restore the file before the next restart. |

To replace a plan without a restart and without privileges over the unit, use `xqry --reset` from the service account.

## xtrdb and embedded Python execution

`xtrdb` refuses editing when it detects a running instance. `cannot verify whether xretractor is running` means a lock-check error prevented safely confirming its absence. Stop instances and use the same lock-directory configuration; do not bypass protection with another path. For `open: ...`, check the descriptor and metadata. `record out of range` rejects an index before reading and preserves the payload, whereas a failed read of an admitted index sets `error`, and a listing can show `fetch error`. `write: ...`, `append: ...`, and an attempt to append to a read-only source also set payload status `error`; the terminal continues operating. Process code 0 after `quit` does not confirm earlier commands succeeded. All messages of the tool and their causes are in [xtrdb messages and exit codes](../appendices/command-line-options/xtrdb.md#messages-and-exit-codes).

An embedded `Engine` has no IPC or service clock. The binding maps core errors to `ConfigError`, `RQLSyntaxError`, `CompileError`, `CorruptDescriptor`, `IOError`, and `InternalError`. Returned `Errc::Eval` and `Errc::Logic` produce `InternalError`, which taints the entire module: guarded entry points refuse access until the interpreter restarts, while `close()` remains available. A `run()` failing with I/O prevents further plan progress until recompilation, preserving access to existing results. Argument errors can also produce `KeyError`, `IndexError`, `ValueError`, or `TypeError`. Check names, indexes, dimensions, and export types; NULL cannot become a valid integer value when exporting to NumPy.

`rdb::fatal()` and `RDB_ASSERT` take a separate path: by default they terminate the host through `abort`, including the Jupyter kernel; they do not become ordinary Python exceptions. Do not assume every failure can be handled with `try/except`. Use supported plans, serialize Engine access, and report invariant violations with a reproducer. See the full contract in [Python and Jupyter API](../appendices/python-jupyter-api.md).

## Implementation basis and tests

The description's original basis was checked against `master` revision `e0857dc8ba5387929c0e79d172cb8c45a669e3a3`; the addition on subscriber liveness and distributing a probe round across loop turns was checked against `3d83d4fe2e23f24ce60521b4659e98b21c916655`, and the addition on `xqry` silence verdicts, bus registry limits, retained-descriptor refusals, and plan delivery to a service against `c4e3eddfb434d0709169d8d573889f45cae7d655`. The following tests identify existing behavioral coverage; this table does not claim a new test run or verification on every platform.

| Area | Sources in the engine repository | Tests and scenarios |
| --- | --- | --- |
| Error classes and termination | `src/include/rdb/error.hpp`, `src/include/fatalError.hpp`, `src/retractor/lib/executorsm.cpp` | `ut_fatalError`, `it_fatal_exit_path-run`, `it_env_error_exit-run` |
| Source, descriptor, and storage checks | `planSource.cpp`, `src/rdb/lib/storage.cc`, `facc*` accessors | `ut_planSource`, `ut_rdb`, `ut_facctxtsrc`, `ut_sourceBuffer`, `it_storage_refusal-*`, `it_untileof_stop-missing-sources` |
| Devices and rules | `src/rdb/lib/faccbindev.cc`, `streamInstance.cpp`, `dumpManager.cpp` | `ut_faccbindev`, `ut_dumpManager`, `ut_expeval`, `it_issue42_rule-*` |
| Bus and IPC | `bus.cpp`, `ipcServer.cpp`, `ipcResponses.cpp`, `src/common/ipcSecurity.cpp` | `ut_bus`, `ut_ipcServer`, `ut_ipcResponses`, `ut_ipcSecurity`, `it_ipc_security-*` |
| Queue pooling and draining | `ipcServer.cpp`, `src/include/constants.hpp` | `IpcServerQueues.abandoned_queue_of_dead_client_is_reused_empty_by_next_subscriber`, `abandoned_queue_larger_than_one_batch_is_drained_over_several_turns`, `dead_mutex_between_drain_batches_releases_the_pool_entry`, `IpcSecurity.RenameMovesOwnQueueWithItsMappingAndRefusesUnsafeCases` |
| Subscriber liveness probe | `ipcServer.cpp::subscribe`, `probeSubscribers`, `releaseQueue`, `executorsmCommands.cpp`, `src/include/constants.hpp` | `ut_ipcServer`: `IpcServerQueues.probe_pools_queue_of_dead_witnessed_client_once_per_interval`, `probe_ignores_client_whose_start_time_was_not_witnessed`, `probe_keeps_live_and_zombie_clients_until_the_zombie_is_reaped`, `probe_after_end_of_epoch_touches_neither_registry_nor_pool`, `probe_inspects_at_most_one_client_per_turn`, `probe_round_survives_removal_and_insertion_of_watched_clients` |
| Commands and clients | `executorsmCommands.cpp`, `executorsmPlanReload.cpp`, `executorsmAdHoc.cpp`, `src/qry/`, `src/rdb/cmdStorage.cpp` | `it_subscribe_epoch_race-run`, `it_select_loop_failure-run`, `it_xqry_client_dropped-run`, `it_service_delivery`, `it_service_reset*`, `it_adhoc_register_rollback*`, `it_xtrdb_write_status-run`, `st_api_fake`, `st_api_real` |
| Embedded engine | `src/embed/`, `src/python/module.cpp` | `ut_embedEngine`, Python `test_error_classes.py`, `test_fatal_paths.py`, `test_storage.py` |

The probe tests use real child processes and check identity, interval, zombie state, epoch boundaries, and watch-list changes during a round. They do not force PID reuse or an unreadable process entry; those conditions were checked by code inspection.

The test supplement contains the [coverage map](https://documentation.retractordb.com/tests/rql-error-map.html) and explains [requirement identifiers](https://documentation.retractordb.com/tests/requirements-and-covers.html). When reporting a failure, include the first error, its effect, and the smallest plan and data reproducing it; remove any material that may not be shared.
