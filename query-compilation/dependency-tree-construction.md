# Dependency Tree Construction

The compiler builds the query plan as a directed dependency graph. A single source can feed several streams, so what we call a tree here can have multiple paths to the same node. An ad hoc query can extend the graph.

Data flows from sources declared with `DECLARE` through substrates and artifacts to the final outputs. The arrows in the diagrams point in the opposite direction. Each arrow leads from a result stream to one of its inputs.

Save the first example as `query5.rql`.

```rql
DECLARE a UINT STREAM core0, 0.1 TEXTFILE 'datafile1.txt'
SELECT str1[0] STREAM str1 FROM core0
```

To draw the dependency graph with a transparent background (Fig. 33), pass the compiler output to Graphviz `dot`.

```
$ xretractor -c query5.rql -d -p > out.dot && dot -Tsvg out.dot -o out.svg
```

For a full description of the `-d -f -s` flags and how to interpret the output - see [Compilation Debugging](compilation-debugging.md).

<figure><img src="../assets/dependencja_efemeryda_artefakt.svg" alt="The arrow from artifact str1 to source core0 shows a dependency. Both have interval 1/10."><figcaption><p>Fig. 33. Ephemeris–artifact dependency</p></figcaption></figure>

Let us add a second source declaration and another artifact.

```rql
DECLARE a UINT STREAM core0, 0.1 TEXTFILE 'datafile1.txt'
DECLARE a UINT STREAM core1, 0.1 TEXTFILE 'datafile2.txt'
SELECT str1[0] STREAM str1 FROM core0
SELECT str2[0] STREAM str2 FROM core0 + core1
```

The dependency graph for the set of queries above looks as follows (Fig. 34):

<figure><img src="../assets/dependencja_efemerydy_artefakty.svg" alt="str1 depends on core0, while str2 depends on both core0 and core1. All intervals are 1/10."><figcaption><p>Fig. 34. Ephemerides–artifacts dependency</p></figcaption></figure>

Let's build an additional node that depends on artifacts. The simplest way is to add the following query at the end:

```rql
SELECT str3[0] STREAM str3 FROM str1#str2
```

The graph changes shape:

<figure><img src="../assets/dependencja_efemerydy_artefakty_artefakty.svg" alt="Artifact str3 (interval 1/20, tail 1) depends on str1 and str2, which in turn depend on core0 and core1."><figcaption><p>Fig. 35. Ephemerides–artifacts–artifacts dependency</p></figcaption></figure>

In Fig. 35, `str3` depends on `core0` and `core1` through `str1` and `str2`. Following the arrows from `str3` to its inputs takes us from an interval of 1/20 s to 1/10 s. The direction of change depends on the operator. For instance, `core0-1` has interval 1 s even though `core0` has interval 1/10 s.

The parser reads the file sequentially. The compiler resolves stream dependencies later, so `SELECT` can refer to a stream defined further down. A missing stream or a dependency cycle causes compilation to fail. The [ordering rules](./) for `RULE`, `LET`, `VAR`, and `DEFAULT VOLATILE` still apply.

Attaching the following query to the dependency tree produces an additional substrate.

```rql
SELECT str4[0] STREAM str4 FROM (core1+core0)>2
```

A query attached this way will modify the dependency tree as shown in Fig. 36.

<figure><img src="../assets/dependencja_z_substratem.svg" alt="Artifact str4 (interval 1/10, origin 2) depends on the brown automatic substrate STREAM_ADD_core1_core0, which points to core0 and core1."><figcaption><p>Fig. 36. Dependency with a substrate</p></figcaption></figure>

The substrate is marked with a different color and an "Auto" label next to the time interval.

The dependency graph must be a directed acyclic graph (DAG). Attempting to define a stream that refers to its own results creates a cycle and results in a compilation error. The detection mechanism is described in the chapter [Loop Detection in Compilation](loop-detection.md).

> **ℹ️ Info**
>
> The `subquery` scenario checks compilation and DOT output for nested interleaves and shifts. See [Integration Tests](../appendices/integration-tests.md).
