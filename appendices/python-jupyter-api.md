# Python and Jupyter API

This chapter describes the API of the engine embedded in the `retractordb` 0.1.17 package, including the storage-directory contract. Separate pages cover [wheel and Jupyter installation](../system-installation/python-jupyter.md), [building the library](../system-installation/python-build.md), and [notebook acceptance](notebook-acceptance.md). [C2/C3 history](embedded-integration-history.md) does not replace this contract.

## Roles and scope

| Interface | Purpose | Requires a running server |
| --- | --- | --- |
| `retractordb.Engine` | Compiles RQL and executes a plan inside Python | No |
| `retractordb.Storage`, `load_descriptor` | Reads existing storage offline | No; an active server can exclude access |
| `retractordb.client.Client` | Observes a running instance through `xqry` | Yes |

`Engine` executes on a logical timeline, without a wall clock, IPC thread or terminal. It does not join the bus, claim a namespace or publish streams to `xqry`. Use `xretractor` for real-time processing and the [monitoring API](stream-monitoring-api.md) to read its service streams. The embedded library provides no real-time guarantees.

The package imports `_core` lazily when the embedded API is requested. The pure client works without the extension. NumPy is the embedded library's dependency; only an explicitly imported `retractordb.torch` imports PyTorch. Installing the client with `pip install ./api/python` replaces the wheel distribution of the same name, including `_core`; use separate environments.

## Complete example

The example puts input outside the engine-owned directory, executes a plan, verifies values and checks DLPack sharing. The PyTorch part is optional.

```python
from pathlib import Path
from tempfile import TemporaryDirectory
import numpy as np
import retractordb as rdb

with TemporaryDirectory() as directory:
    source = Path(directory) / "input.txt"
    source.write_text("\n".join(str(value) for value in range(10, 81, 10)) + "\n")
    with rdb.Engine() as engine:
        engine.compile(f"""
            DECLARE a INTEGER STREAM src, 1/2 TEXTFILE '{source}'
            SELECT a*2 STREAM dst FROM src
        """)
        assert engine.run() == 8
        assert engine.slots_done == 8 and engine.time == 4
        assert [row[0] for row in engine.rows("dst")] == list(range(20, 161, 20))
        descriptor = engine.schema("dst")
        field = descriptor[0].name
        block = engine.to_numpy("dst", fields=[field], dtype="float64")
        np.testing.assert_array_equal(block[:, 0], np.arange(20, 161, 20))
        window = engine.window("dst", fields=[field], size=4, stride=2)
        assert window.shape == (3, 4, 1)
        try:
            import torch
        except ImportError:
            torch = None
        if torch is not None:
            tensor = torch.from_dlpack(window)
            assert tensor.data_ptr() == window.to_numpy().__array_interface__["data"][0]
    np.testing.assert_array_equal(block[:, 0], np.arange(20, 161, 20))
    assert window.shape == (3, 4, 1)
```

Eight records produce eight slots and logical time 4 at interval 1/2. Records, arrays and windows copy engine results and remain readable after the engine closes.

## Engine lifecycle and execution

