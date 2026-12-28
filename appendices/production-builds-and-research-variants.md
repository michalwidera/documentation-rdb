# Production Builds and Diagnostic Variants

The `scripts/buildrdb.sh` script provides the production `release` build and diagnostic modes. The `release-ablation` and `probe` variants have separate CMake configurations, output directories, and Conan generators. Verification of the resulting binary confirms its switches. Tool preparation and installation are described in [System Installation](../system-installation/).

> **⚠️ Warning**
>
> Binaries produced by `release-dirty`, `release-ablation`, and `probe` are diagnostic variants. They must not be installed or packaged as production releases.

## Build modes

| Command | Purpose | Binary directory |
| --- | --- | --- |
| `scripts/buildrdb.sh release` | verified production release | `build/Release` |
| `scripts/buildrdb.sh release-dirty` | diagnostics of local changes, without production qualification | `build/Release` |
| `scripts/buildrdb.sh release-ablation` | selected optimizer and probe configuration | `build/Release-Ablation/<configuration>` |
| `scripts/buildrdb.sh probe` | diagnostics with the probe enabled | `build/Release-Probe` |

The `release-ablation` and `probe` modes also use separate Conan generator directories:

- `build/Conan-Release-Ablation/<configuration>`,
- `build/Conan-Release-Probe`.

Consequently, their CMake cache, compiler definitions, and binaries are not written to the production `build/Release` directory.

`release-dirty` accepts uncommitted changes and rebuilds the same `build/Release` directory used by `release`. It still sets the optimizer switches explicitly and checks `--build-info`, but the result is for diagnosing changes before a commit. It is neither an isolated variant nor a production release; run `release` again from a clean tree before preparing a release.

## The production `release` contract

The command:

```bash
scripts/buildrdb.sh release
```

operates in a *fail-closed* mode: every failed check stops the build. The script:

1. requires a Git repository and a completely clean working tree;
2. rejects tracked changes, staged changes, and untracked files;
3. removes the previous `build/Release` directory;
4. removes common variables that can inject compiler, linker, or CMake flags from the configuration process;
5. explicitly passes the complete production configuration;
6. builds the binary in a fresh directory;
7. reads the configuration from the resulting `xretractor`;
8. checks the source tree again after the build.

Variables removed from the build process environment include `CFLAGS`, `CPPFLAGS`, `CXXFLAGS`, `LDFLAGS`, `CMAKE_ARGS`, `CMAKE_GENERATOR`, and `CMAKE_TOOLCHAIN_FILE`. The probe runtime variables `RDB_BENCH_CSV` and `RDB_BENCH_PLAN` are not passed either.

The production configuration is always:

```text
RDB_OPT_DEDUP_SUBSTRATES=ON
RDB_OPT_SHARE_EQUIVALENT_SELECTS=ON
RDB_OPT_COMMUTATIVE_ADD=ON
RDB_OPT_FACTOR_MATCHED_HASH_TIMEMOVES=ON
RDB_BENCH_PROBE=OFF
RDB_OPT_SIMPLIFY_EXPRESSIONS=ON
```

After compilation, the script runs:

```bash
build/Release/src/retractor/xretractor --build-info
```

and compares the result with the set above. A missing binary or any different value causes `release` to fail.

> **ℹ️ Info**
>
> The Git cleanliness check proves that the build does not use local, uncommitted changes. It does not prove that the contents of a committed revision are correct. Review, tests, and CI are responsible for that part.

## Variants with disabled optimizations

The command:

```bash
scripts/buildrdb.sh release-ablation
```

opens a submenu that independently toggles:

```text
RDB_OPT_DEDUP_SUBSTRATES
RDB_OPT_SHARE_EQUIVALENT_SELECTS
RDB_OPT_COMMUTATIVE_ADD
RDB_OPT_FACTOR_MATCHED_HASH_TIMEMOVES
RDB_BENCH_PROBE
RDB_OPT_SIMPLIFY_EXPRESSIONS
```

Each variant receives a directory that describes its complete configuration, for example:

