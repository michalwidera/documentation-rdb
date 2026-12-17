# Algebra of Regular Time Series

Algebra - understood as a construct consisting of a defined set and defined operations on it - forms the basis for the declarative query language developed here. Throughout the rest of this work, when referring to "the Algebra" (without a further qualifier) I mean the Algebra of regular time series. When I want to refer to Relational Algebra, I will state the qualifier explicitly.

I proposed \[[3](../references.md#3)] the following definition of a regular time series (the so-called data model), along with the following operations and definitions.

> **✅ Note**
>
> By a data stream we understand an ordered pair S := (s<sub>n</sub>,∆) - where the first element is an ordered series of data and the second, denoted by the symbol delta, is the regular time interval between consecutive elements of the series.


We adopt a fixed indexing convention: stream indices run from zero, and element s<sub>n</sub> carries an implicit, default timestamp of (n+1)·∆. In other words - the first element of the stream appears after a full interval ∆ has elapsed since the stream's creation. The timestamp is not carried within the tuple; it is derived from the position n and the rate ∆. It is precisely this differential data model that distinguishes the system from classical DSMS, where a stream is a multiset of pairs ⟨s,τ⟩ with a timestamp attached to every tuple.

A data series defined this way is referred to in the system as a data stream. Such a regularly flowing set of data passing through the system, usually described by a data schema, contains fields of various types. Each reading occurs at an equal time interval between consecutive measurements. This construction resembles a digital signal more than an irregular data stream - however, referring to it as a "stream" throughout the rest of the research will prove justified.

> **ℹ️ Info**
>
> Note:\
> The terms "stream" and "time series" are used interchangeably in this work and mean the same thing.\
> Formally, in the scientific literature a stream is denoted as a set of pairs (a,t) - where a denotes a tuple, and t denotes its moment of registration or occurrence.\
> A stream allows tuples whose time t coincides for different tuples. In the case of a time series, we distinguish two types of series - regular and irregular.\
> \- For irregular series - a series is a sequence of tuples ordered in time - {a<sub>t</sub>,t<sub>n</sub>}, where the time t<sub>n</sub> is unique in the set for each tuple.\
> \- A regular time series, on the other hand, can be described by a sequence of tuples and a regular time interval between their occurrences - ({a<sub>t</sub>},D) - and it is this latter definition that forms the basis for further operations in the system developed here.


The operations that can be performed on such a data set are defined as follows:

* interleaving and de-interleaving
* sum and difference
* sequence shift
* aggregation and serialization

We write `#` for interleaving two streams A and B. For positive intervals \\(\Delta_a\\) and \\(\Delta_b\\), we define `C = A # B` by the equation

\\[
c_n=\left\\{
\begin{array}{cc}
b_{n-\lfloor nz\rfloor} & \lfloor nz\rfloor = \lfloor(n+1)z\rfloor \\\\
a_{\lfloor nz\rfloor} & \lfloor nz\rfloor \ne \lfloor(n+1)z\rfloor
\end{array}
\right. ,\qquad z=\frac{\Delta_b}{\Delta_a+\Delta_b},\qquad
\Delta_c=\frac{\Delta_a\Delta_b}{\Delta_a+\Delta_b}.
\\]

The first \\(n\\) records of C contain exactly \\(\lfloor nz\rfloor\\) records from A. If this count increases when we increment \\(n\\), we take the next record from A. Otherwise we take it from B. Since \\(0<z<1\\), the interleave starts with \\(b_0\\).

**De-interleaving** recovers either component. The left operand is the interleaved stream C. The right operand is a rational number giving the interval of the **other component**. This interval must exceed \\(\Delta_c\\) because the rate of C is the sum of the two input rates.

**Left de-interleaving** (`&`) recovers A. We supply the interval \\(\Delta_b\\) of B.

\\[
a_n=c_{n+\left\lceil (n+1)\Delta_a/\Delta_b\right\rceil},\qquad
\Delta_a=\frac{\Delta_c\Delta_b}{\Delta_b-\Delta_c},\qquad
0<\Delta_c<\Delta_b.
\\]

**Right de-interleaving** (`%`) recovers B. We supply the interval \\(\Delta_a\\) of A.

\\[
b_n=c_{n+\left\lfloor n\Delta_b/\Delta_a\right\rfloor},\qquad
\Delta_b=\frac{\Delta_c\Delta_a}{\Delta_a-\Delta_c},\qquad
0<\Delta_c<\Delta_a.
\\]

For \\(\Delta_a=1/2\\) s and \\(\Delta_b=1\\) s, the interleave has an interval of \\(1/3\\) s. Thus `C & 1` recovers A and `C % 1/2` recovers B. We recover each component's record values, order, and interval. The time at which a record becomes available also depends on the [startup tail](operator-tails-and-observability.md#tails-of-phase-operators).

I defined the sum `C = A + B` by the equation

\\[
c_{n}=\left\\{ 
\begin{array}{cc}
a_{n}|b_{ \left\lfloor  \frac{n\Delta_{a}}{\Delta_{b}} \right\rfloor }  & \Delta_{a}\leq \Delta_{b} \\\\ 
a_{ \left\lfloor  \frac {n\Delta_{b}}{\Delta_{a}} \right\rfloor }|b_{n} & \Delta_{a}>\Delta_{b}
\end{array}
\right. ,\Delta_{c}=\min \left( \Delta_{a},\Delta_{b}\right)
\\]

The faster stream sets the output rate. Each of its records is joined to the record in the corresponding slot of the slower stream. The symbol `|` denotes tuple concatenation.

The difference `M = C - r` selects whole records from C. Its right operand \\(r\\) sets the target interval.

\\[
m_n=c_{\left\lceil nr/\Delta_c\right\rceil},\qquad
\Delta_m=r,\qquad r\geq\Delta_c>0.
\\]

For \\(r=\Delta_c\\), we keep all records. For \\(r>\Delta_c\\), we select a subset. If C is the sum of A and B and \\(r=\Delta_a\\), the fields from A reproduce successive records of A. To recover A alone, include only those fields in the `SELECT` list.

Causal execution augments the mathematical stream S = (s<sub>n</sub>, ∆) with a **logical origin** O<sub>S</sub> ∈ ℕ and a **startup tail** W<sub>S</sub> ∈ ℕ. The logical origin is the index of the first record that exists at all; the tail is the number of subsequent slots for which an existing record is not yet ready. Neither kind of slot is a record: the engine inserts neither zeros nor all-null placeholders.

\\[
\widehat{S} := \left((s_n,\Delta),O_S,W_S\right)
\\]

We define the shift as a read of an older index: output record \\(n\\) carries the contents of producer record \\(n-m\\). In the causal realization:

\\[
O_{\tau_m(S)}=O_S+m,
\qquad
W_{\tau_m(S)}=\max(0,W_S-m),
\qquad m\in\mathbb{N}
\\]

A shift neither discards source elements nor creates a prefix. It moves delay into the logical origin, while reading an older record can absorb part of the producer's tail. The compiler reports both quantities as `origin=` and `tail=`. The runtime emits no records in any silent slot, of which there are `origin + tail`. Details: [Tails, logical origins and operator observability](operator-tails-and-observability.md).


I denote the shift operation with the symbol >.

The last operation within the defined algebra is the aggregation and serialization operation - abbreviated as Agse. Although it may look like two separate operations, I have defined a two-argument operator implementing the logic of a sliding data window. The first argument is the window's hop, the second is its width. The hop is a natural number specifying by how much the sliding data window must be shifted over the stream. We assume that the source data stream is split with respect to the data schema, which modifies its arrival rate. The window width is an integer, non-zero. Negative width values reverse the order in which the resulting elements are created, mirror-image fashion. Positive values preserve the sequential character of the sliding data windows created.

I denote the Agse operation with the symbol @.

To summarize, the algebra underlying the declarative query language is as follows:

\\[
A_{rql}::=((s_n,\Delta_s), (\\#,\\&,\\%,+,-,>,@))
\\]

where the first element of the pair defining the algebra is the data model (s\_n - the data series, ∆\_s - its regular time interval), and the second is the set of operations formally defined on this data model.
