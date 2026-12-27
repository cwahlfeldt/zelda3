#!/usr/bin/env python3
"""Checks the first start, when the game makes zelda3_assets.dat from the ROM and then plays.

usage: tools/tests/first_start.py GAME_FOLDER [RUNNER]

The data must equal the folder's own, and the game must look and play as it does at a later start.
The work before the game leaves used memory behind, so this also finds a value that nobody set.
"""
import os, shutil, sys, tempfile
import common
from common import modern_config, play

kFrames = (30, 75, 120, 165)
SCRIPT = '30:,50:RIGHT,50:DOWN,50:LEFT+UP'


def run(save, config, out):
    """The pictures and the RAM of a run. The in-between pictures are on, as with FrameRate = 120."""
    files = ['%s/%s%d.bmp' % (out, kind, f) for f in kFrames for kind in ('frame', 'between')] + [out + '/ram']
    options = [o for f in kFrames for o in ('--shot', '%d:%s/frame%d.bmp' % (f, out, f), '--between', '%d:%s/between%d.bmp' % (f, out, f))]
    play(config, save, SCRIPT, '--dump-ram', '170:' + out + '/ram', *options)
    found = {}
    for path in files:
        if os.path.exists(path):
            with open(path, 'rb') as f:
                found[os.path.basename(path)] = f.read()
            os.remove(path)
    return found


failed = False
real = common.FOLDER
with tempfile.TemporaryDirectory() as out:
    config = out + '/modern.ini'
    modern_config(config)
    for save in (1, 5, 10):
        new = '%s/new%d' % (out, save)
        os.makedirs(new + '/saves')
        for name in ('zelda3.ini', 'zelda3.sfc'):
            shutil.copy(real + '/' + name, new)
        os.symlink(real + '/saves/ref', new + '/saves/ref')
        common.FOLDER = new
        first, later = run(save, config, out), run(save, config, out)
        with open(new + '/zelda3_assets.dat', 'rb') as a, open(real + '/zelda3_assets.dat', 'rb') as b:
            same_data = a.read() == b.read()
        betweens = sum(name.startswith('between') for name in later)
        wrong = sorted(name for name in first.keys() | later.keys() if first.get(name) != later.get(name))
        failed |= bool(wrong) or not same_data or not betweens
        print('save %d: %d pictures, %d of them in-between: %s%s' % (
            save, len(later) - 1, betweens, 'other at the first start: ' + ', '.join(wrong) if wrong else 'the same at the first start',
            '' if same_data else '; zelda3_assets.dat DIFFERS'))
sys.exit(failed)
