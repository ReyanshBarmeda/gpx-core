# Checks the synthetic benchmark frame against fixed color and region
# predicates. Also runs offline on a PPM: python scene_check.py file.ppm

import hashlib
import sys
from pathlib import Path

SKY = (133, 158, 184)
REF_W = 320
REF_H = 200


def pixel(rows, x, y):
    p = rows[y][x * 3:x * 3 + 3]
    return (p[0], p[1], p[2])


def close(a, b, tol=3):
    return abs(a[0] - b[0]) <= tol and abs(a[1] - b[1]) <= tol and abs(a[2] - b[2]) <= tol


def need(n, w, h):
    return max(1, int(round(n * w * h / (REF_W * REF_H))))


def box(rows, w, h, fx0, fy0, fx1, fy1):
    x0 = int(fx0 * w)
    x1 = max(x0 + 1, int(fx1 * w))
    y0 = int(fy0 * h)
    y1 = max(y0 + 1, int(fy1 * h))
    for y in range(y0, min(y1, h)):
        for x in range(x0, min(x1, w)):
            yield pixel(rows, x, y)


def count(rows, w, h, boxdef, pred):
    return sum(1 for p in box(rows, w, h, *boxdef) if pred(p))


def check(rows, w, h):
    assert len(rows) == h, (len(rows), h)
    for y in rows:
        assert len(y) == w * 3, (len(y), w * 3)

    p = pixel(rows, w // 2, h // 10)
    assert close(p, SKY), ("sky", p)
    p = pixel(rows, 7 * w // 16, h // 10)
    assert close(p, SKY), ("sky", p)

    n = count(rows, w, h, (0.4625, 0.33, 0.5375, 0.44),
              lambda p: p[0] > p[1] + 12 and p[0] > p[2] + 12)
    assert n > need(60, w, h), ("brick", n)

    n = count(rows, w, h, (0.6125, 0.49, 0.70625, 0.61),
              lambda p: p[1] > p[0] + 8 and p[1] > p[2] + 8)
    assert n > need(60, w, h), ("crate", n)

    n = count(rows, w, h, (0.378125, 0.5, 0.4125, 0.56),
              lambda p: p[2] > p[0] + 15 and p[2] > p[1] + 5)
    assert n > need(30, w, h), ("player", n)

    p = pixel(rows, int(0.09375 * w), int(0.93 * h))
    assert close(p, (46, 217, 64), 6), ("health", p)
    p = pixel(rows, int(0.78125 * w), int(0.93 * h))
    assert close(p, (64, 140, 242), 6), ("armor", p)

    n = count(rows, w, h, (0.4875, 0.48, 0.515625, 0.52),
              lambda p: p[0] > 240 and p[1] > 240 and p[2] > 240)
    assert n > need(2, w, h), ("crosshair", n)

    # Combine quad: lower-left, GL_COMBINE MODULATE with TEXTURE*PRIMARY_COLOR
    # scale 2.0, primary color (0.8, 0.4, 0.2). Expects orange-ish result.
    n = count(rows, w, h, (0.05, 0.70, 0.30, 0.95),
              lambda p: p[0] > p[1] + 20 and p[0] > p[2] + 20 and p[0] > 100)
    assert n > need(15, w, h), ("combine quad", n)

    # Texgen quad: lower-right, sphere map with wall texture REPLACE.
    # Expects gray/brown wall texel colors, not sky.
    n = count(rows, w, h, (0.70, 0.70, 0.95, 0.95),
              lambda p: abs(int(p[0]) - int(p[1])) <= 16 and
                        abs(int(p[1]) - int(p[2])) <= 16 and
                        p[0] > 60 and p[0] < 200)
    assert n > need(15, w, h), ("texgen quad", n)

    distinct = set()
    non_sky = 0
    for y in range(h):
        for x in range(w):
            p = pixel(rows, x, y)
            distinct.add(p)
            if not close(p, SKY):
                non_sky += 1
    assert len(distinct) > 96, len(distinct)
    assert non_sky > (w * h * 45) // 100, non_sky


def load_ppm(path):
    data = Path(path).read_bytes()
    parts = data.split(b"\n", 3)
    assert parts[0] == b"P6", parts[0]
    w, h = (int(v) for v in parts[1].split())
    assert parts[2] == b"255", parts[2]
    raw = parts[3]
    assert len(raw) == w * h * 3, (len(raw), w, h)
    rows = [raw[y * w * 3:(y + 1) * w * 3] for y in range(h)]
    return w, h, rows


def main(argv):
    w, h, rows = load_ppm(argv[1])
    check(rows, w, h)
    print("%dx%d ok sha256 %s" % (w, h, hashlib.sha256(b"".join(rows)).hexdigest()))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
