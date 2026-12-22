#!/usr/bin/env bash
# build-pdf.sh - builds a PDF (and optionally an EPUB) from the Markdown files of one book.
#
# Usage:
#   scripts/build-pdf.sh [--cover IMAGE] [--epub OUTPUT.epub] DIRECTORY SUBTITLE OUTPUT.pdf
#
#   DIRECTORY   directory with the SUMMARY.md that sets the page order
#   --cover     cover image on the first page; without it the PDF starts with a title page
#
# .github/workflows/deploy.yml calls this script for the book and for the test supplement.
# It needs pandoc, xelatex, mmdc, ImageMagick and rsvg-convert.

set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

COVER=""
EPUB=""
while [ $# -gt 0 ]; do
  case "$1" in
    --cover) COVER="$(realpath "$2")"; shift 2 ;;
    --epub)  EPUB="$2"; shift 2 ;;
    -*)      echo "Unknown option: $1" >&2; exit 1 ;;
    *)       break ;;
  esac
done
BOOK_DIR="${1:?}"
SUBTITLE="${2:?}"
PDF="${3:?}"
[ -f "$BOOK_DIR/SUMMARY.md" ] || { echo "File not found: $BOOK_DIR/SUMMARY.md" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

printf '{"args":["--no-sandbox","--disable-setuid-sandbox"]}' > "$WORK"/puppeteer.json

cat > "$WORK"/header.tex << 'TEXEOF'
\usepackage{caption}
\usepackage{float}
\floatplacement{figure}{H}
\usepackage{graphicx}
\setkeys{Gin}{keepaspectratio}
\usepackage{amssymb}
\usepackage{newunicodechar}
\newunicodechar{ℕ}{\ensuremath{\mathbb{N}}}
\newunicodechar{∖}{\ensuremath{\setminus}}
\newunicodechar{∎}{\ensuremath{\blacksquare}}
\newunicodechar{⚠}{{\fontspec{DejaVu Sans}\symbol{"26A0}}}
\usepackage{tcolorbox}
\usepackage{eso-pic}
\usepackage{titlesec}
\titlelabel{\thetitle.\quad}
\titleformat{\chapter}[display]
  {\normalfont\sffamily\huge\bfseries}
  {\chaptertitlename\ \thechapter}{20pt}{\Huge}
\titleformat*{\section}{\normalfont\sffamily\Large\bfseries}
\titleformat*{\subsection}{\normalfont\sffamily\large\bfseries}
\titleformat*{\subsubsection}{\normalfont\sffamily\normalsize\bfseries}
\usepackage{tocloft}
\renewcommand{\cftchapaftersnum}{.}
\renewcommand{\cftsecaftersnum}{.}
\renewcommand{\cftchapleader}{\cftdotfill{\cftdotsep}}
\cftsetpnumwidth{2.5em}
\cftsetrmarg{3em}
\setlength{\cftchapnumwidth}{2.5em}
\setlength{\cftsecindent}{2.5em}
\setlength{\cftsecnumwidth}{3em}
\setlength{\cftsubsecindent}{5.5em}
\tcbuselibrary{breakable}
\usepackage{mdframed}
\usepackage{fvextra}
\RecustomVerbatimEnvironment{Highlighting}{Verbatim}{commandchars=\\\{\},breaklines=true,breakanywhere=true,breaknonspaceingroup=true}
\AtBeginDocument{\RecustomVerbatimEnvironment{verbatim}{Verbatim}{breaklines=true,breakanywhere=true}}
\captionsetup{labelformat=empty,labelsep=none}
\newtcolorbox{calloutNote}{breakable,colback=green!8,colframe=green!45!black,fonttitle=\bfseries,title={Note}}
\newtcolorbox{calloutInfo}{breakable,colback=cyan!6,colframe=cyan!55!black,fonttitle=\bfseries,title={Info}}
\newtcolorbox{calloutWarning}{breakable,colback=orange!10,colframe=orange!70!black,fonttitle=\bfseries,title={Warning}}
\usepackage{needspace}
\usepackage{tikz}
\definecolor{rdbtlline}{gray}{0.72}
\definecolor{rdbtldot}{HTML}{20609F}
\newenvironment{rdbtimeline}{%
  \par\needspace{12\baselineskip}\begin{mdframed}[topline=false,rightline=false,bottomline=false,
    leftline=true,linewidth=1pt,linecolor=rdbtlline,
    leftmargin=6pt,rightmargin=0pt,innerleftmargin=18pt,innerrightmargin=0pt,
    innertopmargin=0pt,innerbottommargin=0pt,skipabove=10pt,skipbelow=10pt]}%
  {\end{mdframed}}
\newcommand{\rdbtldot}{%
  \tikz[overlay]{%
    \fill[white] (-18.5pt,0.6ex) circle (5.5pt);
    \draw[rdbtldot,line width=1pt] (-18.5pt,0.6ex) circle (4.5pt);
    \fill[rdbtldot] (-18.5pt,0.6ex) circle (2.4pt);}}
\newcommand{\rdbtlcitem}{\par\smallskip\noindent\rdbtldot}
\newcommand{\rdbtlitem}[1]{%
  \par\needspace{5\baselineskip}\medskip\noindent\rdbtldot
  \tcbox[on line,arc=2.4mm,boxrule=0.5pt,colframe=rdbtlline,colback=white,
    left=5pt,right=5pt,top=1pt,bottom=1pt]{\sffamily\bfseries\small #1}%
  \par\smallskip}
TEXEOF

COVER_ARGS=()
if [ -n "$COVER" ]; then
cat >> "$WORK"/header.tex << 'TITLEEOF'
\let\origmaketitle\maketitle
\renewcommand{\maketitle}{\AtEndDocument{\clearpage\origmaketitle}}
TITLEEOF

cat > "$WORK"/cover.tex << COVEOF
\thispagestyle{empty}
\AddToShipoutPictureBG*{%
  \AtPageLowerLeft{%
    \includegraphics[width=\paperwidth,height=\paperheight,keepaspectratio=false]{$COVER}%
  }%
}
\null
\clearpage
COVEOF
COVER_ARGS=(--include-before-body="$WORK"/cover.tex)
fi

cat > "$WORK"/fix_math.lua << 'LUAEOF'
function Math(elem)
    local text = elem.text
    -- \\X → \X: double-escaped specials written for Markdown, need single for LaTeX
    text = text:gsub("\\\\([{}!,;:#&%%])", "\\%1")
    -- \\\\ → \\: Markdown-escaped LaTeX line-break (array row separator)
    text = text:gsub("\\\\\\\\", "\\\\")
    return pandoc.Math(elem.mathtype, text)
end
LUAEOF

cat > "$WORK"/codeblock.lua << 'CODELUAEOF'
local box = "[linewidth=0.5pt,linecolor=gray!50,backgroundcolor=gray!8," ..
            "innerleftmargin=8pt,innerrightmargin=8pt," ..
            "innertopmargin=5pt,innerbottommargin=5pt," ..
            "skipabove=6pt,skipbelow=4pt]"
function CodeBlock(el)
  if FORMAT:match("latex") then
    return {
      pandoc.RawBlock("latex", "\\begin{mdframed}" .. box),
      el,
      pandoc.RawBlock("latex", "\\end{mdframed}")
    }
  end
end
function Table(el)
  if not FORMAT:match("latex") then return end
  if #el.head.rows == 0 then return end
  local first_cell = el.head.rows[1].cells[1]
  if not first_cell then return end
  if pandoc.utils.stringify(first_cell.content) ~= "Test name" then return end
  for _, body in ipairs(el.bodies) do
    for _, row in ipairs(body.body) do
      if #row.cells >= 2 then
        local cell = row.cells[2]
        cell.content:insert(1,
          pandoc.RawBlock("latex", "\\vspace*{\\baselineskip}"))
      end
    end
  end
  return el
end
CODELUAEOF

cat > "$WORK"/table_breaks.lua << 'TABLELUAEOF'
local function break_identifier(text, make_inline, separators)
  if not text:match(separators) and not text:match('[a-z%d][A-Z]') and #text < 24 then return nil end

  local result = pandoc.List()
  local start = 1
  for i = 1, #text - 1 do
    local char = text:sub(i, i)
    local next_char = text:sub(i + 1, i + 1)
    local camel_case = char:match('[a-z%d]') and next_char:match('[A-Z]')
    local long_part = i - start + 1 >= 16 and char:match('%w') and next_char:match('%w')
    if (char:match(separators) and next_char ~= ':') or camel_case or long_part then
      result:insert(make_inline(text:sub(start, i)))
      result:insert(pandoc.RawInline('latex', '\\allowbreak{}'))
      start = i + 1
    end
  end
  if start <= #text then
    result:insert(make_inline(text:sub(start)))
  end
  return result
end

local function customize_table_layout(element)
  if #element.head.rows == 0 then return end
  local first_cell = element.head.rows[1].cells[1]
  if not first_cell then return end

  local first_heading = pandoc.utils.stringify(first_cell.content)
  local widths
  if #element.colspecs == 5 and first_heading == "Field" then
    widths = {0.23, 0.21, 0.19, 0.18, 0.19}
  elseif #element.colspecs == 3 and first_heading == "Written in SELECT" then
    widths = {0.31, 0.43, 0.26}
  elseif #element.colspecs == 3 and first_heading == "Unit" then
    widths = {0.30, 0.27, 0.43}
  elseif #element.colspecs == 3 and first_heading == "State" then
    widths = {0.25, 0.37, 0.38}
  elseif #element.colspecs == 3 and first_heading == "Key" then
    widths = {0.26, 0.18, 0.56}
  elseif #element.colspecs == 3 and (first_heading == "Unit case within ut_compiler"
      or first_heading == "CTest entry and integration scenario source") then
    widths = {0.43, 0.34, 0.23}
  elseif #element.colspecs == 2 and first_heading == "Option"
      and pandoc.utils.stringify(element):find("xqrywait", 1, true) then
    widths = {0.25, 0.75}
  elseif #element.colspecs == 2 and first_heading == "Area" then
    widths = {0.23, 0.77}
  else
    return
  end

  for index, width in ipairs(widths) do
    element.colspecs[index] = {element.colspecs[index][1], width}
  end

  local function pad_first_cell(row)
    local cell = row.cells[1]
    local block = cell and cell.content[1]
    if block and block.content then
      block.content:insert(1, pandoc.RawInline("latex", "\\setlength{\\leftskip}{0.5em}"))
    end
  end

  for _, row in ipairs(element.head.rows) do pad_first_cell(row) end
  for _, body in ipairs(element.bodies) do
    for _, row in ipairs(body.body) do pad_first_cell(row) end
  end
end

function Code(element)
  if not FORMAT:match('latex') then return nil end
  if element.text:match('^%x+$') and #element.text >= 32 then
    local parts = pandoc.List()
    for i = 1, #element.text, 8 do
      if i > 1 then parts:insert(pandoc.RawInline('latex', '\\allowbreak{}')) end
      parts:insert(pandoc.Code(element.text:sub(i, i + 7), element.attr))
    end
    return parts
  end
  return break_identifier(element.text, function(text) return pandoc.Code(text, element.attr) end, '[._/:]')
end

function Link(element)
  if not FORMAT:match('latex') then return nil end
  if #element.content ~= 1 or element.content[1].t ~= 'Str' then return nil end
  local label = element.content[1].text
  if not label:match('^[%w_./:~%-]+$') then return nil end
  local parts = break_identifier(label, pandoc.Str, '[._/:~%-]')
  if parts then
    element.content = parts
    return element
  end
end

function Header(element)
  if FORMAT:match('latex') and element.level >= 4 then
    return {pandoc.RawBlock('latex', '\\Needspace{8\\baselineskip}'), element}
  end
end

function Table(element)
  if not FORMAT:match('latex') then return nil end
  customize_table_layout(element)
  return element
end
TABLELUAEOF

cat > "$WORK"/timeline.lua << 'TLLUAEOF'
function Div(el)
  if not FORMAT:match("latex") then return nil end
  if not el.classes:includes("timeline") then return nil end
  local compact = el.classes:includes("compact")
  local out = {pandoc.RawBlock("latex", "\\begin{rdbtimeline}")}
  for _, block in ipairs(el.content) do
    if block.t == "BulletList" then
      for _, item in ipairs(block.content) do
        local first = item[1]
        if compact then
          local head = pandoc.Para({pandoc.RawInline("latex", "\\rdbtlcitem{}")})
          head.content:extend(first.content)
          table.insert(out, head)
        else
          local head = pandoc.Plain({pandoc.RawInline("latex", "\\rdbtlitem{")})
          head.content:extend(first.content)
          head.content:insert(pandoc.RawInline("latex", "}"))
          table.insert(out, head)
        end
        for i = 2, #item do table.insert(out, item[i]) end
      end
    else
      table.insert(out, block)
    end
  end
  table.insert(out, pandoc.RawBlock("latex", "\\end{rdbtimeline}"))
  return out
end
TLLUAEOF

cat > "$WORK"/callouts.lua << 'CALLUAEOF'
local envs = {Note="calloutNote", Info="calloutInfo",
              Warning="calloutWarning", NOTE="calloutNote",
              Download="calloutInfo"}
local function get_env(text)
    for k, v in pairs(envs) do
        if text:find(k, 1, true) then return v end
    end
end
function BlockQuote(el)
    if #el.content == 0 then return el end
    local first = el.content[1]
    if first.t ~= "Para" or #first.content == 0 then return el end
    local head = first.content[1]
    if head.t ~= "Strong" then return el end
    local env = get_env(pandoc.utils.stringify(head))
    if not env then return el end
    local body = {}
    local rest = {}
    for i = 2, #first.content do table.insert(rest, first.content[i]) end
    while #rest > 0 and rest[1].t == "Space" do table.remove(rest, 1) end
    if #rest > 0 then table.insert(body, pandoc.Para(rest)) end
    for i = 2, #el.content do table.insert(body, el.content[i]) end
    local out = {pandoc.RawBlock("latex", "\\begin{"..env.."}")}
    for _, b in ipairs(body) do table.insert(out, b) end
    table.insert(out, pandoc.RawBlock("latex", "\\end{"..env.."}"))
    return out
end
CALLUAEOF

# Parse SUMMARY.md for file order and nesting level, assign unique anchors
# per page/heading/HTML anchor, rewrite internal links (including directories,
# bibliography numbers and duplicate headings) before merging, then demote
# headings so subsections (indent 2) get # -> ##, sub-subsections # -> ###, etc.
python3 - "$BOOK_DIR" "$WORK" << 'PYEOF'
import os, re, subprocess, sys, unicodedata
from pathlib import Path
from urllib.parse import unquote
REPO_DIR = Path(sys.argv[1]).resolve()
WORK_DIR = Path(sys.argv[2])
MERMAID_DIR = str(WORK_DIR / 'mermaid')
os.makedirs(MERMAID_DIR, exist_ok=True)
mermaid_n = [0]
LATIN_ASCII_MAP = str.maketrans({
    '\u0142': 'l', '\u0141': 'l',
    '\u00f8': 'o', '\u00d8': 'o',
    '\u0111': 'd', '\u0110': 'd',
    '\u00df': 'ss',
})
ASSET_SUFFIXES = {'.svg', '.png', '.jpg', '.jpeg', '.gif', '.webp'}
def expand_includes(text, d):
    def replace_include(m):
        include_path = (d / m.group(1)).resolve()
        try:
            include_path.relative_to(REPO_DIR)
        except ValueError:
            raise ValueError(f'Include outside repository: {m.group(1)}')
        if not include_path.is_file():
            raise FileNotFoundError(f'Included file not found: {include_path}')
        content = include_path.read_text()
        trailing_nl = m.group(2) or ''
        if trailing_nl and content.endswith('\n'):
            return content
        return content + trailing_nl
    return re.sub(r'\{\{#include\s+([^}\s]+)\s*\}\}(\r?\n)?', replace_include, text)
def render_mermaid(content):
    mermaid_n[0] += 1
    idx = mermaid_n[0]
    mmd = f'{MERMAID_DIR}/d{idx}.mmd'
    png = f'{MERMAID_DIR}/d{idx}.png'
    content = content.strip()
    Path(mmd).write_text(content)
    rendered = subprocess.run(
        ['mmdc', '-i', mmd, '-o', png, '-p', str(WORK_DIR / 'puppeteer.json')],
        capture_output=True, text=True
    )
    if rendered.returncode != 0 or not os.path.exists(png):
        raise RuntimeError(f'Mermaid rendering failed for diagram {idx}:\n{rendered.stderr}')
    subprocess.run(['convert', png, '-trim', '+repage', png], check=True)
    pdfw = re.search(r'^%%\s+pdf-width:\s*(\S+)', content, re.MULTILINE)
    if pdfw:
        width = pdfw.group(1)
    else:
        dtype = next((l for l in content.split('\n') if not l.strip().startswith('%%')), '').lower().strip()
        width = '85%' if any(k in dtype for k in ('sequence', 'timeline', ' lr')) else '50%'
    pdfh = re.search(r'^%%\s+pdf-height:\s*(\S+)', content, re.MULTILINE)
    attrs = [f'width={width}']
    if pdfh:
        attrs.append(f'height={pdfh.group(1)}')
    return f'![Diagram]({png}){{{" ".join(attrs)}}}\n'
def render_mermaid_blocks(text):
    out = []
    for is_fence, chunk in iter_fence_segments(text):
        if is_fence:
            lines = chunk.splitlines(keepends=True)
            if len(lines) >= 2 and re.match(r'^ {0,3}(`{3,}|~{3,})[ \t]*mermaid[ \t]*$', lines[0].rstrip('\r\n')):
                nl = '\n' if lines[-1].endswith('\n') else ''
                out.append(render_mermaid(''.join(lines[1:-1])) + nl)
                continue
        out.append(chunk)
    return ''.join(out)
def fix_figure(m, d):
    src_m = re.search(r'src="([^"]+)"', m.group(0))
    if not src_m:
        return m.group(0)
    src = src_m.group(1)
    cap_m = re.search(r'<figcaption[^>]*>(.*?)</figcaption>', m.group(0), re.DOTALL)
    cap = re.sub(r'<[^>]+>', '', cap_m.group(1)).strip() if cap_m else ''
    link_m = re.search(r'<img[^>]+data-pdf-link="([^"]+)"', m.group(0))
    if link_m:
        return f'Animation available in the HTML version: <{link_m.group(1)}>\n\n*{cap}*\n'
    if not src.startswith(('http://', 'https://', '/')):
        src = str((d / src).resolve())
    if src.lower().endswith('.gif'):
        png = src[:-4] + '.png'
        if not os.path.exists(png):
            subprocess.run(['convert', src + '[0]', png], check=False)
        src = png if os.path.exists(png) else None
    if not src:
        return (f'*[{cap}]*\n' if cap else '')
    wm = (re.search(r'<img[^>]+data-pdf-width="([^"]+)"', m.group(0))
          or re.search(r'<img[^>]+width="([^"]+)"', m.group(0)))
    hm = re.search(r'<img[^>]+data-pdf-height="([^"]+)"', m.group(0))
    attrs = []
    if wm:
        attrs.append(f'width={wm.group(1)}')
    if hm:
        attrs.append(f'height={hm.group(1)}')
    wattr = f'{{{" ".join(attrs)}}}' if attrs else ''
    return f'![{cap}]({src}){wattr}\n'
def transform_outside_fences(text, fn):
    return ''.join(
        chunk if is_fence else fn(chunk)
        for is_fence, chunk in iter_fence_segments(text)
    )
def demote_headings(text, levels):
    if levels == 0:
        return text
    def replace(m):
        return m.group(1) + '#' * min(len(m.group(2)) + levels, 6) + m.group(3)
    return transform_outside_fences(
        text,
        lambda chunk: re.sub(r'^( {0,3})(#{1,6})([ \t]|$)', replace, chunk, flags=re.MULTILINE)
    )
def iter_fence_segments(text):
    in_fence = False
    fence_char = ''
    fence_len = 0
    buf = []
    for line in text.splitlines(keepends=True):
        fm = re.match(r'^ {0,3}(`{3,}|~{3,})(.*)$', line.rstrip('\r\n'))
        if fm:
            fc, fl, rest = fm.group(1)[0], len(fm.group(1)), fm.group(2)
            if not in_fence and not (fc == '`' and '`' in rest):
                if buf:
                    yield False, ''.join(buf)
                    buf = []
                in_fence, fence_char, fence_len = True, fc, fl
                buf.append(line)
                continue
            if in_fence and fc == fence_char and fl >= fence_len and rest.strip() == '':
                buf.append(line)
                yield True, ''.join(buf)
                buf = []
                in_fence = False
                continue
        buf.append(line)
    if buf:
        yield in_fence, ''.join(buf)
def strip_heading_inline_md(text):
    code_slots = []
    def stash_code(m):
        code_slots.append(m.group(2))
        return f'\x00CODE{len(code_slots) - 1}\x00'
    s = re.sub(r'(`+)(.+?)\1', stash_code, text)
    s = re.sub(r'!\[([^\]]*)\]\([^)]*\)', r'\1', s)
    s = re.sub(r'\[([^\]]+)\]\([^)]*\)', r'\1', s)
    s = re.sub(r'<[^>]+>', '', s)
    s = re.sub(r'\\([\\`*_{}\[\]()#+\-.!~<>|])', r'\1', s)
    s = re.sub(r'\*\*(.+?)\*\*', r'\1', s)
    s = re.sub(r'__(.+?)__', r'\1', s)
    s = re.sub(r'\*(.+?)\*', r'\1', s)
    s = re.sub(r'(?<!\w)_(.+?)_(?!\w)', r'\1', s)
    for idx, val in enumerate(code_slots):
        s = s.replace(f'\x00CODE{idx}\x00', val)
    return s
def mdbook_slug(text):
    plain = strip_heading_inline_md(text)
    out = []
    for ch in plain.strip().lower():
        if ch.isalnum() or ch in ('-', '_'):
            out.append(ch)
        elif ch.isspace():
            out.append('-')
    return ''.join(out)
def ascii_slug(text):
    s = text.translate(LATIN_ASCII_MAP)
    s = unicodedata.normalize('NFKD', s).encode('ascii', 'ignore').decode('ascii').lower()
    s = re.sub(r'[^a-z0-9-]+', '-', s)
    return re.sub(r'-{2,}', '-', s).strip('-')
def make_unique_id(prefix, hint, used_ids):
    slug = ascii_slug(hint)
    base = f'{prefix}-{slug}' if slug else prefix
    cand = base
    n = 2
    while cand in used_ids:
        cand = f'{base}-{n}'
        n += 1
    used_ids.add(cand)
    return cand
def transform_outside_code_spans(chunk, fn):
    out = []
    i = 0
    n = len(chunk)
    plain_start = 0
    while i < n:
        if chunk[i] == '`':
            j = i
            while j < n and chunk[j] == '`':
                j += 1
            ticks = chunk[i:j]
            end = chunk.find(ticks, j)
            if end != -1:
                if i > plain_start:
                    out.append(fn(chunk[plain_start:i]))
                out.append(chunk[i:end + len(ticks)])
                i = end + len(ticks)
                plain_start = i
                continue
            i = j
            continue
        i += 1
    if plain_start < n:
        out.append(fn(chunk[plain_start:]))
    return ''.join(out)
def index_page_anchors(rel_path, page_prefix, text, used_ids, page_anchor, anchor_map):
    seen_slugs = {}
    out_segments = []
    def replace_html_anchor(segment):
        def repl(m):
            raw_id = m.group(1)
            inner = m.group(2)
            uid = make_unique_id(page_prefix, raw_id, used_ids)
            anchor_map[(rel_path, raw_id)] = uid
            anchor_map.setdefault((rel_path, raw_id.lower()), uid)
            return f'[{inner}]{{#{uid}}}' if inner.strip() else f'[]{{#{uid}}}'
        return re.sub(
            r'<a\b(?![^>]*\bhref=)[^>]*\b(?:id|name)="([^"]+)"[^>]*>(.*?)</a>',
            repl, segment, flags=re.DOTALL
        )
    for is_fence, chunk in iter_fence_segments(text):
        if is_fence:
            out_segments.append(chunk)
            continue
        lines_out = []
        for line in chunk.splitlines(keepends=True):
            nl = '\n' if line.endswith('\n') else ''
            body = line[:-1] if nl else line
            if body.endswith('\r'):
                body = body[:-1]
                nl = '\r' + nl
            hm = re.match(r'^( {0,3})(#{1,6})(?:[ \t]+(.*?))?[ \t]*$', body)
            if hm:
                indent, hashes, raw_title = hm.group(1), hm.group(2), (hm.group(3) or '').strip()
                raw_title = re.sub(r'[ \t]+#+$', '', raw_title).strip()
                base_slug = mdbook_slug(raw_title)
                cnt = seen_slugs.get(base_slug, 0)
                seen_slugs[base_slug] = cnt + 1
                slug = base_slug if cnt == 0 else f'{base_slug}-{cnt}'
                uid = make_unique_id(page_prefix, slug, used_ids)
                anchor_map[(rel_path, slug)] = uid
                if re.search(r'\s+\{[^{}]+\}$', raw_title):
                    alt_base = mdbook_slug(re.sub(r'\s+\{[^{}]+\}$', '', raw_title))
                    anchor_map.setdefault((rel_path, alt_base), uid)
                if rel_path not in page_anchor:
                    page_anchor[rel_path] = uid
                lines_out.append(f'{indent}{hashes} {raw_title} {{#{uid}}}{nl}')
            else:
                lines_out.append(transform_outside_code_spans(line, replace_html_anchor))
        out_segments.append(''.join(lines_out))
    result = ''.join(out_segments)
    if rel_path not in page_anchor:
        uid = make_unique_id(page_prefix, '', used_ids)
        page_anchor[rel_path] = uid
        result = f'[]{{#{uid}}}\n\n{result}'
    return result
def resolve_target(src_rel, raw_url, dir_index, page_anchor, anchor_map):
    if not raw_url or re.match(r'^[a-zA-Z][a-zA-Z0-9+.-]*:', raw_url):
        return 'external', raw_url
    path_part, has_frag, frag_part = raw_url.partition('#')
    path_dec = unquote(path_part)
    frag_dec = unquote(frag_part)
    if path_dec == '':
        target_rel = src_rel
    else:
        resolved = (REPO_DIR / Path(src_rel).parent / path_dec).resolve()
        try:
            rel_resolved = resolved.relative_to(REPO_DIR).as_posix()
        except ValueError:
            raise ValueError(f'Local link outside repository: {raw_url!r} in {src_rel}')
        if resolved.is_dir():
            dir_key = '' if rel_resolved == '.' else rel_resolved
            if dir_key not in dir_index:
                raise ValueError(f'Directory link has no README in SUMMARY.md: {raw_url!r} in {src_rel}')
            target_rel = dir_index[dir_key]
        elif rel_resolved in page_anchor:
            target_rel = rel_resolved
        elif resolved.is_file() and resolved.suffix.lower() in ASSET_SUFFIXES:
            return 'asset', str(resolved)
        else:
            raise ValueError(f'Unresolved local link {raw_url!r} (-> {rel_resolved!r}) in {src_rel}')
    if has_frag and frag_dec != '':
        uid = anchor_map.get((target_rel, frag_dec)) or anchor_map.get((target_rel, frag_dec.lower()))
        if not uid:
            raise ValueError(
                f'Unresolved anchor #{frag_dec!r} in {target_rel} (linked as {raw_url!r} from {src_rel})'
            )
        return 'internal', f'#{uid}'
    return 'internal', f'#{page_anchor[target_rel]}'
def rewrite_chunk_links(rel_path, chunk, dir_index, page_anchor, anchor_map):
    out = []
    i = 0
    n = len(chunk)
    while i < n:
        ch = chunk[i]
        if ch == '`':
            j = i
            while j < n and chunk[j] == '`':
                j += 1
            ticks = chunk[i:j]
            end = chunk.find(ticks, j)
            if end != -1:
                out.append(chunk[i:end + len(ticks)])
                i = end + len(ticks)
                continue
            out.append(ticks)
            i = j
            continue
        if ch == '\\' and i + 1 < n:
            out.append(chunk[i:i + 2])
            i += 2
            continue
        if ch == '!' and i + 1 < n and chunk[i + 1] == '[':
            out.append('![')
            i += 2
            continue
        if ch == '[':
            j = i + 1
            depth = 1
            while j < n and depth > 0:
                c = chunk[j]
                if c == '\\' and j + 1 < n:
                    j += 2
                    continue
                if c == '`':
                    k = j
                    while k < n and chunk[k] == '`':
                        k += 1
                    ticks = chunk[j:k]
                    end = chunk.find(ticks, k)
                    if end != -1:
                        j = end + len(ticks)
                        continue
                    j = k
                    continue
                if c == '\n' and j + 1 < n and chunk[j + 1] == '\n':
                    break
                if c == '[':
                    depth += 1
                elif c == ']':
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            if depth == 0 and j + 1 < n and chunk[j + 1] == '(':
                k = j + 2
                while k < n and chunk[k] in ' \t':
                    k += 1
                label = chunk[i + 1:j]
                if k < n and chunk[k] == '<':
                    end_url = chunk.find('>', k + 1)
                    m_close = chunk.find(')', end_url + 1) if end_url != -1 else -1
                    if end_url != -1 and m_close != -1:
                        url = chunk[k + 1:end_url]
                        title_suffix = chunk[end_url + 1:m_close]
                        kind, new_target = resolve_target(rel_path, url, dir_index, page_anchor, anchor_map)
                        if kind == 'external':
                            out.append(chunk[i:m_close + 1])
                        elif kind == 'internal':
                            out.append(f'[{label}]({new_target}{title_suffix})')
                        elif kind == 'asset' and label.strip().startswith('!['):
                            out.append(label)
                        else:
                            raise ValueError(f'Local link to non-page asset {url!r} in {rel_path}')
                        i = m_close + 1
                        continue
                else:
                    pdepth = 1
                    m = k
                    in_quote = None
                    while m < n and pdepth > 0:
                        c = chunk[m]
                        if c == '\\' and m + 1 < n:
                            m += 2
                            continue
                        if in_quote:
                            if c == in_quote:
                                in_quote = None
                            m += 1
                            continue
                        if c in ('"', "'"):
                            in_quote = c
                            m += 1
                            continue
                        if c == '(':
                            pdepth += 1
                        elif c == ')':
                            pdepth -= 1
                            if pdepth == 0:
                                break
                        elif c == '\n':
                            break
                        m += 1
                    if pdepth == 0:
                        dest_raw = chunk[k:m].strip()
                        parts_dest = dest_raw.split(None, 1)
                        url = parts_dest[0] if parts_dest else ''
                        title_suffix = f' {parts_dest[1]}' if len(parts_dest) > 1 else ''
                        kind, new_target = resolve_target(rel_path, url, dir_index, page_anchor, anchor_map)
                        if kind == 'external':
                            out.append(chunk[i:m + 1])
                        elif kind == 'internal':
                            out.append(f'[{label}]({new_target}{title_suffix})')
                        elif kind == 'asset' and label.strip().startswith('!['):
                            out.append(label)
                        else:
                            raise ValueError(f'Local link to non-page asset {url!r} in {rel_path}')
                        i = m + 1
                        continue
        out.append(ch)
        i += 1
    def rewrite_html_href(segment):
        def repl(m):
            before, url, after, inner = m.group(1), m.group(2), m.group(3), m.group(4)
            kind, new_target = resolve_target(rel_path, url, dir_index, page_anchor, anchor_map)
            if kind == 'external':
                return m.group(0)
            if kind == 'internal':
                return f'<a{before}href="{new_target}"{after}>{inner}</a>'
            if kind == 'asset' and ('<img' in inner or inner.strip().startswith('![')):
                return inner
            raise ValueError(f'Local HTML link to non-page asset {url!r} in {rel_path}')
        return re.sub(
            r'<a\b([^>]*?)\bhref="([^"]+)"([^>]*)>(.*?)</a>',
            repl, segment, flags=re.DOTALL
        )
    return transform_outside_code_spans(''.join(out), rewrite_html_href)
def rewrite_page_links(rel_path, text, dir_index, page_anchor, anchor_map):
    out_segments = []
    for is_fence, chunk in iter_fence_segments(text):
        if is_fence:
            out_segments.append(chunk)
        else:
            out_segments.append(rewrite_chunk_links(rel_path, chunk, dir_index, page_anchor, anchor_map))
    return ''.join(out_segments)
summary = (REPO_DIR / 'SUMMARY.md').read_text()
file_entries = []
for line in summary.splitlines():
    match = re.match(r'^( *)\*.*\(([^)]+\.md)\)', line)
    if match:
        level = len(match.group(1)) // 2
        filepath = match.group(2)
        if (REPO_DIR / filepath).exists():
            rel_path = (REPO_DIR / filepath).resolve().relative_to(REPO_DIR).as_posix()
            file_entries.append((rel_path, level))
dir_index = {}
for rel_path, _ in file_entries:
    p = Path(rel_path)
    if p.name.lower() == 'readme.md':
        dir_key = '' if str(p.parent) == '.' else p.parent.as_posix()
        dir_index[dir_key] = rel_path
used_ids = set()
page_anchor = {}
anchor_map = {}
prepared_pages = []
for page_idx, (rel_path, level) in enumerate(file_entries, 1):
    d = (REPO_DIR / rel_path).parent.resolve()
    text = (REPO_DIR / rel_path).read_text()
    text = expand_includes(text, d)
    text = transform_outside_fences(
        text,
        lambda chunk: re.sub(r'<div class="no-print">.*?</div>', '', chunk, flags=re.DOTALL)
    )
    text = render_mermaid_blocks(text)
    text = transform_outside_fences(
        text,
        lambda chunk: transform_outside_code_spans(chunk, lambda s: s.replace('✔', '$\\checkmark$'))
    )
    text = transform_outside_fences(
        text,
        lambda chunk: re.sub(r'<figure>.*?</figure>', lambda m, d=d: fix_figure(m, d), chunk, flags=re.DOTALL)
    )
    def fix_img(m, d=d):
        alt, src = m.group(1), m.group(2)
        if src.startswith(('http://', 'https://', '/')):
            return m.group(0)
        return f'![{alt}]({(d / src).resolve()})'
    text = transform_outside_fences(
        text,
        lambda chunk: re.sub(r'!\[([^\]]*)\]\(([^)\s]+)\)', fix_img, chunk)
    )
    text = index_page_anchors(rel_path, f'p{page_idx:02d}', text, used_ids, page_anchor, anchor_map)
    prepared_pages.append((rel_path, level, text))
parts = []
for rel_path, level, text in prepared_pages:
    text = rewrite_page_links(rel_path, text, dir_index, page_anchor, anchor_map)
    text = demote_headings(text, level)
    parts.append(text)
combined = '\n\n'.join(parts)
# Lift _Fig. N. Caption_ from after any image (mermaid or Markdown) into alt text so pandoc renders
# a proper figure caption kept on the same page as the image (float H)
combined = transform_outside_fences(
    combined,
    lambda chunk: re.sub(
        r'!\[[^\]]*\]\(([^)]+)\)(\{[^}]*\})?\n+_(Fig\.[^_\n]+)_',
        lambda m: f'![{m.group(3)}]({m.group(1)}){m.group(2) or ""}',
        chunk
    )
)
(WORK_DIR / 'combined.md').write_text(combined)
PYEOF

pandoc "$WORK"/combined.md \
  --from markdown+tex_math_double_backslash \
  --syntax-definition=syntaxes/rql.xml \
  --syntax-definition=syntaxes/desc.xml \
  --syntax-definition=syntaxes/rasm.xml \
  --lua-filter "$WORK"/codeblock.lua \
  --lua-filter "$WORK"/callouts.lua \
  --lua-filter "$WORK"/fix_math.lua \
  --lua-filter "$WORK"/table_breaks.lua \
  --lua-filter "$WORK"/timeline.lua \
  --include-in-header="$WORK"/header.tex \
  "${COVER_ARGS[@]}" \
  --pdf-engine=xelatex \
  --number-sections \
  --toc --toc-depth=2 \
  --top-level-division=chapter \
  -V secnumdepth=1 \
  --standalone \
  -V lang=en \
  -V geometry:margin=2.5cm \
  -V fontsize=11pt \
  -V documentclass=report \
  -V mainfont="DejaVu Serif" \
  -V sansfont="DejaVu Sans" \
  -V monofont="DejaVu Sans Mono" \
  --metadata title="RetractorDB" \
  --metadata subtitle="$SUBTITLE" \
  --metadata author="Michal Widera" \
  --metadata date="$(date +%Y-%m-%d) · commit $(git rev-parse --short HEAD)" \
  -o "$PDF"

if [ -n "$EPUB" ]; then
pandoc "$WORK"/combined.md \
  --from markdown+tex_math_double_backslash \
  --syntax-definition=syntaxes/rql.xml \
  --syntax-definition=syntaxes/desc.xml \
  --syntax-definition=syntaxes/rasm.xml \
  --mathml \
  --lua-filter "$WORK"/codeblock.lua \
  --lua-filter "$WORK"/callouts.lua \
  --lua-filter "$WORK"/fix_math.lua \
  --number-sections \
  --toc --toc-depth=2 \
  --top-level-division=chapter \
  --standalone \
  -V lang=en \
  --epub-cover-image="$COVER" \
  --metadata title="RetractorDB" \
  --metadata subtitle="$SUBTITLE" \
  --metadata author="Michal Widera" \
  --metadata date="$(date +%Y-%m-%d)" \
  --metadata description="RetractorDB · commit $(git rev-parse --short HEAD)" \
  -o "$WORK"/book.epub
python3 scripts/epub_svg.py "$WORK"/book.epub "$EPUB"
fi
