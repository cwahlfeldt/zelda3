#!/usr/bin/env python3
"""Checks the in-between pictures of 120 pictures a second (key FrameRate).

usage: tools/tests/between.py GAME_FOLDER [RUNNER]

Random walks from 11 saves. The game does not notice the pictures: its RAM and its frames equal a
run without them. In a picture everything is halfway: a pixel is as far from its place in the frame
before as from its place in the frame after. Link is halfway by his own step, not the ground's.
"""
import multiprocessing, os, random, re, sys, tempfile
from collections import Counter
from statistics import median
from common import modern_config, play

STATE = re.compile(r'frame (\d+): module (\d+)\.(\d+) (?:area|room) \w+ link (\d+),(\d+) cam (-?\d+),(-?\d+)(?:.* at (-?\d+),(-?\d+))?')
kTop = 55           # outdoors the zoomed-out view starts so far above the camera
kLooks = 2500       # pixels to look at in a picture
kReach = 8          # half pixels that something moves at most, to each side of the middle
kNotHalfway = 0.02  # new things, water and mist that move by themselves, the edges of a figure
kLinkFits = 0.85    # a new pose comes with the frame, and with it his body can go up or down
SHIFTS = [(x, y) for y in range(-2, 3) for x in range(-2, 3)]
RINGS = sorted(((x, y) for y in range(-kReach, kReach + 1) for x in range(-kReach, kReach + 1)), key=lambda d: max(map(abs, d)))


def picture(path):
    """Width, height and pixels, with no layer tags in the fourth byte."""
    with open(path, 'rb') as f:
        data = bytearray(f.read())
    w, h = (int.from_bytes(data[k:k + 4], 'little', signed=True) for k in (18, 22))
    data[57::4] = bytes(len(data[57::4]))
    return w, -h, memoryview(bytes(data[54:])).cast('I')


def not_halfway(before, after, mid, w, h, rand):
    """The part of the pixels with no place in both frames, one as far from it as the other."""
    def at(frame, x, y):
        return frame[(y >> 1) * w + (x >> 1)] if 0 <= x < 2 * w and 0 <= y < 2 * h else None

    bad = 0
    for _ in range(kLooks):
        x, y = rand.randrange(2 * w), rand.randrange(2 * h)
        color = mid[y * 2 * w + x]
        bad += not any(at(before, x + dx, y + dy) in (color, None) and at(after, x - dx, y - dy) in (color, None) for dx, dy in RINGS)
    return bad / kLooks


def link_is_halfway(before, after, mid, w, h, old, new):
    """Whether Link's body fits best at the middle of his two places. None when the picture cannot tell."""
    x0, y0 = new[0] + 3, new[1] + 9  # his body, without the edges of the figure
    if not (16 < x0 < w - 32 and 16 < y0 < h - 40) or max(abs(a - b) for a, b in zip(old, new)) > 4:
        return None
    body = [after[(y0 + y) * w + x0:(y0 + y) * w + x0 + 10].tolist() for y in range(12)]
    # His step. The pictures show it better than his position when he bobs up and down in his walk.
    steps = [(x, y) for y in range(-4, 5) for x in range(-4, 5)]
    fits = {(x, y): sum(a == b for k, row in enumerate(body) for a, b in zip(row, before[(y0 + y + k) * w + x0 + x:(y0 + y + k) * w + x0 + x + 10])) for x, y in steps}
    step = max(steps, key=lambda d: (fits[d], -abs(d[0]) - abs(d[1])))
    if fits[step] < 110:  # another picture of him
        step = old[0] - new[0], old[1] - new[1]
    # All 4 half pixels of each pixel, at the places around the middle.
    double = [[c for c in row for _ in (0, 1)] for row in body for _ in (0, 1)]
    def score(dx, dy):
        x, y = 2 * x0 + step[0] + dx, 2 * y0 + step[1] + dy
        return sum(a == b for k, row in enumerate(double) for a, b in zip(row, mid[(y + k) * 2 * w + x:(y + k) * 2 * w + x + 20].tolist()))
    best = {d: score(*d) for d in SHIFTS}
    top = max(best.values())
    return None if top < 360 else best[0, 0] == top  # under a roof, in a hole


