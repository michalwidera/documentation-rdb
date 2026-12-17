# Model Implementation

I first implemented the algebraic equations in Python. It is the most effective way I know to model and test hypotheses numerically. For rational arithmetic I used the `Fraction` type from the `fractions` module. We only need short prefixes of the streams here. To make the origin of each record easy to see, I use numbers for A and letters for B.

### Interleaving operation

Let us start with two streams with equal intervals. The `hash` function builds the first 20 records of the interleave. The variable `j` counts how many records we have taken from A before step `i`.

**Source code**

```python
from fractions import Fraction
from math import floor

A = range(1, 24)
deltaA = Fraction(1, 2)
B = list("abcdefghijklmnopqrstuvwxyz")
deltaB = Fraction(1, 2)

def hash(A, deltaA, B, deltaB):
    z = deltaB / (deltaA + deltaB)
    C = []
    for i in range(20):
        j = floor(i * z)
        if j == floor((i + 1) * z):
            C.append(B[i - j])
        else:
            C.append(A[j])
    return C, deltaA * deltaB / (deltaA + deltaB)

def main():
    print("A:", A[:10], "deltaA:", deltaA)
    print("B:", B[:10], "deltaB:", deltaB)
    C, deltaC = hash(A, deltaA, B, deltaB)
    D, deltaD = hash(B, deltaB, A, deltaA)
    print("Hash(A,B):", C[:10], "deltaHash:", deltaC)
    print("Hash(B,A):", D[:10], "deltaHash:", deltaD)

if __name__ == '__main__':
    main()
```

**Output**

```
$ python hash.py
A: range(1, 11) deltaA: 1/2
B: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j'] deltaB: 1/2
Hash(A,B): ['a', 1, 'b', 2, 'c', 3, 'd', 4, 'e', 5] deltaHash: 1/4
Hash(B,A): [1, 'a', 2, 'b', 3, 'c', 4, 'd', 5, 'e'] deltaHash: 1/4
```

The first record comes from the right operand. Swapping the operands preserves the output interval but changes the record order. Interleaving is therefore noncommutative.

### De-interleaving operation

With equal intervals we could simply select every other record. Now change only `deltaB` to `Fraction(1)`. In `C = A # B` each letter is followed by two numbers. The first six numbers occur at indices 1, 2, 4, 5, 7, 8 and the first six letters at 0, 3, 6, 9, 12, 15.

You can run the following programs independently. Each builds the same interleave and checks whether [de-interleaving](algebra-of-regular-time-series.md) recovers the first six records and the interval of the selected component.

**Left de-interleaving (`&`, `Div`)**

To recover A, pass the interval of B to `Div`. We use it and the interval of C to calculate `deltaA`. The ceiling function gives us the offset into C.

```python
from fractions import Fraction
from math import ceil, floor

A = range(1, 24)
deltaA = Fraction(1, 2)
B = list("abcdefghijklmnopqrstuvwxyz")
deltaB = Fraction(1)

def hash(A, deltaA, B, deltaB):
    z = deltaB / (deltaA + deltaB)
    C = []
    for i in range(20):
        j = floor(i * z)
        if j == floor((i + 1) * z):
            C.append(B[i - j])
        else:
            C.append(A[j])
    return C, deltaA * deltaB / (deltaA + deltaB)

def Div(C, deltaC, deltaB):
    if not 0 < deltaC < deltaB:
        raise ValueError("Required: 0 < deltaC < deltaB")
    deltaA = deltaC * deltaB / (deltaB - deltaC)
    result = [C[i + ceil((i + 1) * deltaA / deltaB)] for i in range(6)]
    return result, deltaA

def main():
    C, deltaC = hash(A, deltaA, B, deltaB)
    result, deltaDiv = Div(C, deltaC, deltaB)
    print("Hash(A,B):", C[:10], "deltaHash:", deltaC)
    print("Div(Hash):", result, "deltaDiv:", deltaDiv)
    assert result == list(A[:6]) and deltaDiv == deltaA

if __name__ == '__main__':
    main()
```

**Output**

```
$ python dehash_div.py
Hash(A,B): ['a', 1, 2, 'b', 3, 4, 'c', 5, 6, 'd'] deltaHash: 1/3
Div(Hash): [1, 2, 3, 4, 5, 6] deltaDiv: 1/2
```

**Right de-interleaving (`%`, `Mod`)**

To recover B, pass the interval of A to `Mod`. This time we calculate `deltaB` and use the floor function to find the offset into C.

```python
from fractions import Fraction
from math import floor

A = range(1, 24)
deltaA = Fraction(1, 2)
B = list("abcdefghijklmnopqrstuvwxyz")
deltaB = Fraction(1)

def hash(A, deltaA, B, deltaB):
    z = deltaB / (deltaA + deltaB)
    C = []
    for i in range(20):
        j = floor(i * z)
        if j == floor((i + 1) * z):
            C.append(B[i - j])
        else:
            C.append(A[j])
    return C, deltaA * deltaB / (deltaA + deltaB)

def Mod(C, deltaC, deltaA):
    if not 0 < deltaC < deltaA:
        raise ValueError("Required: 0 < deltaC < deltaA")
    deltaB = deltaC * deltaA / (deltaA - deltaC)
    result = [C[i + floor(i * deltaB / deltaA)] for i in range(6)]
    return result, deltaB

def main():
    C, deltaC = hash(A, deltaA, B, deltaB)
    result, deltaMod = Mod(C, deltaC, deltaA)
    print("Hash(A,B):", C[:10], "deltaHash:", deltaC)
    print("Mod(Hash):", result, "deltaMod:", deltaMod)
    assert result == B[:6] and deltaMod == deltaB

if __name__ == '__main__':
    main()
```

**Output**

