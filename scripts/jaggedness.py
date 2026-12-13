import sys
sys.path.insert(0, "/private/tmp/claude-501/s/845690355645/scratchpad")
import pngdiff

def quant(w, h, nch, b):
    """**HUE, NOT RGB.** Quantising RGB makes every shading band a
    boundary, and on a lit surface those outnumber the real colour
    edges many times over — which is why the first two versions of this
    metric could not see a change to the colour edges at all. A
    category keeps its hue as it is shaded; it changes value and
    saturation. Low-saturation pixels are one class (white/grey), very
    dark ones another (background and deep shadow)."""
    out = [0] * (w * h)
    for i in range(w * h):
        o = i * nch
        r, g, bl = b[o] / 255.0, b[o + 1] / 255.0, b[o + 2] / 255.0
        mx, mn = max(r, g, bl), min(r, g, bl)
        v = mx
        sat = 0.0 if mx == 0 else (mx - mn) / mx
        if v < 0.12:
            out[i] = 1          # background / deep shadow
        elif sat < 0.18:
            out[i] = 2          # white or grey, a category of its own
        else:
            d = mx - mn
            if mx == r:
                hu = (g - bl) / d % 6
            elif mx == g:
                hu = (bl - r) / d + 2
            else:
                hu = (r - g) / d + 4
            out[i] = 3 + int(hu * 60 / 30) % 12   # 30 degree buckets
    return out

def integral(mask, w, h):
    S = [0] * ((w + 1) * (h + 1))
    for y in range(h):
        run = 0
        for x in range(w):
            run += mask[y * w + x]
            S[(y + 1) * (w + 1) + x + 1] = S[y * (w + 1) + x + 1] + run
    return S

def boxmean(S, w, h, x, y, r):
    x0, y0 = max(0, x - r), max(0, y - r)
    x1, y1 = min(w, x + r + 1), min(h, y + r + 1)
    W1 = w + 1
    tot = (S[y1 * W1 + x1] - S[y0 * W1 + x1]
           - S[y1 * W1 + x0] + S[y0 * W1 + x0])
    return tot / ((x1 - x0) * (y1 - y0))

def jaggedness(path, r=6, top=6):
    w, h, nch, b = pngdiff.decode(path)
    ids = quant(w, h, nch, b)
    freq = {}
    for v in ids:
        freq[v] = freq.get(v, 0) + 1
    # Ignore the background and vanishingly rare colours.
    common = [k for k, _ in sorted(freq.items(), key=lambda kv: -kv[1])[:top]]
    changed = edge = 0
    for cid in common:
        mask = [1 if v == cid else 0 for v in ids]
        S = integral(mask, w, h)
        for y in range(h):
            row = y * w
            for x in range(w):
                m = mask[row + x]
                # Only near a boundary: the interior is not in question
                # and would swamp the count.
                if x and (mask[row + x - 1] != m):
                    edge += 1
                elif y and (mask[row - w + x] != m):
                    edge += 1
                else:
                    continue
                # **MAJORITY OVER A WINDOW BIGGER THAN THE STEPS.** A
                # smooth boundary is its own majority; a staircase is
                # not, because half of each tread sticks out past where
                # the smooth boundary would run.
                if (boxmean(S, w, h, x, y, r) > 0.5) != (m == 1):
                    changed += 1
    return changed, edge, (changed / edge if edge else 0.0)

for p in sys.argv[1:]:
    c, e, j = jaggedness(p)
    print(f"{p.split('/')[-1]:24s} edge {e:7d}  off-smooth {c:7d}  "
          f"jaggedness {j:.3f}")
