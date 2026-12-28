# Test isolation: which tests interfere, and through what

Open item, 29 December 2026. The suite's files are not isolated: a test that
passes alone can error when it runs beside others, and a suite whose results
depend on the company a test keeps cannot be the evidence for a release.

## What was seen

- `test/excel_workbook_flow_test.dart :: clean device imports two independent
  unapproved months without typing` - **errored inside a multi-file chunk** and
  **passes 5/5 in 13 s when run alone**. Measured twice: the error in the chunk,
  the pass on its own.
- This is not a "flake". A flake is a test that is unreliable against itself. A
  test that is reliable alone and unreliable in company is telling us the files
  share something they should not.

## Where to look first

The shape of the answer is in the names: the suspects are the tests that write
or read **workbook and import paths** - a temp directory, a file name, a
download folder - because that is the shared resource those files have in
common. Candidates, from the same alphabetical run:

- `import_local_workbook_test.dart`
- `import_mapping_test.dart`
- `import_reader_test.dart`
- `import_real_shapes_test.dart`
- `import_roundtrip_test.dart` (also the slowest single file, ~52 s)
- `import_synthetic_workbook_test.dart`
- `excel_workbook_flow_test.dart`
- `export_*` tests, which write the same kind of file

## How to answer it (not yet run)

1. Run each suspect alone and record its verdict and time.
2. Run the suspect set together, in the suite's own order, and record verdicts.
3. Run the suspect set in reverse order. A verdict that follows the ORDER is a
   shared path; a verdict that follows the company but not the order is a shared
   process-wide resource (a port, a static, a singleton).
4. For each interference found, name the resource in the test itself, or give
   each test its own (a unique temp directory per test), so the suite can be
   trusted in any order.

## The rule until then

No failure this harness caused may appear in the four lists. A test that can
only be trusted alone is run alone, and the lists say so beside its name.
