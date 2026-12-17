# RQL Syntax Highlighting

RetractorDB uses `.rql` for queries and `.desc` for stream descriptors. Two repositories provide highlighting for three environments.

- **Visual Studio Code** uses the official [**RetractorDB RQL**](https://marketplace.visualstudio.com/items?itemName=MichalWidera.rql) extension (`MichalWidera.rql` in Visual Studio Marketplace, source in [`michalwidera/rql-vscode`](https://github.com/michalwidera/rql-vscode)). It supports both file types and can preview a query plan with [`rql2svg`](../command-line-options/rql2svg.md).
- **Vim** and **`bat` / `batcat`** use definitions from the main `retractordb` repository. The files under `scripts/.vim/` cover `.rql` queries. The `scripts/sublime/retractorql.sublime-syntax` definition for `bat` covers both extensions.

The final section compares these tools with the book's own definitions for HTML, PDF, and EPUB.

## Visual Studio Code

The MIT-licensed extension provides syntax highlighting and an optional SVG query plan preview. For both file types, `language-configuration.json` enables automatic closing of parentheses, square brackets, braces, and single and double quotes. The Marketplace listing uses `images/icon.png`. The extension leaves the choice of file icon in Explorer to VS Code.

### Installing syntax highlighting

Highlighting requires only **VS Code 1.81.0 or later**. It works on Linux, macOS, and Windows without installing RetractorDB, `xretractor`, `rql2svg`, or Python.

**1. Install from Visual Studio Marketplace (recommended)**

Open Extensions (`Ctrl+Shift+X`, or `Cmd+Shift+X` on macOS), search for [**RetractorDB RQL**](https://marketplace.visualstudio.com/items?itemName=MichalWidera.rql), and choose **Install**. You can also install it from the command line.

```bash
code --install-extension MichalWidera.rql
```

Installing from a window connected to WSL, a container, or an SSH host installs the extension on the remote side.

**2. Build a `.vsix` package from source**

At revision `1a66e25`, `rql-vscode` ignores `*.vsix` files and tracks no prebuilt packages. The only script in `package.json` is `test` (`node --test test/*.test.js`). There are no npm dependencies or `compile` script. The included Python script builds `rql-<version>.vsix` (`rql-0.1.0.vsix` at this revision).

```bash
git clone https://github.com/michalwidera/rql-vscode.git
cd rql-vscode
python3 build.py
code --install-extension rql-*.vsix
```

With Node.js 22 or later and npm, you can also build the same package with `vsce`. In WSL, use the Linux installations of Node.js and npm.

```bash
npx @vscode/vsce package
code --install-extension rql-*.vsix
```

**3. Use an existing `.vsix` file or run in development mode**

Run `code --install-extension rql-<version>.vsix` or select **Install from VSIX...** in the Extensions menu (`...`). Then run `Developer: Reload Window`. To work on the extension, clone the repository into `~/.vscode/extensions/rql-vscode` or launch it with `F5`. Run `npm test` to test the preview logic with Node.js alone.

VS Code automatically recognizes `.rql` and `.desc` files. The status bar shows `RQL` and the editor loads the TextMate grammar `syntaxes/rql.tmLanaguage` generated from `syntaxes/rql.iro`. The active theme determines the colors. See `README.md` in `rql-vscode` for an optional `editor.tokenColorCustomizations` palette for light and dark themes.

### Optional plan preview requirements

**RQL: Show query plan** (`rql.showPlan`) renders the saved `.rql` file as SVG beside the editor or in the **Plan** view in the bottom panel (`rql.preview.location` set to `editor` or `panel`). You can select a theme (`auto`, `light`, `dark`), toggle `--mono`, switch views (`plan`, `cards`, `alphabet`), and set the message language (`rql.language` set to `auto`, `pl`, or `en`).

- Install **RetractorDB 0.1.15 or later** with `xretractor` and `rql2svg`. Check that `rql2svg --version` reports at least `0.1.15`. The standalone `rql2svg` executable runs without Python.
- Use **Linux, WSL2, or a container**. The extension declares `extensionKind: ["workspace"]`. In a remote window (WSL, Dev Containers, SSH), install it on the remote host. Uninstall any local Windows copy of version `0.0.x` that masks the remote version and disables the preview. In a local Windows window, the preview is automatically disabled and highlighting remains available.
- If a desktop launch of VS Code leaves `~/.local/bin` off `PATH`, set `rql.preview.xretractorPath`. Its `machine` scope allows user or remote machine settings only. The extension looks for `rql2svg` in the same directory. To specify a separate location, set `rql.preview.rql2svgPath`.

On activation the extension checks `xretractor -h` and `rql2svg --version`. If a tool is missing or too old, highlighting continues to work, preview menu items stay hidden, and the extension logs a single line in **View** → **Output** → **RQL** without opening an error dialog.

### What VS Code highlights

The grammar in `syntaxes/rql.iro` and `syntaxes/rql.tmLanaguage` at `1a66e25` recognizes the following constructs from `RQL.g4` and `DESC.g4`.

- Query keywords and directives include `SELECT`, `DECLARE`, `STREAM`, `FROM`, `RULE`, `ON`, `WHEN`, `DO`, `DUMP`, `TO`, `SYSTEM`, `RETENTION`, `VOLATILE`, `PERSISTENT`, `DEFAULT`, `DISPOSABLE`, `ONESHOT`, `LOOP`, `HOLD`, `TIMEOUT`, `BINFILE`/`BFILE`, `TEXTFILE`/`TFILE`, `DEVICE`, `STORAGE`, `ROTATION`, `SUBSTRAT`, `LET`, `VAR`, `SET`.
- The name after `LET` and references such as `?NAME` (including after `DO SET`) use `variable.other.constant.rql`. The name after `VAR` uses `variable.other.readwrite.rql`. Invalid references (`?`, `?A$B`, `?1`) and invalid type annotations after the colon in `LET` or `VAR` use `invalid.illegal.rql`.
- Deprecated forms use `invalid.deprecated.rql`. These include `FILE` on the same line as the interval in `DECLARE` and the aggregate suffixes `.min`, `.max`, `.avg`, and `.sumc`.
- Types include `INTEGER`, uppercase `INT`, `UINT`, `BYTE`, `CHAR`, `FLOAT`, `DOUBLE`, `STRING`, and `RATIONAL` for `LET`/`VAR` annotations and `.desc` fields. Storage profiles include `MEMORY`, `DIRECT`, `POSIX`, `POSIXSHD`, and `GENERIC`. Descriptor blocks `{ ... }` also recognize `TYPE`, `REF`, `RETENTION`, `RETMEMORY`, and `TEXTSOURCE`.
- `AND`, `OR`, and `NOT` have their own scope (`keyword.operator.logical.rql`). Other operators include `#`, `&`, `%`, `@`, `$`, and `^`. The grammar covers `MIN`, `MAX`, `AVG`, `SUMC`, and all 21 scalar functions in `src/include/rqlFunctions.hpp` with aliases `int`, `float`, `real`, and `str`. The tokens `INT`, `FLOAT`, and `Float` remain types.
- A `#` comment starts at the first non-whitespace character in RQL. Inside `{ ... }` in a descriptor, `# ` can also follow a command. Both grammars support `//` and nested `/* ... */` comments, strings in single quotes with `''` escapes, integers, decimals (`.5`, `5.`), and exponents with uppercase `E` (`1E5`). Descriptors also support double-quoted strings. VS Code highlights `1/2` as two numbers separated by `/`. The exponent pattern follows the `REAL` lexer token. See the Vim notes below for the parser restriction.

**Example of a highlighted query in VS Code:**

```rql
STORAGE 'temp'

DECLARE a INTEGER STREAM core0, 0.1 DEVICE '/dev/urandom'

# Select a column and half of it
SELECT core0[0], core0[0] / 2 STREAM str1 FROM core0
```

![Example of RQL syntax highlighting in Visual Studio Code](../../assets/vscode-podswietlenie-rql.png)

_Fig. 64. RQL highlighting in Visual Studio Code. This historical screenshot shows the older `FILE` syntax and a `str[0]` reference. The example above uses the current syntax and compiles._

Figure 64 shows commands (`STORAGE`, `DECLARE`, `SELECT`, `FROM`) and data types (`INTEGER`) in distinct colors. In current RQL, `#` starts a comment only as the first non-whitespace character on a line. Within a `FROM` clause it always interleaves streams. Use `//` for a trailing comment and `/* ... */` for a block comment.

***

## Vim

The `retractordb` repository provides two Vim files in `scripts/.vim/`.

| File                            | Description                                                        |
| ------------------------------- | ----------------------------------------------------------- |
| `scripts/.vim/syntax/rql.vim`   | Definition of the syntax groups and their color assignments |
| `scripts/.vim/ftdetect/rql.vim` | Automatic file type detection for `.rql` files |

### Installing via buildrdb.sh

The most convenient method - the script copies both files into the appropriate `~/.vim/` subdirectories:

```bash
scripts/buildrdb.sh vimsyntax
```

The script creates any missing directories and reports the destination location:

```text
-- RetractorQL vim syntax installed to /home/user/.vim
```

### Installing via CMake

The `vimconf` target in `scripts/CMakeLists.txt` copies the entire `.vim` directory to your home directory.

```bash
cmake --build build/Debug --target vimconf
```

### Manual installation

```bash
mkdir -p ~/.vim/syntax ~/.vim/ftdetect
cp scripts/.vim/syntax/rql.vim   ~/.vim/syntax/
cp scripts/.vim/ftdetect/rql.vim ~/.vim/ftdetect/
```

After installation, Vim enables highlighting for `.rql` files. The rule in `ftdetect/rql.vim` applies only to this extension and leaves `.desc` files unchanged.

```vim
au BufRead,BufNewFile *.rql set filetype=rql
```

### Highlighted elements

The table follows `scripts/.vim/syntax/rql.vim` at `3802afbb` with `syn case match`.

| Vim group | Examples |
| --- | --- |
| `Keyword` (`rqlKey`) | `SELECT`, `DECLARE`, `STREAM`, `FROM`, `BINFILE`, `TEXTFILE`, `DEVICE`, `FILE`, `RULE`, `ON`, `WHEN`, `DO`, `DUMP`, `TO`, `SYSTEM`, `DISPOSABLE`, `ONESHOT`, `HOLD`, `TIMEOUT`, `RETENTION`, `VOLATILE`, `PERSISTENT`, `LET`, `VAR`, `SET` |
| `PreProc` (`rqlDirective`) | `STORAGE`, `ROTATION`, `SUBSTRAT` |
| `Identifier` (`rqlNamedValue`) | Names after `LET` and `VAR` (`LIM`, `THR`) and references (`?LIM`, `?THR`) |
| `Operator` (`rqlLogic`, `rqlOperator`) | `AND`, `OR`, `NOT` and symbols (`:`, `=`, `<`, `>`, `!`, `#`, `&`, `%`, `@`, `+`, `$`, `*`, `/`, `~`, `^`, `\|`, `-`) |
| `Constant` (`rqlProfile`) | `MEMORY`, `DEFAULT`, `DIRECT`, `POSIX`, `POSIXSHD`, `GENERIC` |
| `Type` (`rqlType`) | `INTEGER`, `FLOAT`, `BYTE`, `CHAR`, `UINT`, `STRING`, `DOUBLE`, `RATIONAL` in uppercase or initial capitals (`Integer`, `Rational`) |
| `Function` (`rqlAggregate`, `rqlFunction`) | `MIN`, `MAX`, `AVG`, `SUMC` and the 21 scalar functions in `src/include/rqlFunctions.hpp` with aliases `int`, `float`, `real`, `str` before `(`. Examples include `Sqrt(...)`, `Abs(...)`, `Length(...)`, `null2zero(...)`. `Float(...)` and `FLOAT(...)` retain the `Type` group. |
| `Comment` (`rqlComment`, `rqlBlockComment`) | `# comment` at the first non-whitespace character on a line, `// comment`, nested `/* block */` |
| `String` / `SpecialChar` (`rqlString`, `rqlStringEscape`) | `'path/to/file.dat'` and doubled apostrophes `''` inside strings |
| `Number` (`rqlNumber`) | `42`, `3.14`, `.5`, `5.`, `1/2`, `1E5` |

Three details matter when comparing Vim with `src/retractor/lib/RQL.g4`.

- With `syn case match`, `rqlNumber` requires uppercase `E` (`1E5`, `1.5E-2`), matching the `REAL` lexer token. Vim leaves `1e5` unhighlighted. No parser rule uses `REAL`, so `xretractor -c` rejects both forms in expressions with exit code `71`.
- In `RQL.g4`, `RATIONAL` is available only in annotations such as `LET NAME : RATIONAL = ...` and the corresponding `VAR` form. A `DECLARE` field cannot use it. Vim highlights both `RATIONAL` and `Rational` as `Type`.
- At `3802afbb`, Vim still lacks `LOOP`/`loop`, `BFILE`/`bfile`, `TFILE`/`tfile`, and the type `INT` from 0.1.15. As a result `INT(...)` matches `rqlFunction` even though the grammar treats `INT` as `INTEGER_T`. These definitions need a separate update in `retractordb/scripts/`.

**Example query file with highlighted fragments:**

```rql
DECLARE a UINT STREAM core0, 1 TEXTFILE 'datafile1.txt'
DECLARE a UINT STREAM core1, 2 TEXTFILE 'datafile2.txt' ONESHOT

SELECT str4[0] STREAM str4 FROM core0#core1

RULE regulation1 \
ON str4 \
WHEN str4[0] = 20 OR str4[0] = 23 \
DO SYSTEM 'echo "test"'
```

Figure 65 shows the query in Vim.

![Example of RQL syntax highlighting in Vim](../../assets/vim-podswietlenie-rql.png)

_Fig. 65. RQL highlighting in Vim. This historical screenshot uses `FILE` in place of `TEXTFILE` and a single-line rule with lowercase `when` and `or`._

***

## bat / batcat

The `bat` terminal viewer (`batcat` on Debian and Ubuntu) adds syntax highlighting to the familiar `cat` interface. It reads Sublime Text 3 definitions, including `scripts/sublime/retractorql.sublime-syntax` in `retractordb`.

### Prerequisite

Make sure `bat` is installed:

```bash
# Debian/Ubuntu
sudo apt-get install bat

# Check which command is available (may be bat or batcat depending on the distro)
command -v batcat || command -v bat
```

### Installing via buildrdb.sh

```bash
scripts/buildrdb.sh batsyntax
```

The script automatically detects the command (`bat` or `batcat`), copies the syntax file into the correct config directory, and rebuilds the syntax cache:

```text
-- RetractorQL syntax installed to /home/user/.config/bat/syntaxes
```

### Manual installation

```bash
# Detect the command name
BAT=$(command -v batcat || command -v bat)

# Create the directory for syntax definitions
mkdir -p "$($BAT --config-dir)/syntaxes"

# Copy the definition
cp scripts/sublime/retractorql.sublime-syntax "$($BAT --config-dir)/syntaxes/"

# Rebuild the cache
$BAT cache --build
```

### Usage

After installation, `bat` automatically highlights `.rql` files. Use `batcat` in the following commands if your distribution uses that name.

```bash
bat query.rql
```

The viewer also recognizes `.desc` stream descriptors. For a different extension, specify the language explicitly.

```bash
bat --language rql any-file.txt
```

**Verifying the installation - available languages:**

```bash
bat --list-languages | grep -i rql
# RetractorQL:rql,desc
```

At `3802afbb`, `scripts/sublime/retractorql.sublime-syntax` covers the same RQL constructs as Vim. These include `LET`, `VAR`, `SET`, named values and `?NAME` references (`variable.other.rql`), `STORAGE`, `ROTATION`, `SUBSTRAT`, `AND`, `OR`, `NOT`, profiles including `DEFAULT` and `POSIXSHD`, types including `RATIONAL`, aggregates, and the 21 scalar functions and their aliases. It recognizes line-initial `#`, `//` and nested `/* ... */` comments, single-quoted strings with `''` escapes, and numbers such as `42`, `3.14`, `1/2`, and `1E5` (uppercase `E` only). In `.desc` files it highlights `REF`, `TYPE`, `RETENTION`, `RETMEMORY`, and the historical `INTPAIR` and `IDXPAIR` keywords. Double-quoted paths have no separate string scope. As in Vim, `LOOP`/`loop`, `BFILE`/`bfile`, `TFILE`/`tfile`, and the type `INT` still need a separate update in `retractordb/scripts/`. For now, `INT(...)` matches `support.function.rql`.

### Example invocation

For a file `query.rql` containing:

```rql
STORAGE 'temp'

DECLARE a INTEGER STREAM core0, 0.1 BINFILE 'datafile2.dat'

SELECT str1[0] STREAM str1 FROM core0

RULE testrule1 ON str1 WHEN str1[0] < 15 DO DUMP -5 TO 5
RULE testrule2 ON str1 WHEN str1[0] > 11 DO DUMP -5 TO 5 RETENTION 100

RULE testrule3 \
ON str1 \
WHEN str1[0] = 13 OR str1[0] = 11 \
DO SYSTEM 'echo "systemcall"'
```

Run `bat query.rql` or `batcat query.rql` to display the file with line numbers and the colors of the active `bat` theme (Fig. 66).

<figure><img src="../../assets/batcat-polecenie-rql.png" alt="Output of batcat test.rql"><figcaption><p>Fig. 66. RQL syntax highlighting in the terminal with batcat. This historical screenshot uses FILE in place of BINFILE and shows testrule3 on a single line.</p></figcaption></figure>

***

## Comparing editors and the HTML, PDF, and EPUB editions

In the HTML edition, `rql-highlight.js` registers RQL with the `highlight.js` library used by mdBook. For PDF and EPUB, `.github/workflows/deploy.yml` passes the Skylighting definition `syntaxes/rql.xml` to Pandoc with `--syntax-definition`. Both definitions in `documentation-rdb` follow `RQL.g4` and the function list in `rqlFunctions.hpp`.

| Environment and source | Extensions | `LET`/`VAR`/`SET`, `?NAME`, `RATIONAL` | `LOOP`, `BFILE`, `TFILE`, `INT` | Numbers `1/2` and `1E5` | Other features |
| --- | --- | --- | --- | --- | --- |
| VS Code (`rql-vscode`, `1a66e25`) | `.rql`, `.desc` | Separate scopes for `LET` and `VAR` names, `invalid.illegal` for malformed references and types | Yes, `INT` is a type and `int`/`Int` are functions | `1E5` is a number, `1/2` splits into `1`, `/`, `2` | Flags deprecated `FILE` and aggregate suffixes, supports double quotes in a separate `.desc` context and optional plan preview (`rql2svg`) |
| Vim (`retractordb/scripts/.vim/`, `3802afbb`) | `.rql` | `rqlNamedValue` → `Identifier`, `RATIONAL` → `Type` | Missing | Both are `Number`, `1e5` stays plain | `syn case match`, `Float(`/`FLOAT(` are `Type`, `INT(` currently matches `Function` |
| `bat`/`batcat` (`retractordb/scripts/sublime/`, `3802afbb`) | `.rql`, `.desc` | `variable.other.rql`, `storage.type.rql` | Missing | `1/2` is `rational`, `1E5` is `float`, `1e5` stays plain | Descriptor keywords without double-quoted strings, `INT(` currently matches `support.function` |
| HTML (`rql-highlight.js`) | `rql` blocks | `hljs-variable`, `hljs-type` | Yes, `INT` is `hljs-type` | Both are `hljs-number`, `1e5` stays plain | 21 case-insensitive functions excluding type tokens `INT`, `FLOAT`, `Float`. A `$` inside an identifier preserves its token boundaries. |
| PDF and EPUB (`syntaxes/rql.xml`) | `rql` blocks | `dsVariable`, `dsDataType` | Yes, `INT` is `dsDataType`, lowercase type names are excluded | Both are `dsDecVal`, `1e5` stays plain | Pandoc uses the same token rules as `rql-highlight.js`. |
