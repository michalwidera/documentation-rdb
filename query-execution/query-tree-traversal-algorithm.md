# Query Tree Traversal Algorithm

## General overview

The query-tree traversal algorithm is carried out by two cooperating components: `dataModel` (processing logic) and `executorsm` (the time loop and IPC). Before entering the main loop, the system performs a **zero step**, after which it iterates cyclically over the minimal set of time intervals (Fig. 42).

```mermaid
%% pdf-height: 55%
%%{init: {"markdownAutoWrap": false}}%%
flowchart TD
    A([Initialization]) --> B
    B["processZeroStep()<br/>BINFILE and TEXTFILE: bootstrapDeclaration()<br/>Broadcast file declarations"] --> C
    C["TimeLine::getNextTimeSlot()<br/>Determine the next time slot"] --> W
    W["rtAbsoluteSleep()<br/>Wait for the deadline: anchor + slot time"] --> V
    V["DEVICE: snapshot of due sources under the epoch lock<br/>awaitRecords() outside model locks"] --> D
    D["collectAwaitedStreams()<br/>Under epoch and core locks: dueMask_ and dueNames_"] --> E
    E["dataModel::processRows(dueMask_, currentTimeSlot)<br/>Pass 1: declarations - bootstrap and DEVICE publication<br/>Pass 2: non-declarations - computation and write<br/>Pass 3: file declarations - read for the next slot"] --> F
    F["broadcast(dueNames_, formatRow)<br/>Boost IPC queues to xqry clients<br/>Release the epoch lock"] --> C
```

_Fig. 42. The query tree traversal algorithm – general overview_

***

## Data structure: qTree

`qTree` (`src/retractor/lib/qTree.cpp`) extends `std::vector<query>` and is a **vector of topologically sorted queries**. Sorting is done via DFS over the dependency graph built from `query.getDepStream()` (Fig. 43).

```mermaid
%%{init: {"markdownAutoWrap": false}}%%
graph TD
    A["A (DECLARE)<br/>rInterval=1/3"] --> B["B<br/>SELECT FROM A<br/>rInterval=1/3"]
    A --> D["D<br/>SELECT FROM A,B<br/>rInterval=1"]
    B --> C["C<br/>SELECT FROM B<br/>rInterval=1/2"]
    B --> D
```

_Fig. 43. Example dependency graph for qTree_

After the topological sort, the order in the vector is: `[A, B, C, D]`. Query C, which depends on B, always ends up after B in iteration - this guarantees correctness of the computations.

The `getAvailableTimeIntervals()` method extracts the unique `rInterval` values from all queries (excluding compiler directives and zero values) - the result is the input to the `TimeLine` constructor.

***

## The minimal time grid: TimeLine / CRSMath

`TimeLine` (`src/retractor/lib/CRSMath.cpp`) manages rational time intervals. The constructor reduces the set of intervals - removing multiples and keeping those that provide distinct deadlines:

```
Input: {1/2, 1, 4}  →  Output: {1/2}
(1 = 2 × 1/2, so redundant; 4 = 8 × 1/2, so redundant)

Input: {1/2, 1/3}  →  Output: {1/2, 1/3}
(neither is a multiple of the other)
```

From the retained intervals it computes a common tick as the GCD of the numerators divided by the LCM of the denominators. It represents each interval as an integer number of these ticks. `getNextTimeSlot()` uses the interval counters to choose the earliest deadline and returns the logical time as a fraction with an `int64` numerator and denominator. The diagram below illustrates the slots for deltas `{1/2, 1/3}` and the active queries in each of them (Fig. 44):

```mermaid
%% pdf-width: 100%
timeline
    title Time slots for deltas {1/2, 1/3}
    section t = 1/3
        A (rInterval=1/3) : B (rInterval=1/3)
    section t = 1/2
        C (rInterval=1/2)
    section t = 2/3
        A (rInterval=1/3) : B (rInterval=1/3)
    section t = 1
        A (rInterval=1/3) : B (rInterval=1/3) : C (rInterval=1/2) : D (rInterval=1)
    section t = 4/3
        A (rInterval=1/3) : B (rInterval=1/3)
    section t = 3/2
        C (rInterval=1/2)
```

_Fig. 44. The minimal time grid for deltas {1/2, 1/3}_

