# Requirements in Code and Test Traceability

Requirements are recorded next to classes, structures, and functions in `///` comment blocks, for example in the [compiler class contract](https://github.com/michalwidera/retractordb/blob/dfcc42d2a5fee2efa0b531d682766e4b7b9b73bb/src/retractor/lib/compiler.hpp#L43). Each item has a stable, versioned identifier, such as `compiler.compiler.2~1`. Here, `compiler.compiler.2` identifies the requirement and `~1` its version. A change in meaning increments the version; an editorial correction does not. Existing identifiers are not renumbered when items are added or removed.

A test declares the relationship through a `covers:` comment containing complete, versioned identifiers. A unit test places it at the start of the GTest case body, for example:

```cpp
// covers: compiler.compiler.2~1
```

In integration tests, `# covers: ...` appears immediately above `add_test` in `CMakeLists.txt` or in the script executed by that CTest entry. A script marker declares that script's coverage; it does not automatically assign the same requirements to every test in the directory. For example, [it_window_aggregate](https://github.com/michalwidera/retractordb/blob/dfcc42d2a5fee2efa0b531d682766e4b7b9b73bb/test/IntegrationTest/window_aggregate/CMakeLists.txt#L12) names three requirements: `datamodel.data-model.7~1`, `streaminstance.stream-instance.4~1`, and `streaminstance.stream-instance.6~1`. [it_let_typed-value](https://github.com/michalwidera/retractordb/blob/dfcc42d2a5fee2efa0b531d682766e4b7b9b73bb/test/IntegrationTest/let_typed/run.sh#L2) declares its identifiers in the executed `run.sh`.

The relationship is many-to-many: one requirement may be checked by several unit and integration tests, and one scenario may cover several classes and requirements. For example, separate cases check `compiler.compiler.2~1` for unknown functions, invalid arity, and a reducer used as a field. A requirement identifier is not a CTest name: `ut_compiler` runs many `xparser.*` and `xcompiler.*` cases, whereas `it_window_aggregate` is a separate execution scenario.

[scripts/req-trace.py](https://github.com/michalwidera/retractordb/blob/dfcc42d2a5fee2efa0b531d682766e4b7b9b73bb/scripts/req-trace.py) reads declarations in `src/` and `api/` and markers in tests. It checks identifier syntax and uniqueness, requirement existence, matching versions in `covers:`, and the presence of declared coverage. A requirement may include an explicit `Nietestowalne:` (untestable) or `Kontrola strukturalna:` (structural check) justification exempting it from `covers:`. A `Zakres testow:` (test scope) description is not such an exemption. From the code repository root, run:

```bash
python3 scripts/req-trace.py
python3 scripts/req-trace.py --report
```

The second command prints a requirement-to-test matrix with declaration locations and the named tests. The check is also registered as `st_req_trace`; `st_req_trace_selftest` checks the error-detection mechanism itself. Changing a requirement version exposes stale references, prompting reassessment of tests against the new wording. A valid matrix establishes declaration consistency, not test execution or assertion completeness. Running the test is what checks observable behavior.
