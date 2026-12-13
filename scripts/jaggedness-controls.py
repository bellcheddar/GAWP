import zlib, struct, math

def png(path, w, h, px):
    raw = b"".join(b"\x00" + bytes(px[y*w*3:(y+1)*w*3]) for y in range(h))
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    hdr = struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)
    open(path, "wb").write(
        b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", hdr)
        + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))

W = H = 400
A, B = (240, 160, 40), (60, 170, 230)

# A smooth curved boundary — a circle arc, every orientation present.
smooth = []
for y in range(H):
    for x in range(W):
        d = math.hypot(x - 200, y - 200)
        smooth += list(A if d < 140 else B)
png("/private/tmp/claude-501/s/845690355645/scratchpad/ctl_smooth_curve.png",
    W, H, smooth)

# THE SAME CURVE, quantised to 8 px cells: identical shape and
# orientation mix, jagged boundary. This is the control the old metric
# did not have — it differs from the smooth one ONLY in jaggedness.
step = []
for y in range(H):
    for x in range(W):
        qx, qy = (x // 8) * 8 + 4, (y // 8) * 8 + 4
        d = math.hypot(qx - 200, qy - 200)
        step += list(A if d < 140 else B)
png("/private/tmp/claude-501/s/845690355645/scratchpad/ctl_step_curve.png",
    W, H, step)
print("controls written")
