# Appendices

The appendices contain documents not directly related to the system's construction, but which describe the motivation behind design decisions, tool documentation, and supporting material for people deploying or extending the system.

<div class="timeline">

- **[Production Builds and Diagnostic Variants](production-builds-and-research-variants.md)**

  A description of the production `release` safety contract and the isolated `release-ablation` and `probe` modes. The chapter covers source-tree cleanliness checks, explicit optimizer-switch values, separate CMake and Conan directories, verification of the resulting binary configuration, the value-equivalence invariant across variants, packaging, sanitizer settings (`RDB_SANITIZE`, `nightly-sanitize`), and the optional client API.

- **[Stream Monitoring API](stream-monitoring-api.md)**

  A versioned JSON Lines contract and optional Python and C++ libraries for observing streams from an explicitly named instance. This chapter describes type mappings, subscription lifecycle, timeouts, bounded buffers, error handling, and the separate targets used to build, install, and test the API.

- **[System Origin](system-origin/)**

  A description of the historical circumstances that led to RetractorDB's creation. The starting point is the author's experience building a neonatal monitoring system in the early 2000s - running into the limitations of relational databases when recording high-granularity signals, attempts based on the stream-processing systems of the time, and the evolution toward a dedicated time-series processing engine. The chapter also explains where the name "Retractor" comes from - a reference to a group of surgical instruments that separate and join tissue structures, treated here as an analogy for operations on data streams.

- **[RQL Syntax Highlighting](syntax-highlighting/)**

  Two repositories provide syntax highlighting for RetractorDB queries (`.rql`) and stream descriptors (`.desc`) in three environments.

  - **Visual Studio Code** supports both extensions through the official [**RetractorDB RQL**](https://marketplace.visualstudio.com/items?itemName=MichalWidera.rql) extension (`MichalWidera.rql`, source in [`rql-vscode`](https://github.com/michalwidera/rql-vscode)). Its optional query plan preview uses `rql2svg` and `xretractor` from RetractorDB 0.1.15 or later on Linux, in WSL2, or in a container.
  - **Vim** uses `scripts/.vim/syntax/rql.vim` and `scripts/.vim/ftdetect/rql.vim` from `retractordb` for `.rql` files. Install them with `scripts/buildrdb.sh vimsyntax`, the `vimconf` CMake target, or by copying them to `~/.vim/`.
  - **bat / batcat** uses `scripts/sublime/retractorql.sublime-syntax` from `retractordb` (Sublime Text 3 format) for both extensions. Install it with `scripts/buildrdb.sh batsyntax` or manually.

  All three highlight RQL commands (`SELECT`, `DECLARE`, `RULE`, `LET`, `VAR`, `SET`), `?NAME` references, directives (`STORAGE`, `SUBSTRAT`, `ROTATION`), data types including `RATIONAL`, scalar functions, aggregates, comments, strings, and numbers. VS Code also recognizes `LOOP`, `BFILE`, `TFILE`, and `INT` from 0.1.15. Vim and `bat` still need updates for those tokens. The chapter compares these definitions with those used in the HTML, PDF, and EPUB editions of this book.

- **[Command-Line Options](command-line-options/)**

  Options and examples for `xretractor`, `xqry`, `xtrdb`, and [`rql2svg`](command-line-options/rql2svg.md), the tool for drawing query plans.

- **[Integration Tests](integration-tests.md)**

  The guide covers the 157 scenario directories with a `CMakeLists.txt` in **`test/IntegrationTest`** at revision `3802afbb`. It describes each scenario and maps `covers:` requirements to the RQL error catalog. Separate suites include GTest unit tests (`test/UnitTest`, which may also create files, child processes, and IPC objects), `rql2svg` tests (`test/Rql2svgTest`), script and optional monitoring API tests (`test/ScriptTest`, label `api` for the latter), Python binding tests (`api/python/tests/`, registered in `test/CMakeLists.txt` under `python`), repository checks in `test/CMakeLists.txt`, and research gates (`test/research_gate`, outside `ninja test`).

  Engine integration tests run the installed `xretractor`, `xqry`, and `xtrdb` binaries. With `RDB_RQL2SVG=ON`, `it_packaging` also runs `rql2svg -h`. Most directories receive one of sixteen `RDB_NAMESPACE` values, a private `TMPDIR`, and a CTest resource lock to prevent collisions between stream names, IPC objects, and working files during parallel runs. Tests of global identity, multiple servers, or leftover cleanup use `RUN_SERIAL`. The `it_provenance_guard` fixture checks binaries on `PATH` against build targets and current `test/IntegrationTest/` sources against the manifest generated at configuration time.

  In `build/Debug/`, use `ninja install && ninja test` for the ordinary suite (excluding `valgrind` and, with `RDB_WITH_API=OFF`, `api`). Select other suites or individual tests with `ninja test-valgrind`, `ninja test-api`, `ctest -L rql2svg`, or `ctest -R '^name$' -V`. Use `ctest -N` to list registered tests.

- **[Python and Jupyter API](python-jupyter-api.md)**

  Embedded-engine API, storage ownership, errors, NumPy/DLPack copies and devices.

- **[Integration history](embedded-integration-history.md)**

  C2/C3 material and design decisions, separate from the current API.

- **[Notebook and Colab acceptance](notebook-acceptance.md)**

  Local-module and installed-wheel smoke, plus separate Colab CPU/GPU acceptance.

</div>
