# Graphical Representation

Fig. 2 shows, schematically, the relationships between the developed time-series algebra operators. In the figure, I have combined the relationships between the developed operators, their symbolic notation used in the query language, and the directions of data processing.

The figure shown is also a graphical summary of the content presented in this chapter. I hope this graphical form of representation makes it easier to absorb the rules governing the introduced operators. For clarity, the aggregation/serialization and time-shift operators have been omitted. Be aware that the diagram is incomplete without them.

<figure><img src="../assets/zaleznosci_operatorow_algebry.png" alt="Data flow and formulas for the sum C = A + B, interleave C = A # B, de-interleaving C &amp; var and C % var, and difference C - var." width="503" data-pdf-height="60%"><figcaption><p>Fig. 2. Relationships between the algebra operators</p></figcaption></figure>

The diagram uses `var` for the argument. For `C & var`, use the interval of B. For `C % var`, use the interval of A. Both must exceed the interval of C. The absolute values in the diagram apply only on this domain. The difference `C - var` keeps whole records. Use the `SELECT` list to retain only the fields of A or B. See the [operator definitions](algebra-of-regular-time-series.md).

Fig. 2 shows algebraic relationships, not a data flow. Query plans are drawn in a separate notation, described in [Graphical Notation for Query Plans](../graphical-notation/README.md).
