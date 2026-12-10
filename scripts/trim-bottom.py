"""Trim the dead space under a panel capture. Standard library only.

**WHY THE HEIGHT IS NOT CHOSEN.** `--expand` opens the multifunction panel
over the whole column, and how much of it the content fills is a property
of the tab: the contacts list runs past the bottom, while the Ramachandran
plot is a SQUARE constrained by the column's WIDTH and leaves nearly half
the panel empty beneath its caption. One crop height cannot suit both — it
either halves the plot or pads the list with a black band — so each image
ends where its own content ends.

**WHY NOT PILLOW.** It is installed here and it does not work: `import PIL`
succeeds and `PIL._imaging` fails to load, because the Anaconda build is
missing libopenjp2. A check that only imports the package reports a
working Pillow, which is how this was nearly built on one. PNG is a format
the standard library can read — `zlib` does the hard part — so there is no
dependency here at all.

A row counts as empty when every pixel is within `TOL` of the colour in the
bottom-left corner, the panel's own ground. Scanning stops at the first row
that is not, and `PAD` rows are kept below it.

Every ancillary chunk is carried across untouched, iCCP included: dropping
the colour profile would shift every colour in the image.
"""
import struct
import sys
import zlib

TOL = 10
PAD = 18
SIG = b"\x89PNG\r\n\x1a\n"


def chunks(data: bytes):
    i = 8
    while i < len(data):
        (length,) = struct.unpack(">I", data[i:i + 4])
        kind = data[i + 4:i + 8]
        yield kind, data[i + 8:i + 8 + length]
        i += 12 + length


def chunk(kind: bytes, body: bytes) -> bytes:
    return (struct.pack(">I", len(body)) + kind + body
            + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF))


def paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    return a if pa <= pb and pa <= pc else (b if pb <= pc else c)


def unfilter(raw: bytes, width: int, height: int, bpp: int) -> list:
    stride = width * bpp
    rows, prev = [], bytearray(stride)
    pos = 0
    for _ in range(height):
        ft = raw[pos]; pos += 1
        line = bytearray(raw[pos:pos + stride]); pos += stride
        if ft == 1:
            for x in range(bpp, stride):
                line[x] = (line[x] + line[x - bpp]) & 0xFF
        elif ft == 2:
            for x in range(stride):
                line[x] = (line[x] + prev[x]) & 0xFF
        elif ft == 3:
            for x in range(stride):
                left = line[x - bpp] if x >= bpp else 0
                line[x] = (line[x] + ((left + prev[x]) >> 1)) & 0xFF
        elif ft == 4:
            for x in range(stride):
                left = line[x - bpp] if x >= bpp else 0
                up_left = prev[x - bpp] if x >= bpp else 0
                line[x] = (line[x] + paeth(left, prev[x], up_left)) & 0xFF
        elif ft != 0:
            raise ValueError(f"unknown PNG filter {ft}")
        rows.append(line)
        prev = line
    return rows


def main(path: str) -> int:
    data = open(path, "rb").read()
    if data[:8] != SIG:
        print(f"trim      REFUSED: {path} is not a PNG", file=sys.stderr)
        return 1

    head = None
    ancillary, idat = [], bytearray()
    for kind, body in chunks(data):
        if kind == b"IHDR":
            head = body
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            pass
        else:
            ancillary.append((kind, body))

    width, height, depth, colour, _, _, interlace = struct.unpack(
        ">IIBBBBB", head)
    if depth != 8 or colour not in (2, 6) or interlace:
        print(f"trim      REFUSED: {path} is depth {depth}, colour type "
              f"{colour}, interlace {interlace} — this reader handles "
              f"8-bit RGB or RGBA without interlacing, and guessing at "
              f"anything else would corrupt the image.", file=sys.stderr)
        return 1

    bpp = 4 if colour == 6 else 3
    rows = unfilter(zlib.decompress(bytes(idat)), width, height, bpp)

    # **THE MIDDLE OF THE ROW, AND NOTHING NEAR EITHER EDGE.**
    #
    # Two earlier versions trimmed nothing, and both failed at the edges.
    # Sampling the bottom-LEFT pixel as the ground picked up the window
    # BEHIND the column — rgb(2,2,2) — while the panel's empty interior is
    # its own lighter glass at rgb(15,15,15), so no row ever matched.
    # Comparing whole rows against the bottom row failed for the same
    # reason one row up: the panel's bottom corners are ROUNDED, so the
    # last row reads as background at both ends and as glass in between,
    # and every row above it differs at exactly those two points.
    #
    # The middle 70% of a row is inside the panel at every height, so that
    # is what is compared. Measured on the Ramachandran capture: dead space
    # is a uniform rgb(15,15,15) from the caption down to the last row.
    LEFT = int(width * 0.15)
    RIGHT = int(width * 0.85)
    ground = rows[height - 1][(width // 2) * bpp:(width // 2) * bpp + 3]

    def empty(row) -> bool:
        for x in range(LEFT, RIGHT, 3):
            o = x * bpp
            if (abs(row[o] - ground[0]) > TOL
                    or abs(row[o + 1] - ground[1]) > TOL
                    or abs(row[o + 2] - ground[2]) > TOL):
                return False
        return True

    y = height - 1
    while y > 0 and empty(rows[y]):
        y -= 1
    cut = min(height, y + 1 + PAD)
    if cut >= height:
        print(f"trim      {path}: nothing to trim ({height} px)")
        return 0

    out = bytearray()
    for row in rows[:cut]:
        out.append(0)
        out += row
    new_head = struct.pack(">IIBBBBB", width, cut, depth, colour, 0, 0, 0)
    rebuilt = bytearray(SIG)
    rebuilt += chunk(b"IHDR", new_head)
    for kind, body in ancillary:
        rebuilt += chunk(kind, body)
    rebuilt += chunk(b"IDAT", zlib.compress(bytes(out), 9))
    rebuilt += chunk(b"IEND", b"")
    open(path, "wb").write(bytes(rebuilt))
    print(f"trim      {path}: {height} -> {cut} px")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1]))