```
$ python dehash_mod.py
Hash(A,B): ['a', 1, 2, 'b', 3, 4, 'c', 5, 6, 'd'] deltaHash: 1/3
Mod(Hash): ['a', 'b', 'c', 'd', 'e', 'f'] deltaMod: 1
```

**When is the first record available?**

The scripts compute values and intervals. In the plan, record \\(n\\) becomes available at time \\((n+1+W)\Delta\\), where \\(\Delta\\) is the output interval and \\(W\\) is the [startup tail](operator-tails-and-observability.md#tails-of-phase-operators) in output slots. Assume both sources start at index 0 and have zero tails.

In all three cases, `Div` recovers the interval of A and `Mod` that of B. The last two columns give the time of the first record from each component.

| A and B intervals [s] | C interval [s] | Tails of C, `Div`, `Mod` | First `Div` record [s] | First `Mod` record [s] |
|---|---|---|---|---|
| 1/2, 1/2 | 1/4 | 1, 1, 0 | 1 | 1/2 |
| 1/2, 1 | 1/3 | 2, 2, 0 | 3/2 | 1 |
| 1, 1/2 | 1/3 | 1, 1, 1 | 2 | 1 |

In the second row, `Mod` reads the letter `'a'` from position 0 in C after (0 + 1 + 2)·⅓ s = 1 s. The number `1` occupies position 1 in C and becomes available after (1 + 1 + 2)·⅓ s = 4/3 s. Since `Div` has an interval of ½ s, it can first emit this number at 3/2 s. It emits no record in either of the preceding slots.

### Sum operation

The sum joins records at the rate of the faster stream. In this example each letter appears in two consecutive output records.

**Source code**

```python
# Sum of two lists with given intervals (delta).
from fractions import Fraction
from math import floor, ceil

A = range(1, 24)
deltaA = Fraction(1, 2)
B = list(map(chr, range(ord('a'), ord('z')+1)))
deltaB = Fraction(1)

def sum(A: list, deltaA: Fraction, B: list, deltaB: Fraction):
  result = []
  deltaC = min(deltaA, deltaB)
  for i in range(0, 20):
      if deltaC == deltaA:
          result.append(str(A[i])+B[int(i*deltaA/deltaB)]),
      else:
          result.append(str(A[int(i*deltaB/deltaA)])+B[i]),
  return result, deltaC

def main():
    print("A:", A[0:10], " deltaA:", deltaA)
    print("B:", B[0:10], " deltaB:", deltaB)
    sum_result, delta_sum = sum(A, deltaA, B, deltaB)
    print("Sum:", sum_result[0:10], " deltaSum:", delta_sum)

if __name__ == '__main__':
    main()
```

---

**Output**

```
$  python sum.py
A: range(1, 11)  deltaA: 1/2
B: ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h', 'i', 'j']  deltaB: 1
Sum: ['1a', '2a', '3b', '4b', '5c', '6c', '7d', '8d', '9e', '10e']  deltaSum: 1/2
```


### Difference operation

Let us see which records of the sum the difference selects for each input interval.

**Source code**

```python
# Difference (diff) for the sum of two lists with given intervals (delta).
from fractions import Fraction
from math import floor, ceil

A = range(1, 24)
deltaA = Fraction(1, 2)
B = list(map(chr, range(ord('a'), ord('z')+1)))
deltaB = Fraction(1)

def sum(A: list, deltaA: Fraction, B: list, deltaB: Fraction):
  result = []
  deltaC = min(deltaA, deltaB)
  for i in range(0, 20):
      if deltaC == deltaA:
          result.append(str(A[i])+B[int(i*deltaA/deltaB)]),
      else:
          result.append(str(A[int(i*deltaB/deltaA)])+B[i]),
  return result, deltaC

def diff(C: list, deltaA: Fraction, deltaB: Fraction):
  result = []
  for i in range(0, 10):
      if deltaA > deltaB:
          result.append(C[int(ceil(i*deltaA/deltaB))])
      else:
          result.append(C[i])
  return result, deltaA

def main():
    sum_result, delta_sum = sum(A, deltaA, B, deltaB)
    diff_result, delta_diff = diff(sum_result, deltaA, deltaB)
    slow_result, delta_slow = diff(sum_result, deltaB, deltaA)
    print("Sum:", sum_result[0:10], " deltaSum:", delta_sum)
    print("Diff(Sum):", diff_result[0:10], " deltaDiff:", delta_diff)
    print("Diff(Sum, slower):", slow_result[0:10], " deltaDiff:", delta_slow)

if __name__ == '__main__':
    main()
```

---

**Output**

```
$ python diff.py
Sum: ['1a', '2a', '3b', '4b', '5c', '6c', '7d', '8d', '9e', '10e']  deltaSum: 1/2
Diff(Sum): ['1a', '2a', '3b', '4b', '5c', '6c', '7d', '8d', '9e', '10e']  deltaDiff: 1/2
Diff(Sum, slower): ['1a', '3b', '5c', '7d', '9e', '11f', '13g', '15h', '17i', '19j']  deltaDiff: 1
```

The `diff` function takes the target interval as `deltaA` and the interval of the other component as `deltaB`. Its input C has interval `min(deltaA, deltaB)`. The function must return the target interval even when it exceeds the input interval. The second example selects every other record, so its interval is 1 s. The difference keeps every field of each selected record.


### Source code

The [`examples/python-model/`](https://github.com/michalwidera/retractordb/tree/master/examples/python-model) directory contains earlier versions of these scripts. To reproduce the de-interleaving and difference results, save the code above under the filenames shown in the commands.

You can also try [interleaving](https://retractordb.com/assets/interlace.html) and [summation](https://retractordb.com/assets/sum.html) in JavaScript in your browser.
