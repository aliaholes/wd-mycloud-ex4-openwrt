#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""mkpersist-skip.py (r5, Nov 29 2026): mkpersist.py must leave every backup copy (*.bak-*) and python cache (__pycache__)
under persist/files/ OUT of the image. Before r5 it took every file under files/, so a `ex4-svc.bak-...` beside the real
ex4-svc would have shipped in the overlay as an extra script.

Off the box, no bundle needed: a synthetic files/ tree goes through mkpersist's walk_files(), the build's own wiring is checked
in c_build's source, and this repository's real files/ tree is walked (read-only). Nothing is written outside a fresh
temporary folder; no .bak file is moved or deleted.
  python3 -I persist/tests/mkpersist-skip.py [PATH/TO/mkpersist.py]     (default: ../mkpersist.py beside this folder)
Exit 0 only if every check passed.
"""
import importlib.util, inspect, os, sys, tempfile

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
MK = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(os.path.dirname(HERE), 'mkpersist.py')
REAL = os.path.join(os.path.dirname(HERE), 'files')
P, F = [], []


def ok(c, name):
    (P if c else F).append(name); print(('PASS ' if c else 'FAIL ') + name)
    return c


def load():
    old = sys.argv; sys.argv = [MK]
    try:
        spec = importlib.util.spec_from_file_location('mkpersist_under_test', MK)
        m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
        return m
    except SystemExit as e:
        print('note: importing %s ran its command line (exit %r)' % (MK, e.code)); return None
    finally:
        sys.argv = old


def names(walk, top):
    out = []
    for r, _, fs in walk:
        for f in sorted(fs):
            out.append(os.path.relpath(os.path.join(r, f), top))
    return out


m = load()
fn = getattr(m, 'walk_files', None) if m else None
print('== mkpersist under test: %s' % MK)
if not ok(callable(fn), 'K01 mkpersist has walk_files() (the files/ walk that skips backups + caches)'):
    print('note: this mkpersist walks files/ with a bare sorted(os.walk()): every *.bak-* and __pycache__ file would be ADDED to the overlay')
else:
    with tempfile.TemporaryDirectory() as d:
        t = os.path.join(d, 'files')
        for p in ('etc/ok', 'usr/sbin/ex4-svc', 'usr/sbin/ex4-svc.bak-20261129-flockfix', 'usr/sbin/ex4-svc.bak-20261129-nfsswitch',
                  'usr/__pycache__/x.cpython-312.pyc', '__pycache__/y.pyc', 'etc/init.d/s.bak-1/inner'):
            os.makedirs(os.path.dirname(os.path.join(t, p)), exist_ok=True); open(os.path.join(t, p), 'w').write(p)
        walk, skipped = fn(t)
        got = names(walk, t)
        ok(got == ['etc/ok', 'usr/sbin/ex4-svc'], 'K02 walked files = the real ones only (got %s)' % got)
        want = ['__pycache__/', 'etc/init.d/s.bak-1/', 'usr/__pycache__/', 'usr/sbin/ex4-svc.bak-20261129-flockfix',
                'usr/sbin/ex4-svc.bak-20261129-nfsswitch']
        ok(skipped == want, 'K03 skipped = every backup + cache, dirs not descended (got %s)' % skipped)
        ok(not any('__pycache__' in r or '.bak-' in r for r, _, _ in walk), 'K04 no walked directory is a skipped one')
        ok(os.path.exists(os.path.join(t, 'usr/sbin/ex4-svc.bak-20261129-flockfix')), 'K05 the .bak files are still on disk (never moved)')
        # same order as v1's walk on a tree with nothing to skip (the overlay's entry order must not move)
        u = os.path.join(d, 'plain')
        for p in ('etc/b', 'etc/a/x', 'usr/sbin/z', 'usr/bin/q', 'etc/config/c'):
            os.makedirs(os.path.dirname(os.path.join(u, p)), exist_ok=True); open(os.path.join(u, p), 'w').write(p)
        w2, s2 = fn(u)
        v1 = sorted(os.walk(u))
        ok([(r, sorted(fs)) for r, _, fs in w2] == [(r, sorted(fs)) for r, _, fs in v1] and s2 == [],
           'K06 nothing to skip -> the same (dir, files) order as v1\'s sorted(os.walk())')
    src = inspect.getsource(m.c_build)
    ok('walk_files(fdir)' in src and 'sorted(os.walk(fdir))' not in src, 'K07 c_build walks files/ through walk_files()')
    ok('SKIPPED' in src and 'skipped' in src and 'log.write' in src, 'K08 c_build lists SKIPPED in OVERLAY-DIFF.txt and says so in build.log')
    if os.path.isdir(REAL):
        rw, rs = fn(REAL)
        rn = names(rw, REAL)
        ok(not any('.bak-' in n or '__pycache__' in n for n in rn), 'K09 this repo\'s files/: no backup or cache in the walk (%d files, %d skipped: %s)'
           % (len(rn), len(rs), ' '.join(rs) or 'none'))
print('RESULT %d pass, %d fail' % (len(P), len(F)))
sys.exit(1 if F else 0)