```text
build/Release-Ablation/dedup-OFF_share-ON_comm-ON_factor-ON_probe-OFF_simplify-ON
```

All six values are passed explicitly. This prevents values stored by an earlier configuration in `CMakeCache.txt` from being inherited.

The configuration:

```text
RDB_OPT_SHARE_EQUIVALENT_SELECTS=OFF
RDB_OPT_COMMUTATIVE_ADD=ON
```

is invalid. Commutative-add canonicalization is part of equivalent `SELECT` computation sharing, so both the submenu and CMake reject this combination.

After building a variant, the script compares `--build-info` with the values selected in the submenu. A mismatch is a configuration error.

## Diagnostic probe

`RDB_BENCH_PROBE` is optional instrumentation rather than a plan optimization. The command:

```bash
scripts/buildrdb.sh probe
```

builds a variant with all optimizations enabled and:

```text
RDB_BENCH_PROBE=ON
```

The binary is written to `build/Release-Probe`. It is built from optimized `Release` code, but the resulting binary is not a production build.

In `release-ablation`, the probe can be enabled or disabled independently of a valid optimizer configuration.

The probe does not participate in the selection or order of optimizer passes. It is not zero-cost instrumentation, however: `RDB_BENCH_PLAN` additionally traverses the plan and writes statistics, while `RDB_BENCH_CSV` performs clock measurements and file operations. The probe is therefore semantically non-invasive, but its overhead can affect measured timings.

When the binary has `RDB_BENCH_PROBE=ON` and `RDB_BENCH_PLAN` is set during compilation, the compiler writes the following stable line to standard error:

```text
REWRITE_APPLIED r1=<count> r2=<count> r3=<count>
```

The compiler resets the counters before each invocation. `r1` counts applied shift simplifications in interleaves. `r2` counts distinct `STREAM_ADD` nodes whose operands the compiler swapped during plan comparison. `r3` is the number of simplifications in field programs and `RULE` conditions: constant folds, combined constant tails, removed neutral elements, and replacements of a repeated exact factor by a power (`E*E*E -> E^3`). That last rule covers only the `BYTE`, `INTEGER`, `UINT`, and `RATIONAL` types; it does not rewrite `FLOAT` or `DOUBLE` multiplication. The counters describe applied rewrites, not speedup. With `RDB_BENCH_PROBE=OFF`, the counter code is absent from the binary and no `REWRITE_APPLIED` line is emitted.

## In-memory streams without a `.meta` file