`isThisDeltaAwaitCurrentTimeSlot(inDelta)` uses an exact divisibility test. It returns `true` when the current time is an integer multiple of the query interval.

### Timeline horizon

The horizon is the last permitted logical time of the plan. It is at most `INT_MAX × Δ_min`, where `Δ_min` is the shortest interval across the full plan, including substrates. For `1/48000` s this is about 12 hours and 26 minutes of logical time. The horizon can fall earlier if more ticks of the common time base, the numerator of the rational time value, or the deadline in milliseconds would exceed `int64` range. If the common time base is unrepresentable, execution stops with a timeline error.

Before starting a plan, check its horizon with `xretractor -c --horizon plan.rql`. While it is running, `xqry --horizon` gives the remaining time, horizon, current logical position, and stream with the shortest interval. With `--no-clock`, the report still uses the logical time of the data. See [xqry](../appendices/command-line-options/xqry.md#plan-horizon---horizon).

When the next slot would fall past the horizon, the default `timing.horizon = "stop"` exits with code `1` and logs the stream and the limit. If the system service successfully clears its plan file, it comes back without an active plan. With `timing.horizon = "restart"`, the engine starts a new epoch from the plan text accepted at the start of the current epoch. The timeline returns to zero, file sources reopen from the beginning, variables are initialized again, and ad hoc statements and old subscriptions expire as they do on reset. If the timeline cannot produce even the first slot, execution ends with an error in either mode. See [xretractor configuration](../appendices/command-line-options/xretractor.md#configuration-file-toml).

***

## The zero step: `processZeroStep()`

Before entering the `executorsm::run()` loop, `dataModel::processZeroStep()` is called. It processes **file declarations only** (`BINFILE` and `TEXTFILE`):

```cpp
for (const auto &q : coreInstance_)
    if (q.isDeclaration() && q.kind != sourceKind::device)
        bootstrapDeclaration(q);
```

`bootstrapDeclaration()` switches the buffer from `empty` to `flux`, calls `revRead(0)` and `fire()`, then checks the `armed` state. After the zero step, the file declaration's record is in `outputPayload`, ready for consumers. File declarations are broadcast under the same epoch lock.

`DEVICE` has no zero step or broadcast in this phase. Its first record enters the model only at the start of its first due slot, before dependent queries are computed. A file declaration added ad hoc is initialized before consumers in its first due slot, since it did not participate in the zero step.

***

## The main loop: filtering and processing

### Slot schedule

Before processing a slot, the loop waits for its deadline \\(T_k = T_0 + t_k\\). \\(T_0\\) is the epoch anchor, read from the monotonic clock (`CLOCK_MONOTONIC`) just before the first slot, and \\(t_k\\) is the logical time of the slot returned by `TimeLine::getNextTimeSlot()`. The loop sleeps only for the time remaining until the deadline (`rtAbsoluteSleep()`), in every clocked mode - with the `--realtime` option and without it. The deadline is derived anew from the rational axis of the plan with millisecond precision: the fraction of a millisecond is truncated in each deadline separately, so the rounding error does not add up.

- **The work time of a slot does not shift the schedule.** Computation, rules, and waiting for a `DEVICE` source use part of the period. As long as they fit in the period, the next slot starts at its deadline and the delay does not grow.
- **A temporary delay is made up.** If a slot ends after the deadline of the next one (e.g. a long wait for a `DEVICE` or a `DO SYSTEM` rule), the overdue slots are processed in order and without sleeping until execution catches up with the schedule. The loop then sleeps again until the deadlines of the original grid. No slot or record is skipped, and the processing order does not change.
- **Sustained overload is not hidden.** When the average work time of a slot exceeds its period, the backlog grows without bound: all slots are still computed, in the same order, but later and later relative to their deadlines. The anchor is never moved, so the delay stays visible (e.g. in the `wake_lag_ns` probe). Execution catches up only once the work of the slots again fits in the period with a margin.
- **Suspending the process leaves a backlog.** A process resumed after `SIGSTOP` immediately processes the overdue slots in bursts. On Linux `CLOCK_MONOTONIC` does not advance while the system is suspended; on macOS it does, so there a machine sleep also leaves a backlog to make up.

The anchor belongs to the plan epoch. Accepting a new plan (`xqry --reset`) builds a new time axis and reads a new anchor, so the new epoch does not inherit the backlog of the previous one. An ad hoc import does not rewind the axis: new intervals join the current axis from their first occurrence after the current slot, and their deadlines count from the same anchor.

The `TIMEOUT` deadline of a `DEVICE` source counts from the actual wake-up of the slot, not from its deadline. In `--no-clock` mode the loop does not sleep at all. The `--realtime` option does not change the schedule; it only adds `SCHED_FIFO` scheduling, memory page locking, and CPU affinity (see *Command-Line Options - xretractor*).

A stop signal (`SIGINT`, `SIGTERM`, `SIGHUP`) that interrupts the loop's sleep ends the run before the slot whose deadline has not yet come. A sleep interrupted in any other way is resumed until the same deadline, without determining a new period. On Linux a signal sent to the process interrupts the loop's sleep; on macOS it may reach the communication thread, and then, as with `xqry -k`, the run ends only after the current period.

> **_NOTE:_** The slot schedule is covered by the `slot_schedule` integration test and by the `ut_executor_rt` unit test.

### Query filtering: `collectAwaitedStreams()`

For the current slot, `executorsm::collectAwaitedStreams()` builds two parallel representations of the due queries:

```cpp
dueMask_.assign(coreInstancePtr->size(), 0);
dueNames_.clear();
std::size_t position = 0;
for (const auto &q : *coreInstancePtr) {
    if (tl.isThisDeltaAwaitCurrentTimeSlot(q.rInterval)) {
        dueMask_[position] = 1;
        dueNames_.emplace_back(q.id);
    }
    ++position;
}
```

`dueMask_` is a vector of `char` with the length of the entire plan: an element equal to 1 marks the due query at the same position in `qTree`. `dueNames_` is a vector of `std::string_view` containing the names of those queries, used for broadcasting. Both vectors retain their capacity between slots.

The mask must describe **the same plan layout** that `processRows()` will process. It is therefore built under locks acquired in the order `plan_epoch_mutex`, then `core_mutex`; the epoch lock remains held through slot computation and broadcasting. An ad hoc import can change the plan's topological order, so building the mask before acquiring the epoch lock would violate this invariant. Epoch protection also preserves the lifetime of the name views.

### Processing: `processRows(dueMask, currentTimeSlot)`

`dataModel::processRows(std::span<const char> dueMask, currentTimeSlot)` acquires `core_mutex`, checks the mask length, and refreshes the instance-handle table when `qTree::planRevision()` changes. The handles correspond to positions in the plan, eliminating repeated name lookups during slot computation. Instances are stored in `qSet` through `std::unique_ptr`, so changes to the map layout preserve their addresses.

Before calling `processRows()`, the executor takes a snapshot of due `DEVICE` sources under a short epoch lock, then calls `rdb::awaitRecords()` **outside model locks**. Waiting fills the accessors' private buffers; data is published to the model only in `processRows()`.

The function performs **three passes** over the plan, considering only positions marked in the mask (Fig. 45):

```mermaid
%% pdf-width: 100%
%% pdf-height: 85%
%%{init: {"htmlLabels": false, "flowchart": {"wrappingWidth": 260, "nodeSpacing": 20, "rankSpacing": 20, "padding": 10}}}%%
flowchart LR
    subgraph P1["Pass 1"]
        direction TB
        S([processRows - dueMask]) --> D
        D["Due declarations<br/>Bootstrap sources in the empty state<br/>DEVICE: publish the current slot's record"]
    end

    subgraph P2["Pass 2"]
        direction TB
        N["Due non-declarations<br/>Topological order"] --> X0
        X0{"Have origin and tail elapsed?<br/>Are inputs available for the first ad hoc record?"} -->|yes| X1
        X0 -->|no| X5([skip query])
        X1["constructInputPayload()<br/>builds input data from FROM"] --> XW
        XW["computeWindowAggregates()<br/>reduces history for SELECT windows"] --> X2
        X2["constructOutputPayload()<br/>evaluates SELECT expressions"] --> X3
        X3["write()<br/>write to disk or memory"] --> X4
        X4["constructRulesAndUpdate()<br/>evaluates RULE clauses"]
    end

    subgraph P3["Pass 3"]
        direction TB
        F["Due file declarations in the armed state<br/>flux, revRead(0), fire()<br/>Read the record for the next due slot<br/>DEVICE is skipped"] --> E([end])
    end
    P1 --> P2 --> P3
```

_Fig. 45. The processRows algorithm - three processing passes_

`DEVICE` records are published before the current slot's consumers. File declarations advance to the next record only after consumers, and only in slots due for that source. A query marked in the mask may still emit no result because of its tail or logical origin (`origin`).

### Record-history windows in the SELECT list

If a query contains `MIN`/`MAX`/`AVG`/`SUMC(expression : W)`, `computeWindowAggregates()` runs after the `FROM` payload has been built but before output fields are evaluated. For logical index `n`, it reads records `n-(W-1)` through `n` from the named source. A bare field takes the direct flat-slot path; a general expression is evaluated separately against each historical payload.

NULL values are skipped, and a window with no present value stores NULL for all four statistics. Groups with the same source, expression program, and width share one history scan. Their results go to `streamInstance::windowValues` and become ordinary operands of `constructOutputPayload()`, so expressions such as `2*MIN(a : 5)+1` and `null2zero(AVG(a+b : 5))` are valid.

***

## Broadcasting results: `broadcast()`

After every `processRows()`, `broadcast(dueNames_, formatRow)` is called while the epoch lock is still held - the algorithm is shown in Fig. 46:

```mermaid
%% pdf-width: 85%
%% pdf-height: 60%
%%{init: {"markdownAutoWrap": false, "flowchart": {"nodeSpacing": 25, "rankSpacing": 30, "padding": 6}}}%%
flowchart TB
    A([dueNames_]) --> B["printRowValue()<br/>serialize into a<br/>Boost property_tree"]
    B --> C{{"clients subscribed<br/>to the stream?"}}
    C -->|none| H([skip])
    C -->|yes| D["queue brcdbr&lt;id&gt;<br/>try_send(data)"]
    D --> E{{"queue full?"}}
    E -->|no| F([sent])
    E -->|"yes - no<br/>receiver"| G["remove the queue<br/>remove id2StreamName_"]
```

_Fig. 46. The broadcast algorithm – distributing results via Boost IPC_

`printRowValue()` builds a structure with the stream name, field count, values, and a null bitmap, serializes it in Boost info format, and sends it via a `boost::interprocess::message_queue`.

***

## Full example: queries A, B, C, D for deltas {1/2, 1/3}

Fig. 47 shows the selection of due queries and the phase order for the plan `[A, B, C, D]` from the graph in Fig. 43. A is a file source with interval `1/3`. The diagram describes the schedule; actual result emission also depends on the query's tail and logical origin.

```mermaid
%% pdf-width: 85%
%% pdf-height: 65%
%%{init: {"markdownAutoWrap": false, "sequence": {"mirrorActors": false, "messageMargin": 22, "boxMargin": 6}}}%%
sequenceDiagram
    participant TL as TimeLine
    participant ES as executorsm
    participant DM as dataModel
    participant IPC as Boost IPC

    ES->>DM: processZeroStep()
    DM->>DM: A: bootstrapDeclaration() [armed]
    ES->>IPC: broadcast(A)

    TL-->>ES: nextSlot = 1/3
    ES->>DM: processRows([1,1,0,0], 1/3)
    DM->>DM: Pass 2: B, if origin and tail have elapsed
    DM->>DM: Pass 3: A reads the next record
    ES->>IPC: broadcast(A, B)

    TL-->>ES: nextSlot = 1/2
    ES->>DM: processRows([0,0,1,0], 1/2)
    DM->>DM: Pass 2: C, if origin and tail have elapsed
    Note over DM: A is not due - no read
    ES->>IPC: broadcast(C)

    TL-->>ES: nextSlot = 2/3
    ES->>DM: processRows([1,1,0,0], 2/3)
    DM->>DM: Pass 2: B, if origin and tail have elapsed
    DM->>DM: Pass 3: A reads the next record
    ES->>IPC: broadcast(A, B)

    TL-->>ES: nextSlot = 1
    ES->>DM: processRows([1,1,1,1], 1)
    DM->>DM: Pass 2: B, C, D in topological order
    Note over DM: Each query checks origin and tail
    DM->>DM: Pass 3: A reads the next record
    ES->>IPC: broadcast(A, B, C, D)
```

_Fig. 47. Processing schedule for queries A, B, C, D with deltas {1/2, 1/3}_

The names next to `broadcast` denote its `dueNames_` argument, rather than a guarantee that each query sends a record. The dependency tree determines computation order in pass 2, and the intervals determine the mask of active nodes. When A is a `DEVICE` source, it skips the zero step, waits for data before computation of a due slot, and publishes the record in pass 1; pass 3 then skips it.

***

## Algebraic realization - tying the code to the equations

The key parts of the algorithm implement equations from [the algebra of regular time series](../mathematical-foundations/algebra-of-regular-time-series.md) and [the formal proofs](../mathematical-foundations/formal-foundations-and-proofs.md).

### Read maps in `SOperations.hpp`

The functions in `src/include/SOperations.hpp` determine which source record a given output record reads:

| Operator | Symbol | Function in code |
|---|---|---|
| Interleaving | φ | `Hash(deltaA, deltaB, i, retPos)` |
| Left-hand de-interleaving | Θ | `Div(deltaA, deltaB, i)` |
| Right-hand de-interleaving | ∼Θ | `Mod(deltaA, deltaB, i)` |
| Difference | δ | `Subtract(deltaSource, deltaTarget, i)` |
| Sum | Σ | `Add(deltaOut, deltaSrc, n)` |

The intervals are of type `boost::rational<int>`, but the maps do not divide them in that type. They multiply numerators and denominators in `__int128` and obtain the floor or ceiling with a single integer division. `Div` implements left-hand de-interleaving:

```cpp
const __int128 numerator   = (__int128{i} + 1) * deltaA.numerator() * deltaB.denominator();
const __int128 denominator = __int128{deltaA.denominator()} * deltaB.numerator();
return saturatedIndex(i + ((numerator + denominator - 1) / denominator));
```

\\[
a_{n} = c_{n+\left\lceil \frac{(n+1)\Delta_{a}}{\Delta_{b}} \right\rceil}
\\]

`Mod` implements right-hand de-interleaving:

```cpp
const __int128 numerator   = __int128{i} * deltaB.numerator() * deltaA.denominator();
const __int128 denominator = __int128{deltaB.denominator()} * deltaA.numerator();
return saturatedIndex(i + (numerator / denominator));
```

\\[
b_{n} = c_{n+\left\lfloor \frac{n\Delta_{b}}{\Delta_{a}} \right\rfloor}
\\]

`Hash` implements the test from the definition of interleaving: with \\(z = \Delta_{b}/(\Delta_{a}+\Delta_{b})\\) it checks whether \\(\left\lfloor iz \right\rfloor = \left\lfloor (i+1)z \right\rfloor\\). If so, the record comes from stream B; otherwise it comes from stream A. The `retPos` parameter receives the record's index in the selected stream.

The result is exact for every index from 0 to `INT_MAX`, because the computation never passes through `double` and the intermediate products fit in `__int128`. [Theorem 2](../mathematical-foundations/formal-foundations-and-proofs.md) requires this: floating-point rounding before the floor or ceiling breaks the assumptions of Fraenkel's theorem. An index above `INT64_MAX` is replaced with that limit; no record has such an index.

The window `@` (aggregation and serialization, Ψ) has no separate map. `dataModel` computes the position in the sequence of flattened source values, and `floorDiv()` from the same file, an integer division that rounds down, converts it to a record index.

### `TimeLine`: a time grid in integer ticks

The `TimeLine` constructor discards every interval that is an integer multiple of a smaller interval in the set. No slot is lost: every deadline of a discarded interval is also a deadline of a retained one.

Each retained interval is an integer number \\(k_{i}\\) of ticks of the common base \\(\tau\\). `getNextTimeSlot()` computes the next slot as:

\\[
t = \tau \cdot \min_{i} \left(m_{i} k_{i}\right)
\\]

where \\(m_{i}\\) is the number of the nearest deadline of interval \\(i\\). The method then increments the counter of every interval whose deadline falls at that time. Several intervals can therefore point to the same slot, but the slot appears on the grid once. The compared values are integers, so rounding error does not build up over time. The timeline ends at its [horizon](#timeline-horizon).

### `isThisDeltaAwaitCurrentTimeSlot()`: a divisibility test

```cpp
return slotsAt(ctSlot_, inDelta).has_value();
```

A query is due in the current slot if and only if \\(t_{\mathrm{slot}} / \Delta \in \mathbb{N}\\). `slotsAt()` checks this with the remainder of a division of numerator and denominator products in `__int128`. It returns the slot number when the remainder is zero, and no value otherwise.