def walk(config, save, script, seed):
    rand = random.Random(seed)
    n = sum(int(step.split(':')[0]) for step in script.split(','))
    look = sorted(rand.sample(range(40, n), 12))
    fails, seen, parts, where = [], Counter(), [], 'save %d, script %s' % (save, script)
    with tempfile.TemporaryDirectory() as tmp:
        shots = [x for f in look for g in (f - 1, f) for x in ('--shot', '%d:%s/%d-%d.bmp' % (g, tmp, f, g))]
        betweens = [x for f in look for x in ('--between', '%d:%s/%d-mid.bmp' % (f, tmp, f))]
        out = play(config, save, script, '--cheat', 'w', '--trace', '1', '--between-all', '--dump-ram', '%d:%s/ram' % (n, tmp), *shots, *betweens)
        plain = [x.replace(tmp, tmp + '/plain-', 1).replace('plain-/', 'plain-') for x in shots]
        play(config, save, script, '--cheat', 'w', '--dump-ram', '%d:%s/plain-ram' % (n, tmp), *plain)
        with open(tmp + '/ram', 'rb') as f, open(tmp + '/plain-ram', 'rb') as g:
            if f.read() != g.read():
                fails.append('the RAM differs with the in-between pictures, %s' % where)
        if any(picture('%s/%d-%d.bmp' % (tmp, f, f)) != picture('%s/plain-%d-%d.bmp' % (tmp, f, f)) for f in look):
            fails.append('a frame differs with the in-between pictures, %s' % where)
        seen['in-between pictures'] += int(re.search(r'in-between: (\d+)', out)[1])
        states = {int(m[1]): tuple(int(x or 0) for x in m.groups()[1:]) for m in STATE.finditer(out)}
        saved = {int(f) for f in re.findall(r'frame (\d+): saved in-between', out)}
        for f in look:
            old, new = states[f - 1], states[f]
            if f not in saved or old[:2] != new[:2] or new[:2] not in ((7, 0), (9, 0)):
                continue  # nothing moved, or a door, a menu or a message
            w, h, before = picture('%s/%d-%d.bmp' % (tmp, f, f - 1))
            after, mid = picture('%s/%d-%d.bmp' % (tmp, f, f))[2], picture('%s/%d-mid.bmp' % (tmp, f))[2]
            if len(before) != len(after) or len(mid) != 4 * len(after):
                continue
            parts.append((not_halfway(before, after, mid, w, h, rand), f, where))
            edge = ((w - 256) // 2, kTop) if new[0] == 9 else (0, 0)  # indoors the trace has the view's place
            places = [(s[2] - s[4] + s[6] + edge[0], s[3] - s[5] + s[7] + edge[1]) for s in (old, new)]
            fit = link_is_halfway(before, after, mid, w, h, *places)
            if fit is not None:
                seen['Links looked at'] += 1
                seen['Links in place'] += fit
    return fails, seen, parts


def steps(rand):
    return ','.join('%d:%s' % (rand.randrange(20, 90), rand.choice(WAYS)) for _ in range(9))


WAYS = ['UP', 'DOWN', 'LEFT', 'RIGHT', 'UP+LEFT', 'UP+RIGHT', 'DOWN+LEFT', 'DOWN+RIGHT', 'UP+B', 'LEFT+B', 'A+DOWN', 'A+RIGHT']
rand = random.Random(1)
with tempfile.TemporaryDirectory() as tmp:
    config = tmp + '/modern.ini'
    modern_config(config)
    # Processes, not threads: most of the time goes to looking at pixels.
    with multiprocessing.get_context('fork').Pool(max(4, os.cpu_count() // 2)) as pool:
        checks = pool.starmap(walk, [(config, save, '30:,' + steps(rand), save * 10 + k) for save in range(1, 12) for k in range(6)], 1)
fails, seen, parts = [f for c in checks for f in c[0]], sum((c[1] for c in checks), Counter()), sorted((p for c in checks for p in c[2]), reverse=True)
far = [p for p in parts if p[0] > kNotHalfway]
if len(parts) < 200 or seen['Links looked at'] < 60:
    fails.append('only %d pictures and %d Links compared: the walks tested too little' % (len(parts), seen['Links looked at']))
if parts and median(p[0] for p in parts) > kNotHalfway / 4 or len(far) > len(parts) / 25:
    fails += ['%.1f%% of the picture before frame %d is not halfway, %s' % (part * 100, f, where) for part, f, where in far] or ['the pictures are not halfway']
if seen['Links in place'] < kLinkFits * seen['Links looked at']:
    fails.append('Link is halfway in only %d of %d pictures' % (seen['Links in place'], seen['Links looked at']))
for text in fails[:20]:
    print('FAIL', text)
print('%d in-between pictures, %d compared, %.2f%% of a picture not halfway (median), %d over %d%%, Link in place in %d of %d, %d failed' % (
    seen['in-between pictures'], len(parts), 100 * median(p[0] for p in parts), len(far), kNotHalfway * 100, seen['Links in place'], seen['Links looked at'], len(fails)))
sys.exit(bool(fails))
