#!/usr/bin/env python3
"""
Generate valid PDF files of EXACT sizes (1 MiB, 10 MiB, 100 MiB, 1 GiB)
filled with random information.

How it works
------------
* The PDF is written by hand (no third-party libraries needed).
* The first pages contain random, readable text (random words, numbers, hex).
* One extra stream object holds random bytes and is sized so that the whole
  file (header + objects + xref table + trailer) comes out to exactly the
  requested number of bytes.
* Data is streamed to disk in chunks, so even the 1 GiB file uses little RAM.

Usage
-----
    python generate_pdfs.py                       # all four sizes in ./
    python generate_pdfs.py --out-dir out         # choose output folder
    python generate_pdfs.py --sizes 1MiB 10MiB    # only some sizes
    python generate_pdfs.py --pages 50            # more random-text pages
"""

import argparse
import os
import random
import shutil
import string
import sys
import time
from pathlib import Path

KIB = 1024
MIB = KIB * KIB
GIB = MIB * KIB

SIZES = {
    "1MiB": 1 * MIB,
    "10MiB": 10 * MIB,
    "100MiB": 100 * MIB,
    "1GiB": 1 * GIB,
}

CHUNK = 8 * MIB          # how much random data is written at a time
LINES_PER_PAGE = 60
LINE_WIDTH = 90


# --------------------------------------------------------------------------
# Random text generation
# --------------------------------------------------------------------------
def random_word(rng: random.Random) -> str:
    return "".join(rng.choices(string.ascii_lowercase, k=rng.randint(3, 10)))


def random_line(rng: random.Random) -> str:
    parts, length = [], 0
    while length < LINE_WIDTH:
        r = rng.random()
        if r < 0.70:
            token = random_word(rng)
        elif r < 0.85:
            token = str(rng.randint(0, 10**9))
        else:
            token = f"{rng.getrandbits(32):08x}"
        parts.append(token)
        length += len(token) + 1
    return " ".join(parts)


def page_content(rng: random.Random, page_no: int) -> bytes:
    """PDF content stream for one page of random text (ASCII only, so no
    escaping of parentheses/backslashes is ever needed)."""
    lines = [f"Page {page_no} - id {rng.getrandbits(64):016x}"]
    lines += [random_line(rng) for _ in range(LINES_PER_PAGE - 1)]
    ops = ["BT", "/F1 9 Tf", "12 TL", "36 760 Td"]
    ops += [f"({line}) Tj T*" for line in lines]
    ops.append("ET")
    return "\n".join(ops).encode("ascii")


# --------------------------------------------------------------------------
# PDF writer
# --------------------------------------------------------------------------
class CountingWriter:
    """Wraps a binary file and tracks the current byte offset."""

    def __init__(self, fh):
        self.fh = fh
        self.pos = 0

    def write(self, data: bytes):
        self.fh.write(data)
        self.pos += len(data)


