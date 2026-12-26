"""Text of a PDF read from standard input, one string per page, laid out as printed.

The document never touches a path of ours and nothing of it is logged: only the
text goes back, as JSON on stdout. Errors carry a kind and none of the content.
"""

import io
import json
import logging
import sys

logging.disable(logging.CRITICAL)

MAX_PAGES = 80


def fail(code, message):
    sys.stderr.write(json.dumps({"error": code, "message": message}))
    sys.exit(1)


def main():
    try:
        from pypdf import PdfReader
    except ImportError:
        fail("not_supported", "pypdf is not installed")

    try:
        reader = PdfReader(io.BytesIO(sys.stdin.buffer.read()))
        if reader.is_encrypted and not reader.decrypt(""):
            fail("locked", "The PDF asks for a password")
        if len(reader.pages) > MAX_PAGES:
            fail("too_long", "The PDF has too many pages")
        pages = [page.extract_text(extraction_mode="layout") or "" for page in reader.pages]
    except Exception as error:
        fail("unreadable", type(error).__name__)

    sys.stdout.write(json.dumps({"pages": pages}))


if __name__ == "__main__":
    main()