The data of in-memory streams (`VOLATILE` and `STORAGE MEMORY`) never reaches the disk, but by default the engine still writes their `NULL` index there: it opens and writes the `.meta` file for every record. Issue [#711](https://github.com/michalwidera/retractordb/issues/711) describes an engine that does not create this file. The source code has supported this since release 0.1.17: an engine built with the CMake option `RDB_MEMORY_INDEX_IN_RAM=ON` behaves as the issue describes.

The option is off by default (`OFF`), including in `scripts/buildrdb.sh release` and in the published packages, so you have to build this variant yourself. In the `retractordb` repository directory:

```bash
scripts/buildrdb.sh release
B=$PWD/build/Release-MemoryIndex
cmake -S . -B "$B" -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TOOLCHAIN_FILE="$PWD/build/Release/generators/conan_toolchain.cmake" \
  -DCMAKE_INSTALL_PREFIX="$B/installed" -DRDB_MEMORY_INDEX_IN_RAM=ON
cmake --build "$B"
```

Among other things, the first command prepares the Conan toolchain that the variant's configuration uses. The programs are placed in `build/Release-MemoryIndex/src` and do not replace the production `build/Release`.

| Behavior | `OFF` (default) | `ON` |
| --- | --- | --- |
| `NULL` index of an in-memory stream | in the `.meta` file | in process memory only |
| Files of an in-memory stream | `.desc` and `.meta` | `.desc` |
| `meta` command in `xtrdb` after the engine exits | shows the index left behind | `meta file not found` |
| Values and `NULL` markers seen by stream readers | no difference | no difference |
| Streams stored on disk | no difference | no difference |

The gain is less work for every record of an in-memory stream. A `.meta` file left by an engine built with `OFF` is removed when the plan starts.

`xretractor --build-info` does not show this option. To see the value used in a given build directory, run `grep RDB_MEMORY_INDEX_IN_RAM build/Release-MemoryIndex/CMakeCache.txt`. The variant's tests use the programs found in `PATH`, so point it at the right directory before running them:

```bash
export PATH="$B/src/retractor:$B/src/rdb:$B/src/qry:$PATH"
ctest --test-dir "$B/test" -LE 'valgrind|api' --output-on-failure
```

The option is temporary: the `ON` behavior will eventually replace the default, and the switch will be removed.

## Inspecting a variant manually

Every `xretractor` provides:

```bash
path/to/xretractor --build-info
```

The command prints the configuration and exits without starting the engine (`-b` is an equivalent shorthand). It is handled before the configuration file is loaded and validated, so it yields a correct result even when the host configuration would prevent the program from starting normally. An example production result is:

```text
RDB_OPT_DEDUP_SUBSTRATES=ON
RDB_OPT_SHARE_EQUIVALENT_SELECTS=ON
RDB_OPT_COMMUTATIVE_ADD=ON
RDB_OPT_FACTOR_MATCHED_HASH_TIMEMOVES=ON
RDB_BENCH_PROBE=OFF
RDB_OPT_SIMPLIFY_EXPRESSIONS=ON
```

The directory name is only a convenience; the information read from the binary is the final confirmation of the compiler definitions used.

## Variant tests

Disabling an optimization can change the plan structure and the availability of tests that require a particular shape. Compare the query outputs in both variants.

CTest assigns `requires_*` labels to tests that need a specific optimization and can disable them for an incompatible configuration. The `expected_ablation_failure` label then describes the expected unavailability of a plan-shape test, not permission for semantic divergence.

Use the following procedure to assess a failure:

1. run the same test in the production configuration;
2. confirm that it passes with the required optimizations;
3. run it in the variant being studied;
4. demonstrate that the failure is caused by the disabled switch;
5. if the test requires the disabled pass, disable it for that variant;
6. treat every other failure as a regression.

The `it_optimizer_ablation-build-info` test verifies that the information reported by the binary matches the CMake configuration. The other `it_optimizer_ablation-*` tests check plan structures and semantic comparisons between variants.

If the plans start emitting records in different slots, compare the data by logical index. Treat changes in values, `NULL` maps, public descriptors, logical origins, or materialization policies as regressions.

## Packaging

Prepare production packages only after a successful, verified `release`:

```bash
scripts/buildrdb.sh release package
```

The `package` option restores the production switch values and rebuilds the selected directory before running CPack. Do not run packaging from `Release-Ablation` or `Release-Probe` directories.

By default, CLI packages include `xretractor`, `xqry`, `xtrdb`, and [`rql2svg`](command-line-options/rql2svg.md). Under the installation prefix, `share/doc/retractordb/` contains `LICENSE`, the combined third-party notices for the engine and `rql2svg` in `THIRD-PARTY-NOTICES.md`, and the manual in `rql2svg/README.md`. The [license matrix](https://github.com/michalwidera/retractordb/blob/v0.1.17/MATRIX_LICENSE_EN.md) lists the components of release 0.1.17.

| Variant | Default contents and paths |
| --- | --- |
| Linux: `package` (DEB/TGZ) | Programs in `/usr/bin`, documentation in `/usr/share/doc/retractordb/`, a systemd unit, the `xretractor-stop-post` helper, default TOML, and configuration examples. |
| Linux: `package-portable` | Relative paths under `bin/` and `share/doc/retractordb/`, plus `share/retractordb/retractor.toml`. The web installer can create a systemd unit. |
| Apple development port: `package` (TGZ) | `/usr/local` prefix, without the systemd service component; no launchd configuration is supplied. |

CPack does not generate a source package. The `it_packaging` test checks the exact contents of the DEB when `dpkg-deb` is available, and of the portable archive. Scripts for preparing Linux release assets live in `scripts/release_package/`; running them and publishing assets are separate from local installation.

## Platform capabilities and sanitizers

CMake configuration checks the available platform functions and records `RDB_HAS_*` results in `generated/platformConfig.h`. The `RDB_PLATFORM_FALLBACKS` list specifies deliberately allowed fallback paths. It is empty by default on Linux. If a controlled probe selects an undeclared fallback, configuration fails; inspect `CMakeFiles/CMakeConfigureLog.yaml` before adding a missing function to the list.

The CMake option `-DRDB_SANITIZE=address,undefined` enables AddressSanitizer and UndefinedBehaviorSanitizer. Pass it to CMake when configuring the build, then rebuild the binaries under test. The `buildrdb.sh` script has no corresponding command-line switch. When the list contains `undefined`, the configuration adds `float-cast-overflow`, which checks for floating-point values converted to an integer type that cannot represent them. Clang includes this check in its `undefined` group; GCC does not. Undefined behavior terminates execution (`-fno-sanitize-recover=undefined,float-cast-overflow`). In releases up to and including 0.1.17, GCC builds do not detect such conversions.

On Linux, the scheduled `manual-nightly-full` workflow (job `build-debug-sanitize-mydocker` in `.circleci/config.yml`) and its local equivalent `scripts/test-ci.sh --profile nightly-sanitize` configure `build/Debug` with `-DRDB_SANITIZE=address,undefined` and build and install the binaries with four parallel jobs. They set `ASAN_OPTIONS=log_path=<working_directory>/build/sanitizer-logs/asan` and `UBSAN_OPTIONS=print_stacktrace=1`, then run the following command.

```bash
ctest -j 4 -V -LE 'valgrind|api' -E '^it_packaging$'
```

After the main `ctest` run, the API tests (`cmake --build build/Debug --target test-api`) and the `Sanitizer reports (ASan/LSan)` check always run. Any ASan or LSan report in `build/sanitizer-logs/` fails the job, even if a test script failed to propagate the error to CTest. UBSan writes diagnostics to `stderr` and terminates the process with exit code `1`.

The `-E` filter excludes only `it_packaging` from `nightly-sanitize`. The test exceeds the 60-second timeout when CPack compresses instrumented `Debug` binaries, and it checks the package layout without running engine code. It still runs in ordinary `Debug` and `Release` builds.

On the Apple development port, the ready-made entry point is `scripts/macos-build.sh --sanitize`. Running ordinary tests without Valgrind does not enable sanitizers automatically. `scripts/macos-build.sh release` selects the Release configuration but does not implement the production contract of `buildrdb.sh release`. See [Apple development environment](../system-installation/source-build.md#apple-development-environment) for the full workflow and limitations.

## Optional client API

The `api/` directory is developed and tested with the engine, but it is not part of the default product. Plain `ninja`, `ninja install`, `ninja test`, and `ninja package` leave the API libraries and tests out of their results.

The explicit entry points are separate:

| Command | Meaning |
| --- | --- |
| `ninja install-withapi` | Builds and installs the engine and the `api` component. |
| `ninja test-api` | Builds the C++ test client and runs tests carrying the `api` label. |
| `cmake -DRDB_WITH_API=ON .` | Adds the `api` component to CPack packages; the ordinary `test` target then stops filtering out the `api` label. |

The packaging switch must be set during configuration because CPack determines its component list at that point. Without `RDB_WITH_API=ON`, packages contain no API libraries; their remaining contents depend on the package variant described above. The `it_packaging` test protects the default Linux DEB and portable contents.

C++ API targets are always known to CMake, but use `EXCLUDE_FROM_ALL`. Their installation rules belong to the separate `api` component, so `ninja install` alone does not run them. Library usage and the JSONL contract are described in [Stream Monitoring API](stream-monitoring-api.md).
