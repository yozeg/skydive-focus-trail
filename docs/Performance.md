# Performance review for 1.8.1

The longest operation in this test was preparing a weekly brief on a large board. Looking up each card once reduced the median from **41.0 ms to 6.1 ms**. On a board with 40 tasks the same change saved about 0.2 ms. Copying the entire open task list on that smaller board was effectively unchanged.

## What was measured

The comparison used an Apple Silicon Mac running macOS 27.0.1, Swift 6.4.4 in Swift 5 mode with `-O`, and PostgreSQL 16.6. Each side ran on the same machine with synthetic input. The earlier implementation was the 1.8.0 core. The weekly comparison isolated the change to weekly ranking in 1.8.1.

All entries are milliseconds. Lower is faster. The two values in each cell are the median and the 95th percentile.

| Operation | Input | Before | After |
| --- | --- | ---: | ---: |
| Build open task context | 40 tasks | 0.340 / 0.482 | 0.347 / 0.378 |
| Build open task context | 2,500 tasks | 35.963 / 37.254 | 19.629 / 19.853 |
| Copy one task by ID | 40 tasks | 0.077 / 0.112 | 0.008 / 0.012 |
| Copy one task by ID | 2,500 tasks | 3.336 / 3.509 | 0.009 / 0.023 |
| Rank and format 24 weekly cards | 40 tasks | 2.403 / 2.748 | 2.208 / 2.574 |
| Rank and format 24 weekly cards | 2,500 tasks | 40.985 / 41.840 | 6.094 / 6.502 |
| Prepare return and other rows | 40 tasks | 0.095 / 0.118 | 0.006 / 0.012 |
| Prepare return and other rows | 2,500 tasks | 6.800 / 6.996 | 0.494 / 0.552 |
| Refresh the active session | 1,500 sessions × 24 task entries | 0.702 / 0.741 | 0.042 / 0.044 |
| Parse and commit four commands | 50 batches after warmup | 0.682 / 0.840 | 0.646 / 0.773 |

These are local costs. They exclude clipboard access, window drawing, model inference, network traffic and time spent controlling another application. Row preparation models just the data operations. The two context measurements are separate. The full handoff may need both. Treat small differences and short-run percentiles as indicative. A real SkyDive session and frame profiling remain separate tests.

## Reproduce the measurements

From a checkout with the [build prerequisites](../README.md#install), run the following commands.

```sh
Tools/swift-build -O Tests/Performance.swift -o .build/performance
.build/performance
Tools/swift-build -O Tests/SkyLatency.swift -o .build/latency
.build/latency
```

- [Performance.swift](../Tests/Performance.swift) uses four warmups. It measures 41 small and 13 large context builds, 13 weekly builds per size and 31 samples for other operations. The context stress case links every interrupted item to the same focus. The single ID is at the end of the input. Weekly cards alternate between unmatched suggestions and links near the end. The partition case marks roughly 80% complete. The timer case reuses 120 distinct task IDs.
- [SkyLatency.swift](../Tests/SkyLatency.swift) creates its own temporary PostgreSQL cluster. Five warmups precede 50 measured batches. Both runs recorded the expected two switches and four correctly attributed notes in every batch. The test exits on a mismatch.
- The printed check values agreed across each comparison. These counters check output sizes and selected values. [Checks.swift](../Tests/Checks.swift) checks content, order and isolation separately. The public history begins at 1.8.1. Reproducing the earlier timings also requires the earlier core.

## Changes and tradeoffs

1. **Weekly handoff** · [Weekly.swift, lines 130–161](../Sources/Weekly.swift#L130-L161). The comparator searched the board and recalculated activity while sorting. Each card now keeps its match, updates and rank only for this call. For C cards and N tasks, worst-case board comparisons fell from O(C log C × N) to O(C × N) plus O(C log C) sorting. Activity is bounded at 72 updates and cards at 24. Matching still uses the same ID, title and weekly key rules. Stable ties, changed plans, completed tasks and expired evidence have regression coverage. Low risk.
2. **Task context** · [Commands.swift, lines 199–232](../Sources/Commands.swift#L199-L232). With A open tasks, repeated destination searches could cost O(A²). A set built from exactly the visible titles gives expected O(A) membership work and O(A) temporary space, in addition to sorting, string lengths and output. A row request searches by unique ID in O(N) time instead of sorting the full board. Tests cover repeated titles, archived IDs and out-of-scope destinations. Keeping the index local prevents data from following a user into another list. Medium risk because of scope.
3. **Panel and strip** · [Panel.swift](../Sources/Panel.swift#L145-L230) and [Model.swift](../Sources/Model.swift#L97-L104). Multiple full sorts became one pass and one open-task sort per view evaluation, O(N + A log A). The [archive](../Sources/Panel.swift#L335) sorts only matching completed rows. Ordering still uses phase, descending timestamp and ascending ID. Task identity and native button actions are unchanged. With every task open the sorting bound remains O(N log N). Low risk.
4. **Session clock** · [Sessions.swift](../Sources/Sessions.swift#L132-L165), [App.swift](../Sources/App.swift#L749-L755) and [SessionView.swift](../Sources/SessionView.swift#L57-L60). Each tick previously reduced S sessions with H historical entries, O(S + H). A report retains closed totals for U distinct tasks and adds the current L entries once. The upper bound is O(S + U + L) with Swift copy-on-write. The extra retained totals cost O(U). A changed session reloads the report. The cache stays out of API responses and storage. Tests cover repeated ticks, mismatched IDs, zero rows with full totals and list switches. Floating point additions may round differently below display precision. Medium risk.
5. **Socket input** · [LocalAPI.swift](../Sources/LocalAPI.swift#L94-L112). Searching each new chunk once replaces scanning the entire growing buffer after each read. For B bytes in K chunks the bound drops from O(B × K) to O(B). The existing peer check, 65,536-byte cap and single-line protocol remain. [API.py](../Tests/API.py) exercises fragmented UTF-8, the size boundary and one request per connection. Low risk.

## Review coverage and remaining work

The complexity review covered SwiftUI, AppKit, Swift model code, the PostgreSQL adapter, tests and Python helpers. The strict scanner analyzed 38 files in each of two passes. The passes resolved the conditional application code for release and QA separately and included the two Python executables without filename extensions. The compiler also built the actual source configurations. Shell scripts were checked with `bash -n`.

The scanner produced 99 leads per configuration, including test code. The two high-confidence application hits check a fixed alphabet of command prefixes. The third concerns a six-label test fixture. The flagged sort inside a test loop formats a failure message. These costs do not justify another maintained index.

The dashboard still reads all sessions for all-time totals, even when the caller asks for zero detail rows. A future test should time loading large histories separately from refreshing the clock. The dashboard also sorts visible rows and formats dates. Profile actual SwiftUI updates and allocations before retaining more derived data. Recheck locale changes, list privacy and memory use if those results are cached. The [release checklist](Release-checklist.md) lists the build and UI checks.
