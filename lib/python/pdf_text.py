"""Text of a PDF read from standard input, one string per page, laid out as printed.

The document never touches a path of ours and nothing of it is logged: only the
text goes back, as JSON on stdout. Errors carry a kind and none of the content.
"""

import io
import json
import logging
import resource
import sys

logging.disable(logging.CRITICAL)

MAX_PAGES = 80
MAX_CHARACTERS = 2_000_000
MAX_MEMORY = 512 * 1024 * 1024


# A few KB of PDF can unpack into gigabytes. macOS refuses the limit; the image is Linux.
def cap_memory():
    try:
        resource.setrlimit(resource.RLIMIT_AS, (MAX_MEMORY, MAX_MEMORY))
    except (ValueError, OSError):
        pass


def fail(code, message):
    sys.stderr.write(json.dumps({"error": code, "message": message}))
    sys.exit(1)


def main():
    cap_memory()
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
        pages, size = [], 0
        for page in reader.pages:
            pages.append(page.extract_text(extraction_mode="layout") or "")
            size += len(pages[-1])
            if size > MAX_CHARACTERS:
                fail("too_long", "The PDF has too much text")
    except MemoryError:
        fail("too_long", "The PDF needs too much memory")
    except Exception as error:
        fail("unreadable", type(error).__name__)

    sys.stdout.write(json.dumps({"pages": pages}))


if __name__ == "__main__":
    main()
