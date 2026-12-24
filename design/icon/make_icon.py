"""Draws the Jonas icon: the voices in a meeting as ribbons of light on deep plum. The top edge is the project's
timeline (two milestones behind, a bright point for where things stand, one ahead), and faint threads link them.

    pip install cairocffi numpy opencv-python-headless
    python3 design/icon/make_icon.py RecapLaps/Resources/Assets.xcassets/AppIcon.appiconset
"""
import math, os, sys
import cairocffi as cairo, cv2, numpy as np

S = 1024
Y, X = np.mgrid[0:S, 0:S].astype(np.float32) / S


def rgb(h): return np.array([int(h[i:i + 2], 16) / 255 for i in (1, 3, 5)], np.float32)


def mask(draw):
    surf = cairo.ImageSurface(cairo.FORMAT_A8, S, S)
    c = cairo.Context(surf)
    c.set_line_cap(cairo.LINE_CAP_ROUND)
    draw(c)
    return np.frombuffer(surf.get_data(), np.uint8).reshape(S, surf.get_stride())[:, :S].astype(np.float32) / 255


def blur(m, s):
    small = cv2.resize(m, (S // 4, S // 4), interpolation=cv2.INTER_AREA)
    return cv2.resize(cv2.GaussianBlur(small, (0, 0), s / 4), (S, S))


def over(b, col, m): return b * (1 - m[..., None]) + col * m[..., None]


def grad(a, b, t):
    t = np.clip(t, 0, 1)[..., None]
    return rgb(a) * (1 - t) + rgb(b) * t


def glow(b, x, y, r, col, k):
    return b + rgb(col) * (np.exp(-(np.hypot(X * S - x, Y * S - y) / r) ** 2) * k)[..., None]


def dot(x, y, r): return mask(lambda c: (c.arc(x, y, r, 0, 7), c.fill()))


def height(v, freq, phase, u):
    env = math.sin(math.pi * v) ** 1.6
    return env * (math.sin(2 * math.pi * freq * v + phase + u * .95) * (.35 + .65 * u) + .10 * math.sin(4 * math.pi * v + phase * 2))


def at(v): return -40 + (S + 80) * v, 512 + 300 * height(v, 1.05, .3, 1)


def ribbons():
    light = np.zeros((S, S, 3), np.float32)
    # frequency, phase, size, colour in the middle, colour at the ends, strength, lines
    for f, ph, am, c1, c2, k, n in ((1.05, .3, 1, '#FFFFFF', '#E9B7DA', .17, 46),
                                    (1.45, 2.2, .72, '#FF6FC4', '#B23A92', .15, 40),
                                    (.8, 4.1, .85, '#C9A4FF', '#7A2BA8', .11, 36)):
        m = np.zeros((S, S), np.float32)
        for j in range(n):
            u = j / (n - 1)

            def line(c):
                c.set_line_width(2.6)
                for i in range(241):
                    v = i / 240
                    (c.line_to if i else c.move_to)(-40 + (S + 80) * v, 512 + 300 * am * height(v, f, ph, u))
                c.stroke()
            m += mask(line) * (.5 + .5 * u)
        light += grad(c1, c2, np.abs(X - .5) * 1.7) * (m * k)[..., None]
    halo = np.dstack([blur(light[..., q], 26) for q in range(3)])
    return 1 - np.exp(-(light + halo * .75) * 1.9)


def draw(light, middle, edge, threads=True):
    b = np.clip(grad(middle, edge, np.hypot(X - .5, Y - .42) * 1.35) + light, 0, 1)
    now = .60

    def timeline(c):
        c.set_line_width(5)
        for i, v in enumerate(np.linspace(.02, .98, 300)):
            (c.line_to if i else c.move_to)(*at(v))
        c.stroke()
    behind = np.clip((at(now)[0] - X * S) / 40 + .5, 0, 1)
    b = over(b, rgb('#FFF1FA'), mask(timeline) * (.30 + .55 * behind))
    p = [at(v) for v in (.20, .40, now, .80)]
    for (x, y), r, ahead in ((p[0], 13, False), (p[1], 13, False), (p[2], 25, False), (p[3], 13, True)):
        if r == 25:
            b = glow(glow(b, x, y, 95, '#FF9ADB', .32), x, y, 44, '#FFE6F6', .4)
        else:
            b = glow(b, x, y, 44, '#FFB9E6', .35)
        b = over(b, rgb('#D59AC4' if ahead else '#FFFFFF'), dot(x, y, r))
    b = np.clip(b, 0, 1)
    if threads:
        e = [(438, 470), (560, 560), (690, 470)]
        for a, z in ((p[0], e[0]), (p[1], e[0]), (e[0], p[2]), (e[0], e[1]), (e[1], p[2]), (e[1], e[2]), (e[2], p[2]),
                     (e[2], p[3]), (p[1], p[2]), (e[1], p[3])):
            b = over(b, rgb('#FFE3F5'), mask(lambda c: (c.set_line_width(3.2), c.move_to(*a), c.line_to(*z), c.stroke())) * .42)
        for x, y in e:
            b = over(glow(b, x, y, 26, '#FFB9E6', .3), rgb('#FFE9F7'), dot(x, y, 8.5))
        for (x, y), r in ((p[2], 25), (p[0], 13), (p[1], 13)):
            b = over(b, rgb('#FFFFFF'), dot(x, y, r))
    return np.clip(b, 0, 1)


def save(img, path, size=S):
    out = img if size == S else cv2.resize(img.astype(np.float32), (size, size), interpolation=cv2.INTER_AREA)
    cv2.imwrite(path, (out[..., ::-1] * 255 + .5).astype(np.uint8))


if __name__ == '__main__':
    folder = sys.argv[1] if len(sys.argv) > 1 else '.'
    light = ribbons()
    icon = draw(light, '#5A0A40', '#14000D')
    # The threads are too fine for the smallest Mac sizes.
    plain = draw(light, '#5A0A40', '#14000D', threads=False)
    save(icon, os.path.join(folder, 'AppIcon.png'))
    save(draw(light, '#330624', '#080005'), os.path.join(folder, 'AppIconDark.png'))
    # iOS colours this one itself, so it is grey on near black.
    grey = np.clip(draw(light, '#141414', '#000000') @ np.array([.35, .45, .20], np.float32) * 1.12, 0, 1)
    save(np.dstack([grey] * 3), os.path.join(folder, 'AppIconTinted.png'))
    for size in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            px = size * scale
            save(plain if px <= 64 else icon, os.path.join(folder, f'mac-{size}@{scale}x.png'), px)