| API | Contract |
| --- | --- |
| `Engine(storage_dir="", lock_dir="", config="")` | A separate instance and Memory Store; a private temporary directory by default |
| `compile(rql, until_eof=True)` | Closes the previous plan, then parses, compiles and constructs a new model |
| `step()` | Returns the executed slot index starting at 0, or `None` after end of input |
| `run(slots=None)` | Returns the number of slots executed by this call. Without a budget it runs to EOF if `until_eof=True` and at least one source lacks `LOOP`. |
| `has_plan`, `failed`, `end_of_input` | Plan presence, a latched slot failure and end of input |
| `slots_done`, `time` | Total executed slots and exact logical time as `Fraction` |
| `storage_dir` | Effective plan directory, or the default directory without a plan |
| `streams()`, `schema(stream)`, `is_declared(stream)` | Stream names, descriptor and declared-source status |
| `record_count(stream)`, `retained_from(stream)` | Total record counter and oldest readable index |
| `record(stream, index)` | One copied record; negative indices count from the end |
| `rows(stream, first=None, count=None)` | Iterator of copied records, starting at the oldest retained record by default |
| `close()`, `with Engine() as engine` | Closes the plan and releases resources; ordinary close is idempotent |
| `compile(inputs=)`, `push()`, `close_input()`, `run(feed=)`, `pending_inputs`, `input_dtype()` | In releases after 0.1.17: [records from Python](#records-from-python) |

The default `until_eof=True` forces `ONESHOT` on declared sources without `LOOP`. After the slot in which the first such source runs dry, `end_of_input` becomes `True` and the next `step()` returns `None`. A source with [`LOOP`](../query-language-construction/declare-command-read-options.md#loop) keeps wrapping even with `until_eof=True`. If all sources loop, use a budget such as `run(slots=8)`, interrupt execution, or let the plan reach its time horizon.

With `until_eof=False`, files wrap unless they explicitly specify `ONESHOT`, which yields `None`/`NULL` after EOF. In either case, EOF neither sets `end_of_input` nor ends `run()`. `Engine.compile()` rejects `DEVICE` sources with `CompileError`, unless the stream takes [records from Python](#records-from-python). A slot can produce different record counts for different streams because intervals and startup delays vary.

A failed recompilation also closes the previous plan; refusal does not restore it. After K2/K3, fix the request and compile again. Failure inside a slot latches `failed`; subsequent `step()` repeats the failure class until recompilation. Existing results can remain readable after K4. K1 additionally taints the module until interpreter restart.

Compilation, stepping, running and record reads release the GIL. `run()` checks Python signals approximately every 50 ms between slots, allowing `KeyboardInterrupt`; this is not a maximum interruption delay for a long slot. Diagnostics reach `logging.getLogger("retractordb")`.

An exception from a custom `logging` handler is reported through `sys.unraisablehook`; it does not replace the original compilation error or, by itself, taint the module. `test_logging_handler_failure_preserves_the_plan_error_and_next_compile` checks that the plan can be corrected and run again after this event.

## Records from Python

In releases after 0.1.17, a plan can take its input records from Python instead of a file or device. `compile(rql, inputs=[...])` names the declared streams that Python feeds. The plan text stays as the service runs it. The engine neither opens nor checks the source that the plan gives for such a stream, so a notebook can also run a plan with a `DEVICE` source.

```python
import numpy as np
import retractordb as rdb

PLAN = """
DECLARE a INTEGER STREAM src, 1/2 DEVICE '/dev/ttyUSB0'
SELECT a*2 STREAM dst FROM src
"""

with rdb.Engine() as engine:
    engine.compile(PLAN, inputs=["src"])
    engine.push("src", [10, 20, 30])
    engine.close_input("src")
    assert engine.run() == 3
    assert [row[0] for row in engine.rows("dst")] == [20, 40, 60]

    samples = np.arange(100_000, dtype="int32")
    engine.compile(PLAN, inputs=["src"])
    assert engine.run(feed={"src": samples}) == 100_000
```

| Call | Contract |
| --- | --- |
| `compile(rql, until_eof=True, *, inputs=(), input_limit_bytes=...)` | `inputs` accepts declared streams only; any other name raises `ConfigError`. `LOOP`, `HOLD` and `DISPOSABLE` on such a stream raise `CompileError`. `input_limit_bytes` bounds the queue of each input, 64 MiB by default |
| `push(stream, block, *, nulls=None, nan_as_null=False)` | Copies the whole block into the queue or nothing; a block that does not fit raises `InputFull` |
| `close_input(stream)` | Ends the input. Queued records are still processed, while the rest of the `feed` data is dropped |
| `run(slots=None, *, feed=None)` | `feed` maps inputs to their data: one block, as in `push()`, or an iterator of blocks |
| `pending_inputs` | Inputs whose records the next slot waits for |
| `input_dtype(stream)` | The packed NumPy dtype of one input record |

The same records give the same results, `slots_done`, `time` and `end_of_input` whether Python supplies them or `BINFILE` reads them from a file. How they are cut into blocks does not matter. Record `k` of a stream with interval D belongs to the slot at time `(k+1)*D`, as record `k` of a file does. There are two differences. With `until_eof=True`, a Python input without any record runs no slot, while an empty file runs one, with a NULL record. For the declaration itself, `record_count()` gives the number of consumed records with a Python input and one more with a file, because a file is read ahead. The descriptor of a declaration fed from Python has `TYPE HOST`.

A slot whose record is missing does not run: `step()` raises `InputPending`, and `run()` returns the number of slots it executed. The time, the results and `failed` stay unchanged, and the same slot runs after `push()`. `None` from `step()` still means only the end of input. With `until_eof=True`, a slot waits as long as the queue of any open input is empty, including a slower one that has no record in this slot. With `until_eof=False`, it waits only for the records it consumes, and a closed input keeps giving NULL records, so pass `slots` in that case.

Use `run(feed=...)` for large arrays and generators. A block larger than the queue enters it in parts, and the engine asks for the next block only when the slots have used up the previous ones, so an iterator can be endless. The end of the data closes the input. Data beyond `slots` stays with the plan, and the next `run()` or `step()` goes on with it; until then, `push()` to that stream raises `ConfigError`. An exception from the iterator or a refused block reaches the caller and ends that `feed`, and the input stays open.

A block is a 1-D array for a stream with one scalar field, a `(records, values)` array for numeric fields, or a structured array or a mapping of columns with exactly the fields of the stream. An integer field takes only integers within its range, and `STRING[N]` takes text of up to N bytes. A block that does not match raises `ConfigError` and leaves the queue unchanged. NULL is explicit: a `numpy.ma` mask or, in `push()`, the `nulls` argument. A masked array element makes the whole field NULL. NaN stays NaN unless `push()` gets `nan_as_null=True`.

Wheels from releases after 0.1.17 always have this feature; a local module has it only when built with `-DRDB_HOST_INPUT=ON` ([building the library](../system-installation/python-build.md#module-from-a-build-tree)). `retractordb._core.HOST_INPUT` reports the variant; without the option, `compile(inputs=...)` raises `ConfigError` naming it. The [`j6_push.ipynb`](https://github.com/michalwidera/retractordb/blob/master/api/python/notebooks/j6_push.ipynb) notebook shows the individual steps.

## Storage directory and offline access

`Engine()` creates a private directory that survives `close()` and is removed on destruction. An explicit `storage_dir`, or an overriding RQL `STORAGE`, must name an empty directory on first use or one with a valid `.retractordb-embedded` ownership marker. Foreign directories are refused. The marker does not establish that an owner process is still alive.

If writing a newly created marker fails, `StorageGuard` attempts to remove the incomplete marker and returns `IOError` with the cause. It does not treat a partial marker as successful directory initialization.

The directory lock lasts until the plan's storages close. It excludes another `Engine` and `Storage` in a marked directory, including through path aliases or another process. Process death releases the lock. Explicit directories remain on disk; recompilation can replace their descriptors and results. Preflight refusal preserves old artifacts but closes the plan; later I/O failures are not transactional.

Inputs must be outside the result directory and outputs inside it. `compile()` refuses a plan in which two results use one file with `CompileError` (see [FILE Clause](../query-language-construction/select-command/file-clause.md#one-file-one-owner)). A missing declared source is refused during `compile()` as `IOError` with `errno=ENOENT` or `ENOTDIR`, the stream name and the path in the message; denied read access raises `IOError` with `errno=EACCES`. Both cases are also an environment error, K4, when executing through `xretractor`: the process returns `EIO` (`5` on Linux), with and without `--until-eof`. Removal after compilation is a separate case. Explicit `DISPOSABLE` still authorizes removal of its source after use.

Opening `Storage` creates an empty `.meta` index if a result store has none, so access is offline. For a directory used by a service, pass its `lock_dir` or `config` naming a TOML file with `paths.lock_dir`; the argument wins. Configuration is read only when explicitly named. Without either, the check guesses TMPDIR and reports a `UserWarning` and an INFO record to the `retractordb` logger.

`[embedded] lenient_lock_dirs` lists directories where only a held lock refuses access. Without the key, the system temporary directory is the default lenient directory. The key replaces that list; other directories are checked strictly. The opening check does not exclude a later daemon start or a service using another lock directory. A private `Engine()` directory skips the service-lock check.

## Storage, Descriptor and Record

| API | Contract |
| --- | --- |
| `load_descriptor(path)` | Reads `.desc`; missing files raise `NoSuchStream`, invalid descriptors `CorruptDescriptor` |
| `Descriptor` | A sequence of `Field`; `size_bytes` excludes configuration fields, `flat_element_count` counts data elements |
| `Field` | `name`, `length`, `array_count`, `type` (`FieldType`) properties |
| Descriptor methods | `has_field`, `field_index`, `byte_offset`, `field_type_name`, `storage_policy` |
| `Storage(qry_id, file_name, storage_param="", storage_type="DEFAULT", lock_dir="", config="")` | Opens existing storage offline without compiling a plan. In releases after 0.1.16, a `file_name` ending in `.old<N>` opens a [rotation archive](../data-processing-system-architecture/data-storage-format/rotation.md) without changing its files, and a `UserWarning` gives both numbers when the `.meta` index describes a different number of records than the data; a `NULL` field may then come back as an ordinary value |
| `Storage.descriptor`, `record_count`, `is_declared`, `closed` | Schema, record counter, source kind and handle status |
| `Storage.read(i)`, `storage[i]`, `len(storage)` | Copied record or record count; negative indices count from the end |
| `Storage.close()` and context manager | Closes storage, index and directory lock; reads after close refuse |
| `Record.index`, `descriptor`, `record[i]` | Index, schema and flat elements of an owned payload copy |

Values become `int`, `float`, `str`, `Fraction` for RATIONAL, tuples for pairs and `None` for NULL. `STRING[N]` occupies one value slot, while a numeric array occupies N. Configuration fields occupy no record slot. Direct `Storage` cannot read BINFILE, TEXTFILE or DEVICE sources; a plan's source results are readable through `Engine` within retained history.

Retention can expire indices. `record_count` is a logical counter, not the count of all still-readable records; use `retained_from`. Default `rows()` and `to_numpy()` read the retained tail. An expired index refuses instead of returning another ring-buffer entry.

## Errors

```text
RetractorDBError
+-- ConfigError (also ValueError)
|   +-- PlanError
|       +-- RQLSyntaxError
|       +-- CompileError
|       +-- CorruptDescriptor
+-- IOError (also OSError)
+-- InternalError
+-- NoSuchStream
+-- StorageError
+-- InputPending
+-- InputFull
```

| Class | Python result | State afterwards |
| --- | --- | --- |
| K1 returned as `Result`, or an unexpected C++ exception escaping the core | `InternalError` | Module tainted; guarded entries refuse until interpreter restart; `close()` remains available |
| K2, plan refusal | `PlanError`: syntax, compilation, corrupt descriptor | Correct the input and retry; failed `compile()` leaves no old plan |
| K3, request refusal | `ConfigError`, also `ValueError` | Instance remains usable |
| K4, environment failure | `IOError`, also `OSError` | A slot failure stops the plan until recompilation; compile refusal creates no plan |
| K5, invalid data value | `None` or `NaN` | Execution continues; engine warning exists outside Release builds |
| K6, deprecated syntax | `DeprecationWarning` from `compile()` | Plan remains usable |
| K7, abort or failure outside the handled boundary | Process termination | Restart the kernel |

`IOError.errno` preserves a system code or uses EIO when no code is available; `filename` is set when the call accepts a path argument. Otherwise the path can be in the message. Field/stream names, indices, array conversion and signatures can raise standard `KeyError`, `IndexError`, `ValueError` or `TypeError`; not every exception derives from `RetractorDBError`.

`InputPending` and `InputFull` (in releases after 0.1.17) do not report a failure. The first says that the slot waits for a [record from Python](#records-from-python), the second that a block does not fit in the queue. The plan, the queue and `failed` stay unchanged.

The core returns recoverable errors as `rdb::Result<T>`; the binding translates the Error category into the Python exception classes above. Descriptor-read I/O failures give `IOError` with the original `errno`, rather than `CorruptDescriptor`, which describes invalid contents. An unexpected C++ exception escaping a core call, such as `bad_alloc` or `length_error`, gives `InternalError` and taints the module. Running out of memory in `push()` is the exception: it raises `MemoryError`, and the module stays usable. Do not catch `InternalError` intending to continue computation in the same kernel.

`rdb::fatal()` and `RDB_ASSERT` invoke a separate process handler that never returns. Its default action terminates the host through `abort` (SIGABRT), including a Jupyter kernel; the binding does not turn this path into a Python exception. `xretractor` installs its own handler, exiting with code 1 and cleaning up IPC. The handler is a policy for the whole process, rather than one Engine. `RDB_NOEXCEPT_CHECK=OFF` does not change this behavior. Failures inside `noexcept` or during destruction also have no general interpreter-survival guarantee.

Invalid input should not reach the fatal path: for example, the compiler refuses deinterleave `&` or `%` when its argument is equal to or shorter than the source interval, giving `CompileError`. Correct the plan and reuse Engine. Subprocess tests in `test_error_classes.py` and `test_fatal_paths.py` check the Result, C++ exception and SIGABRT boundaries; `ut_compiler` also guards the deinterleave refusal.

## Memory ownership, NumPy and DLPack

| Operation | Shape and ownership |
| --- | --- |
| `to_numpy(stream, fields=None, dtype="float64", first=None, count=None)` | `(records, values)`; new array copying engine results |
| `window(stream, fields=..., size=..., stride=1, dtype="float32")` | `(window_count, size, values)`; contiguous array owned by `Window` |
| `Window.to_numpy()`, `np.asarray(window)` | Shares the window array without another copy for the same dtype |
| `torch.from_dlpack(window)` | Shares that CPU array, never engine memory |

`fields` determines value-axis order; numeric arrays are flattened. STRING, INTPAIR and IDXPAIR have no dense numeric form. Export dtypes are `float32`, `float64`, `int32`, `int64`. Floating exports map NULL to NaN; integer exports reject NULL, infinity and out-of-range results with `ValueError`. Finite fractions truncate toward zero. Projection passes through double, so use `Record`, rather than a dense array, for full precision of large integers.

`size` and `stride` must be positive. Fewer than `size` records produce `(0, size, values)`. For N retained records with N >= size, window count is `1 + (N-size)//stride`. `sliding_window_view` selects the windows, which are then copied into a contiguous array. Arrays and tensors survive later slots, engine close and destruction. Mutating the window array is visible to its shared tensor but does not modify engine results.

## Devices, PyTorch and threads

`retractordb.torch.as_tensor(window, device="cpu")` shares CPU memory; an explicitly requested other device transfers and copies. `StreamDataset(engine, stream, fields=..., window=..., stride=1, dtype=torch.float32, device="cpu")` yields `(size, values)` items. Each iteration reads current results, so new slots can add windows to a later epoch.

With `StreamDataset`, use `DataLoader(..., num_workers=0)`. A worker refuses before accessing the engine; neither `fork` nor creating Engine in a worker initializer belongs to this dataset contract. Serialize all calls on one instance, including reads, getters, `compile()` and `close()` during `run()`. The GIL does not protect engine state; concurrent compilation or execution of separate engines has no general thread-safety guarantee.

CPU/DLPack does not pin engine buffers or provide pinned host memory for CUDA. CUDA transfer is a separate operation. MPS rejects float64 before transfer; choose float32. The CPU guard test is not MPS hardware acceptance. The #448 Colab T4 demonstration uses CUDA, fp16 and GradScaler; it does not establish all-device support.

### Windows assembled on the device

In releases after 0.1.17, `retractordb.torch.DeviceWindowLoader` moves the stream's records to the device once and assembles batches of windows there. `StreamDataset` builds every window in host memory in each epoch, so its transfer and memory grow with the number and length of the windows. Here they grow only with the number of records. The windows equal those of `Engine.window()` for the same records, and with `shuffle=False` they also come in the same order.

```python
import numpy as np
import torch
import retractordb as rdb
from retractordb.torch import DeviceWindowLoader

samples = np.sin(np.arange(1500) / 10).astype("float32")

with rdb.Engine() as engine:
    engine.compile("""
        DECLARE x FLOAT STREAM src, 1/100 TEXTFILE 'x.txt'
        SELECT x*2 STREAM dst FROM src
    """, inputs=["src"])
    engine.push("src", samples[:1000])
    engine.run()

    loader = DeviceWindowLoader(engine, "dst", fields=["dst_0"], window=64, batch_size=32)
    model = torch.nn.Linear(63, 1).to(loader.device)
    optimizer = torch.optim.SGD(model.parameters(), lr=0.01)
    for epoch in range(2):
        for batch in loader:  # (up to 32 windows, 64 records, 1 value) on loader.device
            optimizer.zero_grad()
            loss = torch.nn.functional.mse_loss(model(batch[:, :-1, 0]), batch[:, -1])
            loss.backward()
            optimizer.step()
        if epoch == 0:
            engine.push("src", samples[1000:])
            engine.run()
            assert loader.refresh() == 500
    assert loader.record_count == 1500 and loader.window_count == 1437
```

| API element | Contract |
| --- | --- |
| `DeviceWindowLoader(engine, stream, *, fields, window, stride=1, batch_size=256, device=None, dtype=torch.float32, shuffle=True, generator=None, drop_last=False, max_records=None)` | Reads the records the stream holds at that moment. `device=None` selects the available accelerator, or the CPU without one; it needs torch 2.6 or newer, so name the device on older versions |
| `for batch in loader`, `len(loader)` | Batches `(windows, window, values)` on the device, and their number. Iterate over the loader directly, without `DataLoader` |
| `refresh()` | Reads the records that arrived since the last read and returns their number. Apart from creating the loader, it is the only call that reaches the engine |
| `first_record`, `record_count`, `window_count` | Index of the oldest record on the device, the number of records and the number of windows |
| `transferred_bytes` | Bytes sent from the host to the device since the loader was created |

An epoch covers the records present at `iter()`, so a `refresh()` during it shows only in the next one. A batch is a copy and may be modified. With fewer records than `window`, an epoch has no batches; this is not an error. Shuffling happens on the device; to repeat it, pass a `generator` created on the same device.

Records already read stay on the device even after the stream has dropped them. `max_records` keeps only the newest ones and cuts off a multiple of `stride`, so the remaining windows do not shift. The device block may take twice the space its records need. If the stream has dropped records that the loader had not read yet, `refresh()` raises `RetentionGap` (a subclass of `IndexError`) and changes nothing. Windows never span such a gap; a new loader starts from the oldest retained record.

> **⚠️ Warning**
>
> A loader belongs to one plan: create a new one after every `compile()`. `refresh()` refuses (`IndexError`) only when the new plan has fewer records than the loader has already read. Otherwise the old records stay in the loader without any error, alone or together with the new ones ([#729](https://github.com/michalwidera/retractordb/issues/729)).

| Device | Behavior |
| --- | --- |
| CUDA | Records pass through a reused buffer in pinned host memory and are copied on a separate CUDA stream, so a copy does not wait for training that is already queued |
| MPS | No memory pinning. `float64` raises `ValueError` before anything reaches the device; use `float32`. If the model uses an operation that MPS lacks, set `PYTORCH_ENABLE_MPS_FALLBACK=1` |
| CPU | The same class and the same results, without an accelerator |

`refresh()` follows the same threading rules as other engine calls: call it in the thread that drives the `Engine`. In a `DataLoader` worker it is refused with `ValueError`. To compare both paths on your own device, run [`bench_feed.py`](https://github.com/michalwidera/retractordb/blob/master/api/python/benchmarks/bench_feed.py); [#723](https://github.com/michalwidera/retractordb/pull/723) describes the trials on CUDA and MPS.

## Embedded-plan limits

`compile()` refuses DUMP, SYSTEM, the `ROTATION` directive (identified as `:ROTATION` in the diagnostic) and DEVICE sources, except for streams named in [`inputs`](#records-from-python), as `CompileError`: they require service state or execution phases that Engine lacks. A missing input gives the `IOError` described above. Mobile targets are unavailable. The complete service and its configuration remain the responsibility of `xretractor`.

The embedded engine uses the same [timeline horizon](../query-execution/query-tree-traversal-algorithm.md#timeline-horizon). Attempting a slot past the horizon raises `ConfigError` and sets `failed`. Automatic epoch restart is an `xretractor` option.

## Contract sources and tests

| Area | Code-repository sources | Tests in `api/python/tests` |
| --- | --- | --- |
| Plan, EOF, recompilation and directory | `src/embed/engine.cc`, `storageGuard.cc`, `src/python/module.cpp` | `test_engine.py`, C++ `ut_embedEngine` |
| Records from Python | `src/rdb/lib/facchost.cc`, `src/embed/engine.cc`, `retractordb/engine.py`, `retractordb/records.py` | `test_push.py`, C++ `ut_facchost`, `ut_embedEngine` |
| Descriptors and offline reads | `src/python/module.cpp`, `src/rdb/lib/descriptor.cc` | `test_descriptor.py`, `test_storage.py` |
| K1-K7 and reuse | `src/include/rdb/error.hpp`, `src/rdb/lib/error.cc`, `src/include/fatalError.hpp`, `src/python/module.cpp` | `test_error_classes.py`, `test_fatal_paths.py`, `test_reentry.py` |
| Copies, windows and devices | `retractordb/engine.py`, `retractordb/torch.py`, `src/python/module.cpp` | `test_window.py`, `test_device_loader.py` |
| Isolation and logical equivalence | `src/embed/engine.cc`, `src/retractor/lib/dataModel.cpp` | `test_isolation.py`, `test_reference.py` |

`retractordb/*.py` paths are relative to `api/python/`. Test names identify coverage, not execution on every platform. `test_reference.py` compares the common scope with `xretractor -u`, including schema, NULL, metadata and logical scheduling; it does not measure real time. Missing-source refusal is checked separately by `test_engine.py`, `ut_embedEngine` and `it_untileof_stop-missing-sources` (#488). Service-only features remain outside this comparison. Record the conditions and results of each acceptance run separately.
