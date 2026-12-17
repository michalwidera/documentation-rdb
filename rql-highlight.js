(function () {
    "use strict";

    if (typeof window.hljs === "undefined") {
        return;
    }

    window.hljs.registerLanguage("rql", function () {
        const blockComment = {
            className: "comment",
            begin: /\/\*/,
            end: /\*\//,
            contains: ["self"],
        };

        // highlight.js 10.x strips RegExp flags such as /i when compiling mode
        // patterns, so case-insensitive scalar functions (src/include/rqlFunctions.hpp)
        // are expanded into explicit character classes while keeping lexer type
        // tokens (INT, FLOAT, Float) out of built-in function matches.
        function ciWord(word) {
            return word
                .split("")
                .map(function (ch) {
                    if (ch >= "a" && ch <= "z") {
                        return "[" + ch.toUpperCase() + ch + "]";
                    }
                    return ch;
                })
                .join("");
        }

        const scalarFunctions = [
            "sqrt",
            "ceil",
            "floor",
            "abs",
            "round",
            "trunc",
            "sin",
            "cos",
            "exp",
            "tan",
            "log2",
            "log",
            "isnull",
            "null2zero",
            "iszero",
            "isnonzero",
            "length",
            "to_integer",
            "to_float",
            "to_double",
            "to_string",
            "real",
            "str",
        ]
            .map(ciWord)
            .join("|");

        const scalarFnPattern = new RegExp(
            "(?<![A-Za-z_$0-9])(?:" +
                scalarFunctions +
                "|(?!INT(?![A-Za-z_$0-9]))" +
                ciWord("int") +
                "|(?!FLOAT(?![A-Za-z_$0-9])|Float(?![A-Za-z_$0-9]))" +
                ciWord("float") +
                ")(?![A-Za-z_$0-9])(?=\\s*\\()"
        );

        return {
            name: "RetractorQL",
            aliases: ["rql"],
            keywords: {
                $pattern: /[A-Za-z][A-Za-z_$0-9]*/,
                keyword:
                    "SELECT select STREAM stream FROM from DECLARE declare RETENTION retention " +
                    "FILE file BINFILE binfile BFILE bfile TEXTFILE textfile TFILE tfile DEVICE device " +
                    "STORAGE storage ROTATION rotation SUBSTRAT substrat RULE rule " +
                    "DISPOSABLE disposable ONESHOT oneshot LOOP loop HOLD hold TIMEOUT timeout VOLATILE volatile " +
                    "PERSISTENT persistent DEFAULT default ON on WHEN when DUMP dump SYSTEM system DO do TO to " +
                    "LET let VAR var SET set AND and OR or NOT not",
                type: "BYTE Byte CHAR Char STRING String UINT Uint INTEGER Integer INT FLOAT Float DOUBLE Double RATIONAL Rational",
                literal:
                    "MEMORY memory DIRECT direct POSIX posix POSIXSHD posixshd " +
                    "GENERIC generic",
                built_in: "MIN min MAX max AVG avg SUMC sumc",
            },
            contains: [
                {
                    className: "comment",
                    begin: /^[ \t]*#/,
                    end: /$/,
                },
                {
                    className: "comment",
                    begin: /\/\//,
                    end: /$/,
                },
                blockComment,
                {
                    className: "string",
                    begin: /'/,
                    end: /'/,
                    contains: [
                        {
                            className: "char.escape",
                            begin: /''/,
                            relevance: 0,
                        },
                    ],
                },
                {
                    className: "built_in",
                    begin: scalarFnPattern,
                },
                // LET/VAR declaration names and their shared ?NAME reference (#440, #531).
                {
                    className: "keyword",
                    begin: /(?<![A-Za-z_$0-9])(?:LET|let|VAR|var)\s+(?=[A-Za-z][A-Za-z_0-9]*(?![A-Za-z_$0-9]))/,
                    starts: { className: "variable", end: /[A-Za-z][A-Za-z_0-9]*/ },
                },
                {
                    className: "variable",
                    begin: /\?[A-Za-z][A-Za-z_0-9]*(?![A-Za-z_$0-9])/,
                    relevance: 0,
                },
                {
                    className: "number",
                    variants: [
                        { begin: /(?<![A-Za-z_$0-9])\d+\/\d+(?![A-Za-z_$0-9])/ },
                        { begin: /(?<![A-Za-z_$0-9])(?:\d+(?:\.\d*)?|\.\d+)E[+-]?\d+(?![A-Za-z_$0-9])/ },
                        { begin: /(?<![A-Za-z_$0-9])(?:\d+\.\d*|\.\d+)(?![A-Za-z_$0-9])/ },
                        { begin: /(?<![A-Za-z_$0-9])\d+(?![A-Za-z_$0-9])/ },
                    ],
                    relevance: 0,
                },
                {
                    className: "keyword",
                    begin: /(?:!=|>=|<=|\|\||::|(?<![A-Za-z_$0-9])\$(?![A-Za-z_$0-9])|[=<>!#&%@+:*/~^|-])/,
                    relevance: 0,
                },
            ],
        };
    });

    document.querySelectorAll("pre code.language-rql").forEach(function (block) {
        block.removeAttribute("data-highlighted");
        if (typeof window.hljs.highlightElement === "function") {
            window.hljs.highlightElement(block);
        } else {
            window.hljs.highlightBlock(block);
        }
    });
})();
