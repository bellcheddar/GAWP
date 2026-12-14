#!/usr/bin/env python3
"""How far a render is from a converged one, in the pixels that carry ink.

**A GRAIN METRIC NEEDS A REFERENCE, NOT A NEIGHBOURHOOD.** Local variance
cannot tell Monte Carlo noise from a crease or a shadow's edge, and a
figure is mostly edges. The difference from a high-sample render of the
SAME scene is noise and nothing else: the geometry, the camera and the
lighting are identical, so what moved is what has not converged.

Reported over non-background pixels only, because two thirds of a figure
is paper and paper is converged from the first sample. RMS in 0-255.
"""
import sys, zlib, struct

def load(p):
    d = open(p, 'rb').read(); i = 8; w = h = ct = 0; idat = b''
    while i < len(d):
        ln = struct.unpack('>I', d[i:i+4])[0]; t = d[i+4:i+8]
        if t == b'IHDR': w, h, _, ct = struct.unpack('>IIBB', d[i+8:i+18])
        elif t == b'IDAT': idat += d[i+8:i+8+ln]
        i += 12 + ln
    raw = zlib.decompress(idat); bpp = 4 if ct == 6 else 3; stride = w * bpp
    out = bytearray(); prev = bytearray(stride)
    for y in range(h):
        f = raw[y*(stride+1)]
        line = bytearray(raw[y*(stride+1)+1:(y+1)*(stride+1)])
        for x in range(stride):
            a = line[x-bpp] if x >= bpp else 0
            b = prev[x]; c = prev[x-bpp] if x >= bpp else 0
            if f == 1: line[x] = (line[x]+a) & 255
            elif f == 2: line[x] = (line[x]+b) & 255
            elif f == 3: line[x] = (line[x]+(a+b)//2) & 255
            elif f == 4:
                pp = a+b-c; pa, pb, pc = abs(pp-a), abs(pp-b), abs(pp-c)
                pr = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[x] = (line[x]+pr) & 255
        out += line; prev = line
    return w, h, bpp, bytes(out)

def main():
    ref, = sys.argv[1:2]
    w, h, bpp, R = load(ref)
    print(f"reference {ref}")
    for cand in sys.argv[2:]:
        w2, h2, bpp2, C = load(cand)
        if (w2, h2) != (w, h):
            print(f"{cand}: size differs"); continue
        total = 0.0; n = 0; worst = 0
        for o in range(0, w*h*bpp, bpp):
            # Ink, not paper: the background is converged from sample one.
            if R[o] > 245 and R[o+1] > 245 and R[o+2] > 245: continue
            for k in range(3):
                e = R[o+k] - C[o+k]
                total += e*e; worst = max(worst, abs(e))
            n += 3
        rms = (total/n) ** 0.5 if n else 0.0
        print(f"{cand}: RMS {rms:6.2f}  worst {worst:3d}  over {n//3} ink px")

main()
