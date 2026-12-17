# Algebraic Expressions

The defined algebra entails the possibility of defining algebraic expressions. Typical algebraic expressions over the set of rational numbers are material covered in elementary school. Algebraic expressions in RetractorDB occur in two forms. In the field list of the SELECT command, we have the typical expressions familiar from school. In the argument list of the SELECT command's FROM clause, we have an algebraic expression built on the newly defined algebra.

This means that in the field list after the SELECT clause, the plus operator means one thing, while in the FROM clause it means something else entirely. An innocent-looking query from the definition combines two entirely different worlds and concepts: one, an algebra based on numbers; the other, based on regular time series.

Example. As an example, we present an algebraic expression built over the set of regular time series (hereafter called streams). Assume the existence of two streams: A(a<sub>1</sub> int, a<sub>2</sub> int),1 and B(b<sub>1</sub> int),½ - where,

* A denotes a stream containing, in each record, two fields of type int - a<sub>1</sub> and a<sub>2</sub> - arriving once per second, and
* B contains, in each record, a field of type int named b<sub>1</sub> arriving twice per second.

The algebraic expression C=A+B creates a data stream with fields C(a<sub>1</sub> int, a<sub>2</sub> int, b<sub>1</sub> int),½.

To interleave a data stream, sets A and B should have the same data schema. Let's assume, then, that there is a stream D(d<sub>1</sub> int),1 - arriving, like stream A, once per second.

Interleaving `E = B # D` produces a stream E with one int field e<sub>1</sub>. The [definition of interleaving](algebra-of-regular-time-series.md) gives an interval of (½·1)/(½+1) = ⅓ s.

For streams defined this way, the following expression is still valid:

```
F=((B#D)+A)>2
```

And such expressions may appear as valid, with respect to the developed time-series algebra, in the body of a query.

## Further examples

In the following examples I use the same streams A, B, and D and the results `C = A + B` and `E = B # D`. At the end of the chapter I match these expressions to the `FROM` clauses in integration tests.

Interleaving the result of an interleave:

```
G=E#D
```

E and D each have one int field, with intervals of ⅓ s and 1 s respectively. The interleaving formula gives G an interval of (⅓·1)/(⅓+1) = ¼ s. The result of one operation is itself a stream and can serve as an operand of the next.

Sum of three streams:

```
H=A+B+D
```

Summation joins tuples, so the result schema is the concatenation of the schemas, and the rate is dictated by the fastest component: H(a<sub>1</sub> int, a<sub>2</sub> int, b<sub>1</sub> int, d<sub>1</sub> int),½.

Sum with a shifted component, and a shift of an interleaving argument:

```
I=D+((A+B)>1)
J=(B>1)#D
```

Shifting a sequence changes which sample we read and preserves the stream interval. Thus I has an interval of min(1,½) = ½ s and J has the same interval as E, namely ⅓ s.

De-interleaving:

```
K = E & 1
L = E % 1/2
```

To recover the left component B, supply the interval of the right component D after `&`. K reproduces the records of B at intervals of (⅓·1)/(1−⅓) = ½ s. To recover D, supply the interval of B after `%`. L reproduces D at intervals of (⅓·½)/(½−⅓) = 1 s. Both arguments exceed the interval of E, which is ⅓ s.

Difference:

```
M=C-1
```

The sum `C = A + B` has an interval of ½ s. With a target interval of 1 s, the difference selects records 0, 2, 4, … of C. Each record of M retains all three fields. The first two fields reproduce successive records of A, and the third contains every other record of B. To recover A alone, select only the first two fields in `SELECT`.

Aggregation and serialization:

```
N=A@(1,4)
P=A@(1,-4)
R=A@(2,2)
S=(A@(2,2))@(1,1)
```

N creates a sliding window of width 4 shifted by one element, P - thanks to its negative width - builds the same windows mirror-imaged, R creates disjoint windows (hop equal to the width). Expression S shows that the result of an Agse operation can be the argument of another Agse operation.

All of the above forms can be combined into arbitrarily complex expressions - like F=((B#D)+A)>2 from the example above - as long as the data schemas of the arguments satisfy the requirements of the respective operations.

## Coverage of examples in integration tests

These examples come from `test/IntegrationTest` in the RetractorDB repository. Stream names and intervals may differ in the tests.

| Expression from this chapter | Form in the test | Integration test |
|---|---|---|
| C=A+B (sum) | `s1+s2`, `core0+core1` | `IntegrationTest/issue167_dedup_positive`, `IntegrationTest/Data` (all-operators) |
| E=B#D (interleaving) | `core0#core1` | `IntegrationTest/operations`, `IntegrationTest/Data` (all-operators) |
| G=E#D (cascaded interleaving) | `(s1#s2)#s3`, `s1#s2#s3` | `IntegrationTest/issue167_triarg` |
| H=A+B+D (multi-argument sum) | `s1+s2+s3`, `s1+s2+s3+s4` | `IntegrationTest/issue167_triarg` |
| I=D+((A+B)>1) | `s3+((s1+s2)>1)` | `IntegrationTest/issue167_dedup_cascaded` |
| J=(B>1)#D and (B#D)>1 | `(core1>1)#core2`, `(core1#core2)>1` | `IntegrationTest/subquery` |
| `K=E&1`, `L=E%1/2` (de-interleaving) | `c&1/8`, `c%1/16` after `sa#sb` | `IntegrationTest/deinterleave_roundtrip` |
| M=C−1 (difference) | `core0-1/2` | `IntegrationTest/Data` (all-operators) |
| shift of a sum, as in F | `(s1+s2)>1`, `(core0+core1)>5` | `IntegrationTest/issue167_dedup_field_names`, `IntegrationTest/issue56_timeshift` |
| N=A@(1,4), P=A@(1,−4), R=A@(2,2) | `core1@(1,4)`, `core1@(1,-4)`, `core1@(2,2)` | `IntegrationTest/agse1` (further hop/width variants: `agse2`, `agse3`) |
| S=(A@(2,2))@(1,1) (cascaded Agse) | `signalText3@(1,1)` | `IntegrationTest/agse1` |

What each test verifies depends on the scenario. For example, `subquery` compares the plan listing and DOT graph with reference files. The `deinterleave_roundtrip` test runs the plan, checks the interleaved records against the expected sequence, and compares each recovered stream with a prefix of its input.
