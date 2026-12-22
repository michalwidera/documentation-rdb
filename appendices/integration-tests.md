# Tests and Verification

The engine has unit tests (`test/UnitTest`) and integration tests (`test/IntegrationTest`). Integration tests run the installed `xretractor`, `xqry`, and `xtrdb` programs, then compare their output with reference data or check the output files. Separate suites cover `rql2svg`, scripts, the monitoring API, and the Python binding.

## Running the tests

In the `build/Debug` directory of the engine repository:

```bash
ninja install && ninja test    # unit and integration tests
ninja test-valgrind            # memory checks on Linux
ninja test-api                 # monitoring API clients
ctest -R '^name$' -V           # a single test
ctest -N                       # list of registered tests
```

## Test supplement

Details for engine developers are in a separate supplement: [HTML](https://documentation.retractordb.com/tests/) and [PDF](https://documentation.retractordb.com/tests/retractordb-tests.pdf).

- [Running Tests and Test Suites](https://documentation.retractordb.com/tests/)
- [Valgrind and Sanitizers](https://documentation.retractordb.com/tests/valgrind-and-sanitizers.html)
- [Requirements in Code and Test Traceability](https://documentation.retractordb.com/tests/requirements-and-covers.html)
- [Test Map for the RQL Error Catalogue](https://documentation.retractordb.com/tests/rql-error-map.html)
- Scenarios: [execution and service](https://documentation.retractordb.com/tests/execution-scenarios.html), [newer regression](https://documentation.retractordb.com/tests/regression-scenarios.html), [compilation and offline](https://documentation.retractordb.com/tests/compilation-scenarios.html)

The supplement describes what the tests are meant to check. It is not a report of a test run: only running the tests confirms that a given engine version behaves as described.
