# Formal Foundations and Proofs

The chapter on the [algebra of regular time series](algebra-of-regular-time-series.md) defines the operators and their equations. This page presents their justification: the connection to covering-system theory and proofs of properties used to interpret and optimize query plans. The final [section on the connection to the implementation](#connecting-proofs-to-the-implementation) explains which properties have been formalized in Lean and how tests compare the model with C++ functions.

> **ℹ️ Info**
>
> The rational variant matters for the implementation. Beatty's theorem describes a partition for irrational parameters, while Fraenkel's generalization also admits rational parameters. The proofs below show that sample-position selection by interleaving and de-interleaving can be computed exactly in this domain, without floating-point approximations.


## Covering systems as the foundation

The literature on covering systems [\[4\]](../references.md#4) belongs to combinatorics and cryptanalysis within number theory. The problem under consideration is how to determine a partition of the set of positive natural numbers. We say that two sequences partition the set of positive natural numbers if the sets formed from the elements of these sequences have an empty intersection, and their union forms the set of positive natural numbers.

The basis for these considerations is the parameterized Beatty sequence. In its general form it is written using the floor function:

\\[
\mathcal{B}(\alpha ,\alpha ^{\prime }) := \left( \left\lfloor \frac{n-\alpha ^{\prime }}{\alpha }\right\rfloor \right) _{n=1}^{\infty }
\\]

This single definition generates an entire family of sequences. Partition results always concern a **pair** of its instances with different parameters: we write the pair as B(α, α′) and B(β, β′), where the second notation denotes the complementary term.

The parameters of this sequence have a clear geometric interpretation:

* α denotes the density of the sequence,
* 1/α denotes the slope,
* α′ denotes the offset,
* −α′/α denotes the y-intercept (the point where it crosses the y-axis).

The [Beatty](../references.md#1) theorem guarantees a partition of the set for irrational numbers. The [Fraenkel](../references.md#2) theorem is a generalization that - crucially for us - also allows rational numbers, provided five postulates are satisfied (quoted in the [introductory chapter](./)). An accessible proof of Fraenkel's theorem can be found in K. O'Bryant's paper _"Fraenkel's partition and Brown's decomposition"_ [\[23\]](../references.md#23).

The remainder of this page boils down to a single idea: showing that the stream operators are, in essence, machines generating Beatty sequences that partition (cover) the set of natural numbers.

## Tools: floor and ceiling properties

The proofs rely almost exclusively on the floor function (⌊x⌋ - the integer part) and the ceiling function (⌈x⌉ - the smallest integer not less than x). I therefore first present a set of identities that will be used repeatedly. Let x ∈ ℝ, and let C denote an integer:

\\[
\left\lfloor x\right\rfloor = \left\lceil x\right\rceil \iff x \in \mathbb{Z}
\\]

\\[
\left\lfloor x\right\rfloor + 1 = \left\lceil x\right\rceil \iff x \in \mathbb{R} \setminus \mathbb{Z}
\\]

The second of these identities carries over directly to Beatty sequences themselves. The ceiling variant of the sequence, B′<sub>α</sub>(n) = ⌈nα⌉, is - for irrational α - merely a shifted version of the floor variant:

\\[
B_{\alpha}^{\prime}(n) = \left\lceil n\alpha \right\rceil = \left\lfloor n\alpha \right\rfloor + 1
\\]

In the classical Beatty theorem, α is irrational, so nα is not an integer for any n > 0. The second identity therefore applies to every term: the ceiling variant raises each term of the floor variant by exactly 1. For rational α, nα can be an integer, in which case ⌈nα⌉ = ⌊nα⌋. The relationship must then be checked term by term. Part three of the proof of Theorem 2 (de-interleaving satisfies Fraenkel's postulates) performs this case analysis using gcd(a, b).

\\[
\left\lfloor x + C\right\rfloor = \left\lfloor x\right\rfloor + C
\\]

(the last identity holds for every C ∈ ℤ). Additionally, in analyzing the residue of the de-interleaving sequence we will use relationships tying the greatest common divisor (gcd) to the domain of the quotient a/b. For a, b ∈ ℕ<sub>>0</sub>:

\\[
\operatorname{gcd}(a,b) = b \iff \frac{a}{b} \in \mathbb{N}
\\]

and otherwise:

\\[
1 \leq \operatorname{gcd}(a,b) \leq \min(a,b)
\\]

These two cases disjointly cover the entire domain of interest to us - which will let us carry out a proof "by cases."

## Operators in formal notation

The operators introduced in the query language have their formal counterparts. The table below ties the formal notation (used in the proofs) to the symbols found in the [query language](../query-language-construction/):

| Operation | Formal symbol | Symbol in the query language |
| --- | --- | --- |
| Projection | π | field list after `SELECT` |
| Selection | σ | logical condition |
| Sum | Σ | `+` |
| Difference | δ | `-` |
| Interleaving | φ | `#` |
| Left and right de-interleaving | Θ, ∼Θ | `&`, `%` |
| Aggregation and serialization (AGSE) | Ψ | `@` |
| Shift | τ | `>` |

For the proofs to be self-contained, I restate two definitions I will refer to directly.

**Interleaving** φ(A, B) produces an output stream whose successive tuples are determined by the rule:

\\[
c_n=\left\\{
\begin{array}{cc}
b_{n-\lfloor nz\rfloor} & \lfloor nz\rfloor = \lfloor(n+1)z\rfloor \\\\
a_{\lfloor nz\rfloor} & \lfloor nz\rfloor \ne \lfloor(n+1)z\rfloor
\end{array}
\right. ,\qquad z=\frac{\Delta_b}{\Delta_a+\Delta_b},\qquad
\Delta_c=\frac{\Delta_a\Delta_b}{\Delta_a+\Delta_b}.
\\]

Two complementary formulas describe **de-interleaving** \\(C=\varphi(A,B)\\). Operator Θ (`&`) takes \\(\Delta_b\\) and recovers the left component A.

\\[
a_n=c_{n+\left\lceil (n+1)\Delta_a/\Delta_b\right\rceil},\qquad
\Delta_a=\frac{\Delta_c\Delta_b}{\Delta_b-\Delta_c},\qquad
0<\Delta_c<\Delta_b.
\\]

Operator ∼Θ (`%`) takes \\(\Delta_a\\) and recovers the right component B, called the residue below.

\\[
b_n=c_{n+\left\lfloor n\Delta_b/\Delta_a\right\rfloor},\qquad
\Delta_b=\frac{\Delta_c\Delta_a}{\Delta_a-\Delta_c},\qquad
0<\Delta_c<\Delta_a.
\\]

Invertibility applies to record sequences and their intervals. We determine [when records become available](operator-tails-and-observability.md#tails-of-phase-operators) separately for each output.

## Theorem 1: interleaving guarantees set coverage

> **✅ Note**
>
> **Theorem.** The interleaving operation guarantees sequential coverage of both index sets of the data streams that are its arguments: every element of stream A and every element of stream B is selected exactly once, in order, without gaps and without repetition.


**Proof.** Since 0 < z < 1, the increment

\\[
d_{n} := \left\lfloor \left( n+1\right) z \right\rfloor - \left\lfloor n z \right\rfloor
\\]

equals 0 or 1 for every n ≥ 0. The interleaving equation selects an element of stream B exactly at those steps where d<sub>n</sub> = 0 (the equality branch), and an element of stream A exactly at steps where d<sub>n</sub> = 1.

Consider the selection index for sequence B: x<sub>n</sub> = n − ⌊nz⌋. In a single step, x<sub>n+1</sub> − x<sub>n</sub> = 1 − d<sub>n</sub>: the index increases by exactly 1 at every step selecting from B, and otherwise remains unchanged. So if n < n′ are two consecutive steps selecting from B, then x<sub>n′</sub> = x<sub>n</sub> + 1. The first step selecting from B is n = 0, since 0 < z < 1 implies ⌊0⌋ = ⌊z⌋ = 0, i.e. d<sub>0</sub> = 0, and x<sub>0</sub> = 0. Selections from sequence B therefore use indices 0, 1, 2, … in order, without gaps or repetitions.

Symmetrically: the selection index for sequence A, i.e. ⌊nz⌋, increases by exactly 1 at every step selecting from A (d<sub>n</sub> = 1), and otherwise remains unchanged; at the first such step its value is 0 (all earlier steps have d = 0). The elements of sequence A are therefore also selected exactly once each, in order. ∎

## Theorem 2: de-interleaving satisfies Fraenkel's postulates

The theorem connects both sample-selection sequences in de-interleaving to Beatty sequences satisfying Fraenkel's postulates for rational parameters. It thereby establishes the exact inversion of interleaving.

> **✅ Note**
>
> **Theorem.** Let positive integers a and b represent the ratio of the component intervals \\(\Delta_a/\Delta_b=a/b\\). Up to the index alignment shown in the proof, both tuple-selection sequences are Beatty sequences satisfying Fraenkel's postulates for rational parameters. They therefore partition ℕ₀ := ℕ ∪ {0}, the set of indices of the interleaved stream. De-interleaving exactly inverts interleaving using rational arithmetic alone.


**Proof - part one (reduction to Beatty form).** The tuple-selection sequence for the de-interleaving residue (operator ∼Θ) has the form:

\\[
\left( n + \left\lfloor \frac{nb}{a} \right\rfloor \right) _{n=0}^{\infty }
\\]

Its initial term (n = 0) equals 0; the terms for n ≥ 1 form the Beatty part. For n ∈ ℕ, by the property ⌊x + C⌋ = ⌊x⌋ + C, we have n + ⌊nb/a⌋ = ⌊n + nb/a⌋, so we seek α, α′ such that:

\\[
\left( \left\lfloor \frac{n-\alpha ^{\prime }}{\alpha }\right\rfloor \right) _{n=1}^{\infty } = \left( \left\lfloor n\frac{a + b}{a} \right\rfloor \right) _{n=1}^{\infty }
\\]

Reading off the slope and the offset: with a shift of α′ = 0 we obtain α = a/(a+b), and the selection sequence restricted to n ≥ 1 is exactly:

\\[
\mathcal{B}\\!\left( \frac{a}{a + b}, 0 \right) = \left( \left\lfloor n\frac{a + b}{a} \right\rfloor \right) _{n=1}^{\infty }
\\]

**Proof - part two (verifying the five postulates and determining the residue).** We check the postulates of Fraenkel's theorem in turn for α = a/(a+b), α′ = 0:

1. The value α = a/(a+b) for a, b > 0 is greater than zero and less than one.
2. The condition α + β = 1 is satisfied for β = b/(a+b).
3. For α′ = 0 the postulate is equivalent to postulate 1.
4. The postulate is vacuous, since α is a rational number.
5. The smallest number q for which qα ∈ ℕ is q = (a+b)/gcd(a,b); then the condition 1/q ≤ α + α′ = α is satisfied, and the condition ⌈qα′⌉ + ⌈qβ′⌉ = 1 with α′ = 0 forces ⌈qβ′⌉ = 1, i.e. 0 < β′ ≤ gcd(a,b)/(a+b). Every admissible value generates the same sequence (the complement of the sequence B(a/(a+b), 0) in ℕ is unique); we take β′ = gcd(a,b)/(a+b).

The sequence complementing B(a/(a+b), 0) in the sense of Fraenkel's postulates is therefore:

\\[
\mathcal{B}\\!\left( \frac{b}{a + b}, \frac{\operatorname{gcd}(a, b)}{a + b} \right)
\\]

After reindexing n ↦ n + 1, so that it runs from n = 0 - matching the selection sequences in the definition of de-interleaving - it takes the form:

\\[
\left( \left\lfloor \frac{(n + 1) - \frac{\operatorname{gcd}(a,b)}{a+b}}{\frac{b}{a+b}} \right\rfloor \right) _{n=0}^{\infty }
\\]

Expanding the above expression:

\\[
\left\lfloor \frac{(n + 1) - \frac{\operatorname{gcd}(a,b)}{a+b}}{\frac{b}{a+b}} \right\rfloor = \left\lfloor n\frac{a}{b} + n + \frac{a}{b} + 1 - \frac{\operatorname{gcd}(a, b)}{b} \right\rfloor
\\]

Comparing this - term by term for n ≥ 0 - with the tuple-selection sequence of the recovered stream (operator Θ):

\\[
\left( n + \left\lceil \frac{(n + 1)a}{b} \right\rceil \right) _{n=0}^{\infty }
\\]

and factoring out the integer part n + 1 via the property ⌊x + C⌋ = ⌊x⌋ + C, the claim reduces (after substituting n for n + 1, so that n ranges over ℕ<sub>>0</sub>) to the identity:

\\[
\left\lfloor n\frac{a}{b} - \frac{\operatorname{gcd}(a, b)}{b} \right\rfloor + 1 = \left\lceil n\frac{a}{b} \right\rceil ,\quad n \in \mathbb{N}_{>0}
\\]

**Proof - part three (case analysis).** Using the properties of the coefficient gcd(a, b), we consider two disjoint cases covering the entire domain.

_Case 1: gcd(a, b) = b, i.e. a/b ∈ ℕ._ Then n·a/b ∈ ℕ, so by the identity ⌊x⌋ = ⌈x⌉ ⟺ x ∈ ℤ we have ⌈n·a/b⌉ = ⌊n·a/b⌋, and by ⌊x + C⌋ = ⌊x⌋ + C:

\\[
\left\lfloor n\frac{a}{b} - 1 \right\rfloor + 1 = \left\lfloor n\frac{a}{b} \right\rfloor
\\]

Both sides of the identity being proved coincide.

_Case 2: b ∤ a, i.e. 1 ≤ gcd(a, b) < b and 0 < gcd(a,b)/b < 1._

If n·a/b ∉ ℤ, then by ⌊x⌋ + 1 = ⌈x⌉ ⟺ x ∈ ℝ ∖ ℤ we have ⌈n·a/b⌉ = ⌊n·a/b⌋ + 1. The fractional part of n·a/b is a nonzero multiple of gcd(a,b)/b, and hence at least gcd(a,b)/b; subtracting gcd(a,b)/b from n·a/b therefore cannot drop below the integer ⌊n·a/b⌋, whence:

\\[
\left\lfloor n\frac{a}{b} - \frac{\operatorname{gcd}(a, b)}{b} \right\rfloor = \left\lfloor n\frac{a}{b} \right\rfloor
\\]

and the identity being proved holds.

If n·a/b ∈ ℤ, then ⌈n·a/b⌉ = n·a/b, and since 0 < gcd(a,b)/b < 1:

\\[
\left\lfloor n\frac{a}{b} - \frac{\operatorname{gcd}(a, b)}{b} \right\rfloor = n\frac{a}{b} - 1
\\]

which again gives the identity being proved.

Up to the unit shift in part two, both selection sequences are thus Beatty sequences satisfying Fraenkel's postulates for rational parameters. The pair B(a/(a+b), 0) and B(b/(a+b), gcd(a,b)/(a+b)) partitions ℕ. Including the initial residue term 0 from part one gives a partition of ℕ₀, the full index set of the interleaved stream.

It remains to identify which part of this partition corresponds to which component. The first \\(k\\) records of the interleave contain \\(\lfloor kz\rfloor\\) records from A. To include \\(a_n\\), we need at least \\(n+1\\) records from A. The smallest such \\(k\\) is \\(\lceil(n+1)/z\rceil\\). Counting from zero, \\(a_n\\) therefore occupies position \\(\lceil(n+1)/z\rceil-1=n+\lceil(n+1)a/b\rceil\\). This is precisely the index given by Θ. Operator ∼Θ selects the remaining positions, which by Theorem 1 contain all the records of B in order. ∎

> **✅ Note**
>
> **Corollary (exact invertibility over the rationals).** For positive rational intervals, Θ selects all tuples of A in order from φ(A, B), and ∼Θ selects all tuples of B in order. Each tuple returns to its position in its original sequence. In Lean, `recover_original` and `recover_residue` establish these results, combined in `deinterleave_inverts_interleave`.

> **⚠️ Warning**
>
> Keep index calculations exact through the floor or ceiling operation. Rounding the quotient to a floating-point number can change the selected index. The `Div` and `Mod` functions in `SOperations.hpp` use integer arithmetic for these calculations.


## Operator properties used in optimization

Based on the algebra presented, a number of properties of data streams can be shown. They have direct application in the data-management system - during query-plan optimization and result interpretation.

### Disruption of event ordering

> **✅ Note**
>
> **Theorem.** The order of elements in a stream does not reflect the actual order in which the elements occurred in the real world.


**Proof (by counterexample).** Consider two streams:

```
Alpha(char),2:   {1,2,3,4,5,6,...}
Epsilon(char),3: {a,b,c,d,e,f,...}
```

The expression φ(Epsilon, Alpha) produces the output stream:

```
Tau(char),6/5:   {1,2,a,3,b,4,5,c,6,d,...}
```

In stream Tau, the tuple labeled `c` occurs after the tuple labeled `5`. Yet tuple `c` appears in stream Epsilon at second 9, while tuple `5` appears in stream Alpha at second 10. The natural order of events has been violated in the resulting stream. Conclusion: when analyzing time embedded in streams, applying the de-interleaving operation is necessary to recover the original form of the data streams. ∎

### Commutativity of summation

> **✅ Note**
>
> **Theorem.** The stream-summation operation, disregarding attribute order, is commutative.


**Proof.** Assume ∆<sub>a</sub> ≤ ∆<sub>b</sub>; the opposite case is symmetric. The first case of the sum definition gives, as the n-th element of stream Σ(A, B), the tuple:

\\[
c_{n} = \left( a_{n},\ b_{\left\lfloor n\Delta_{a}/\Delta_{b} \right\rfloor} \right)
\\]

whereas for Σ(B, A) the roles of the arguments are swapped, and its second case applies (or, at ∆<sub>a</sub> = ∆<sub>b</sub>, its first), giving as the n-th element:

\\[
c_{n} = \left( b_{\left\lfloor n\Delta_{a}/\Delta_{b} \right\rfloor},\ a_{n} \right)
\\]

Both streams carry ∆<sub>c</sub> = ∆<sub>a</sub>. They therefore coincide up to the order of the joined attributes. ∎

### Interleave operand order

The order of the operands matters. For streams starting at index 0, the first record of `A # B` comes from B, and the first record of `B # A` comes from A.

## Why this matters

These properties establish the boundaries of correct stream transformations:

* **Theorems 1 and 2** establish coverage of sample positions by interleaving and recovery of both components by de-interleaving, preserving the order within each component.
* **The rational variant** allows exact index mappings. The implementation must also check the limits of its numeric representation.
* **Order** matters when interpreting the result. Swapping the operands of a sum changes the field order. An interleave preserves record order within each input but may change the order of events from different sources.

The branch of mathematics in which these equations are situated is the theory of covering systems [\[4\]](../references.md#4) within number theory. The paper [A Deterministic Method for Processing Data Sequences](https://www.academia.edu/1840563/Deterministyczna_metoda_przetwarzania_ciagow_danych) [\[3\]](../references.md#3) presents the historical derivation of the method.

> **ℹ️ Info**
>
> A numerical verification of the equations above - Python prototypes operating on rational numbers (the `Fraction` library) - can be found on the [Model Implementation](model-implementation.md) page and in the repository [github.com/michalwidera/equations](https://github.com/michalwidera/equations).

## Connecting proofs to the implementation

The table lists the Lean files that prove the properties discussed in this chapter. Engine tests compare selected C++ functions with the model on specific inputs.

| Property | Formalization in `math_proofs/Profs/` |
| --- | --- |
| Sequential coverage by interleaving | [InterleaveCovering.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/InterleaveCovering.lean) |
| Position partition and de-interleaving mappings | [BeattyPartition.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/BeattyPartition.lean), [Deinterleave.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/Deinterleave.lean) |
| Exact invertibility | [ExactInvertibility.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/ExactInvertibility.lean) |
| Event-order counterexample and sum commutativity | [EventOrder.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/EventOrder.lean), [SumCommutativity.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/SumCommutativity.lean) |
| Machine-arithmetic counterparts of `SOperations.hpp` functions | [CppArith.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/CppArith.lean), [EngineRules.lean](https://github.com/michalwidera/retractordb/blob/master/math_proofs/Profs/EngineRules.lean) |

The rewrites in `EngineRules.lean` model selected C++ functions using checked `int`, `int64`, and `__int128` arithmetic. Theorems establish agreement with the model under stated assumptions, including positive normalized intervals and indices in `int` range. They account for saturation at `INT64_MAX` where C++ applies it. The theorems that connect deinterleave to the affine model hold over every input the compiler accepts. The compiler gives the result of a deinterleave the interval `s·o/(o-s)`, where `s` is the interval of the input and `o` the argument, and rejects the plan when `o ≤ s`; `dehash_interval_inverse` proves that the interval relationship of an interleave follows from this rule. That the compiler applies the rule is confirmed by the test `ProofOracle.dehash_interval_inverse`, not by a proof.

1. **Check in Lean.** Run `lake build Profs` in `math_proofs` to check the proofs. `./render.sh` also checks the axiom dependencies of theorems from `Profs.*`. The allowed axioms are `propext`, `Classical.choice`, and `Quot.sound`. The proof of the positive-position partition uses Mathlib's generalized Rayleigh theorem and covers the rational case needed by interleave.
2. **Generate the oracle.** `./gen-oracle.sh` runs `profs_oracle` and writes tables and hashes of source and toolchain inputs to `test/UnitTest/proofOracle.hpp`. The tables use model definitions and machine-arithmetic rewrites. They include small values and boundary points such as those near `INT_MAX` and `INT64_MAX`. Rows for which the model yields `none` are marked, and tests omit C++ calls for those rows.
3. **Compare with C++.** The `ut_proofOracle` test compares the results of functions in `SOperations.hpp` with the tables for a finite set of cases.
4. **Check for drift.** `proof_drift` checks the oracle-input hashes and maps every theorem to a test or an explicit coverage status. Regenerate the oracle after changing proofs or tool versions. [Proof manifest](https://github.com/michalwidera/retractordb/blob/master/test/proof_manifest.tsv).

The proofs cover the plan model and rewrites of selected functions. The implementation of the compiler passes and the execution loop, `VAR` state, ad hoc changes, plan replacement, retention, and the timing of clock and `DEVICE` operations fall outside this model. Agreement of descriptors, `NULL` maps, gaps, materialization, and other C++ execution paths requires separate unit and integration checks. [Tests and Verification](../appendices/integration-tests.md) explains their role and distinguishes a coverage description from an execution result.