def build_pdf(path: Path, target: int, pages: int) -> None:
    rng = random.Random()

    # Object layout:
    #   1 = Catalog, 2 = Pages, 3 = Font,
    #   then (page, content) pairs, then the final random-data stream.
    n_objs = 3 + 2 * pages + 1
    pad_id = n_objs
    offsets = {}

    with open(path, "wb") as fh:
        out = CountingWriter(fh)
        out.write(b"%PDF-1.7\n%\xe2\xe3\xcf\xd3\n")

        def obj(num: int, body):
            if isinstance(body, str):
                body = body.encode("ascii")
            offsets[num] = out.pos
            out.write(f"{num} 0 obj\n".encode() + body + b"\nendobj\n")

        obj(1, f"<< /Type /Catalog /Pages 2 0 R /RandomData {pad_id} 0 R >>")
        kids = " ".join(f"{4 + 2 * i} 0 R" for i in range(pages))
        obj(2, f"<< /Type /Pages /Kids [{kids}] /Count {pages} >>")
        obj(3, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>")

        for i in range(pages):
            page_id, content_id = 4 + 2 * i, 5 + 2 * i
            obj(
                page_id,
                f"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
                f"/Contents {content_id} 0 R "
                f"/Resources << /Font << /F1 3 0 R >> >> >>",
            )
            data = page_content(rng, i + 1)
            obj(
                content_id,
                f"<< /Length {len(data)} >>\nstream\n".encode("ascii")
                + data
                + b"\nendstream",
            )

        # ---- Work out the exact length of the random-data stream ----------
        pad_start = out.pos
        suffix = b"\nendstream\nendobj\n"
        xref_len = len(f"xref\n0 {n_objs + 1}\n".encode()) + 20 * (n_objs + 1)

        def layout(length: int):
            prefix = f"{pad_id} 0 obj\n<< /Length {length} >>\nstream\n".encode()
            xref_off = pad_start + len(prefix) + length + len(suffix)
            trailer = (
                f"trailer\n<< /Size {n_objs + 1} /Root 1 0 R >>\n"
                f"startxref\n{xref_off}\n%%EOF\n"
            ).encode()
            return prefix, xref_off, trailer, xref_off + xref_len + len(trailer)

        if pad_start + 300 > target:
            raise ValueError(
                f"Target of {target} bytes is too small for {pages} pages; "
                "use fewer --pages."
            )

        length = target - pad_start - 200
        for _ in range(50):  # converges in a couple of rounds (digit counts)
            prefix, xref_off, trailer, total = layout(length)
            if total == target:
                break
            length += target - total
        else:
            raise RuntimeError("Could not solve for exact file size.")

        # ---- Random-data stream (written in chunks) -----------------------
        offsets[pad_id] = out.pos
        out.write(prefix)
        remaining = length
        while remaining > 0:
            n = min(CHUNK, remaining)
            out.write(os.urandom(n))
            remaining -= n
        out.write(suffix)

        # ---- xref table + trailer ----------------------------------------
        assert out.pos == xref_off
        out.write(f"xref\n0 {n_objs + 1}\n".encode())
        out.write(b"0000000000 65535 f \n")
        for num in range(1, n_objs + 1):
            out.write(f"{offsets[num]:010d} 00000 n \n".encode())
        out.write(trailer)

    actual = path.stat().st_size
    if actual != target:
        raise RuntimeError(f"{path} is {actual} bytes, expected {target}")


# --------------------------------------------------------------------------
# Optional sanity check
# --------------------------------------------------------------------------
def verify(path: Path, target: int) -> str:
    size = path.stat().st_size
    status = "exact size OK" if size == target else f"SIZE MISMATCH ({size})"
    try:
        from pypdf import PdfReader

        n_pages = len(PdfReader(str(path)).pages)
        status += f", pypdf reads {n_pages} pages"
    except ImportError:
        pass  # pypdf not installed: skip the structural check
    except Exception as exc:  # noqa: BLE001
        status += f", pypdf error: {exc}"
    return status


# --------------------------------------------------------------------------
def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawTextHelpFormatter)
    parser.add_argument("--out-dir", default=".", help="output folder (default: .)")
    parser.add_argument("--sizes", nargs="+", choices=SIZES, default=list(SIZES),
                        help="which sizes to generate (default: all)")
    parser.add_argument("--pages", type=int, default=25,
                        help="number of random-text pages (default: 25)")
    args = parser.parse_args()

    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    needed = sum(SIZES[s] for s in args.sizes)
    free = shutil.disk_usage(out_dir).free
    if free < needed:
        print(f"Not enough disk space: need {needed / GIB:.2f} GiB, "
              f"have {free / GIB:.2f} GiB.", file=sys.stderr)
        return 1

    for name in args.sizes:
        target = SIZES[name]
        path = out_dir / f"random_{name}.pdf"
        print(f"Generating {path} ({target:,} bytes)...", end=" ", flush=True)
        start = time.time()
        build_pdf(path, target, args.pages)
        print(f"done in {time.time() - start:.1f}s - {verify(path, target)}")

    return 0


if __name__ == "__main__":
    sys.exit(main())
