"""Make the SVG copies embedded by Pandoc conform to EPUB 3."""

import sys
from xml.dom import minidom
from zipfile import ZipFile


def epub_svg(data):
    with minidom.parseString(data) as doc:
        # Graphviz includes an external SVG 1.1 DTD. EPUB forbids external entities.
        if doc.doctype:
            doc.removeChild(doc.doctype)
        # draw.io stores an editable diagram in a non-standard root attribute.
        if doc.documentElement.hasAttribute("content"):
            doc.documentElement.removeAttribute("content")
        for font in doc.getElementsByTagNameNS("http://www.w3.org/1999/xhtml", "font"):
            doc.renameNode(font, font.namespaceURI, "span")

        # Octave can emit the same clipping rectangle for several plot layers.
        clips = {}
        for clip in doc.getElementsByTagNameNS("http://www.w3.org/2000/svg", "clipPath"):
            key = clip.getAttribute("id")
            if not key:
                continue
            if key in clips:
                if clips[key] != clip.toxml():
                    raise ValueError(f"Conflicting clip paths with id {key}")
                clip.parentNode.removeChild(clip)
            else:
                clips[key] = clip.toxml()
        return doc.toxml(encoding="utf-8")


def main(source, target):
    # Preserve the entry order and compression, including the first, stored mimetype.
    with ZipFile(source) as book, ZipFile(target, "w") as result:
        for entry in book.infolist():
            data = book.read(entry)
            if entry.filename.endswith(".svg"):
                data = epub_svg(data)
            result.writestr(entry, data)


if __name__ == "__main__":
    main(*sys.argv[1:])
