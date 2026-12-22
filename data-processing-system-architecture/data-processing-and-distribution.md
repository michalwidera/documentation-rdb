# Data Processing and Distribution

Starting the data-processing process and analyzing the diagram shown in Fig. 14, we can identify the following flow - Fig. 28:

<figure><img src="../assets/schemat_przeplywu_przetwarzanie.svg" width="100%" alt="xretractor (1) reads RQL, files, and devices, writes artifacts, and sends live data via xqry (N) to gnuplot and netcat."><figcaption><p>Fig. 28. Control-flow diagram of the processing workflow</p></figcaption></figure>

We will prepare a query plan and a text file containing the input data. The second input is the device `/dev/urandom`. We will then run the plan and display the results.

We'll change the source query.rql file to the following:

```rql
DECLARE a INTEGER STREAM core0, 0.1 TEXTFILE 'datafile1.txt'
DECLARE a BYTE STREAM core1, 0.2 DEVICE '/dev/urandom'

SELECT str1[0], str1[0] + str1[1]/20 STREAM str1 FROM core0 + core1
```

In this example we declare the existence of a text file containing text data. I suggest filling the file datafile1.txt with the following content:

```
$ seq 20 28 > datafile1.txt
```

```
20
21
22
23
24
25
26
27
28
```

The file will contain consecutive numbers from 20 to 28.

Figure 29 shows the execution plan.

<figure><img src="../assets/graf_plan_zapytania_2.svg" width="100%" alt="Artifact str1 (interval 1/10, tail 1) uses STREAM_ADD on text source core0 (1/10) and device core1 (1/5) to compute two integer fields."><figcaption><p>Fig. 29. Graphical representation of query plan 2</p></figcaption></figure>

Once we've prepared the data file, we can start the compilation and data-processing process. We do this by running the following command:

```
$ xretractor query.rql
```

And here an important property of the system comes into play. The system should immediately begin executing the process. Any key pressed in the terminal will interrupt this process.

I suggest opening a second terminal window and continuing the session there. In the second terminal window we can run the following command:

```
$ xqry -d
name  | duration | size | count | location      | cap
------+----------+------+-------+---------------+----
core0 | 1/10     | -1   | 50    | datafile1.txt | 4
core1 | 1/5      | -1   | 24    | /dev/urandom  | 3
str1  | 1/10     | 384  | 48    |               | 0
```

Something similar should appear. Of course, the counters for str1 should differ. It's logical that with every read we'll get larger values for the accumulated size of the str1 stream.

If we want to see, on screen, what's happening inside the data-processing process right now, I suggest issuing the command below, and after a few lines appear on screen, pressing any key to interrupt the process:

```
$ xqry -s str1
20 26
21 33
22 34
23 27
24 28
25 35
26 36
27 28
```

The first column repeats the numbers we wrote to `datafile1.txt`. To produce the second column, the query takes a pseudorandom `BYTE` (0–255), divides it by 20 using integer division, and adds the result (0–12) to the first column. The second trace therefore lies above the first or coincides with it when the increment is zero.

How can we see this graphically? I suggest running the following command:

```
$ xqry -s str1 -p 50,50 | gnuplot
```

The following window will appear on screen, with data streaming in live:

<figure><img src="../assets/gnuplot_dane_realtime.png" alt="The red sawtooth str1-0 ranges from 20 to 28. The irregular blue trace str1-1 runs above it."><figcaption><p>Fig. 30. Snapshot of the gnuplot window showing incoming data</p></figcaption></figure>

In Fig. 30 the first column forms a sawtooth and the second traces an irregular curve along its upper edge. The snapshot captures a single frame of a plot that updates continuously as new data arrive.

A typical way to send data outside the machine on which xretractor and xqry are running is to use the command:

```
$ xqry -s str1 | nc -l 8888
```

on the second computer, you need to write:

```
$ nc server_name_or_ip 8888
```

> **ℹ️ Info**
>
> The `-p` flag in netcat (BSD syntax) is not supported by the GNU netcat available on modern Ubuntu/Debian systems. The correct syntax is `nc -l 8888` (without `-p`).


Data transmission will take place over the network.

If we want to stop the xretractor process using the xqry command, we can run the following command:

```
$ xqry -k
```

After issuing this command, the xretractor process will shut down and interrupt the query plans being processed.

A recording of the process shown on screen (Fig. 31) looks as follows:

<figure><img src="../assets/simple-record.gif" width="100%" data-pdf-width="58%" alt="Live gnuplot animation of the red str1-0 sawtooth and the blue str1-1 signal above it."><figcaption><p>Fig. 31. Recording of real-time data processing</p></figcaption></figure>
