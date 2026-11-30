#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""mkpersist-replace.py (Nov 29 2026, THE NFS SWITCH FIX): mkpersist.py must put THIS tree's web backend (webui/backend/
libexec/ex4-apply + webui/backend/ex4.uc) into the persist overlay in place of the base bundle's Nov 18 copies. Before this,
mkpersist kept them byte-identical from the pinned bundle, so a persist image built from the tree got the new ex4-svc but
the OLD page helper (whose `service nfs on` runs the stock /etc/init.d/nfsd: errno 111 on that image) and the OLD status.

Off the box, no bundle needed: a synthetic list of base entries goes through mkpersist's replace_from_tree(), and the
build's own wiring is checked in c_build's source. Nothing is written outside a fresh temporary folder.
  python3 -I persist/tests/mkpersist-replace.py [PATH/TO/mkpersist.py]     (default: ../mkpersist.py beside this folder)
Exit 0 only if every check passed.
"""
import importlib.util, inspect, os, shutil, stat, sys, tempfile

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(HERE))
MK = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.join(os.path.dirname(HERE), 'mkpersist.py')
P, F = [], []


def ok(c, name):
    (P if c else F).append(name); print(('PASS ' if c else 'FAIL ') + name)
    return c


def load():
    old = sys.argv; sys.argv = [MK]                      # a pre-change mkpersist parses argv at import: give it nothing
    try:
        spec = importlib.util.spec_from_file_location('mkpersist_under_test', MK)
        m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
        return m
    except SystemExit as e:
        print('note: importing %s ran its command line (exit %r): no importable replace step' % (MK, e.code)); return None
    finally:
        sys.argv = old


def refused(fn):
    try:
        fn()
    except SystemExit as e:
        return 'REFUSED' in str(e)
    return False


rd = lambda p: open(p, 'rb').read()
APPLY, UC = os.path.join(TOP, 'webui/backend/libexec/ex4-apply'), os.path.join(TOP, 'webui/backend/ex4.uc')
m = load()
fn = getattr(m, 'replace_from_tree', None) if m else None
if not ok(callable(fn), 'mkpersist has a replace step (replace_from_tree)'):
    print('RESULT %d pass, %d fail (the other 13 checks need the step)' % (len(P), len(F))); sys.exit(1)

OLD_A, OLD_U = b'#!/usr/bin/ucode\n// the bundle Nov 18 helper\n', b'// the bundle Nov 18 plugin\n'
base = [('etc', b'', 0o040755), ('usr/libexec/ex4/ex4-apply', OLD_A, 0o100755), ('etc/config/ex4', b'x\n', 0o100600),
        ('usr/share/rpcd/ucode/ex4.uc', OLD_U, 0o100644), ('www-ex4/index.html', b'<p>\n', 0o100644)]
out, rep = fn(list(base), TOP)
by = {n: (d, mo) for n, d, mo in out}
ok(by['usr/libexec/ex4/ex4-apply'] == (rd(APPLY), 0o100755), "ex4-apply in the overlay = this tree's webui/backend/libexec/ex4-apply, base mode 0755 kept")
ok(by['usr/share/rpcd/ucode/ex4.uc'] == (rd(UC), 0o100644), "ex4.uc in the overlay = this tree's webui/backend/ex4.uc, base mode 0644 kept")
RN = ('usr/libexec/ex4/ex4-apply', 'usr/share/rpcd/ucode/ex4.uc')
ok([n for n, _, _ in out] == [n for n, _, _ in base] and all(by[n] == (d, mo) for n, d, mo in base if n not in RN), 'every other entry untouched, order kept')
ok(sorted(n for n, _, _ in rep) == ['usr/libexec/ex4/ex4-apply', 'usr/share/rpcd/ucode/ex4.uc'] and all(o != w for _, o, w in rep),
   'both listed as replaced, old md5 -> new md5')
ok(b'service_svc_nfs' in by['usr/libexec/ex4/ex4-apply'][0] and b'nfs_svc_state' in by['usr/share/rpcd/ucode/ex4.uc'][0],
   'the replaced files carry the NFS switch fix (service_svc_nfs, nfs_svc_state)')
src = inspect.getsource(m.c_build)
ok('replace_from_tree(keep' in src and 'REPLACED' in src and 'if n in rnames' in src,
   "c_build calls it on the kept entries, lists REPLACED in OVERLAY-DIFF.txt, and its byte-identical gate exempts only those names")

# refusals
ok(refused(lambda: fn([e for e in base if e[0] != 'usr/share/rpcd/ucode/ex4.uc'], TOP)), 'REFUSED: a base without ex4.uc')
ok(refused(lambda: fn(base + [('usr/libexec/ex4/ex4-apply', OLD_A, 0o100755)], TOP)), 'REFUSED: ex4-apply twice in the base')
ok(refused(lambda: fn([(n, d, 0o120777 if n.endswith('ex4-apply') else mo) for n, d, mo in base], TOP)), 'REFUSED: a base ex4-apply that is a link')
T = tempfile.mkdtemp(prefix='mkpersist-replace-')
try:
    os.makedirs(T + '/webui/backend/libexec')
    shutil.copy(TOP + '/webui/FILES', T + '/webui/FILES'); shutil.copy(UC, T + '/webui/backend/ex4.uc')
    os.symlink(APPLY, T + '/webui/backend/libexec/ex4-apply')
    ok(refused(lambda: fn(list(base), T)), 'REFUSED: a source that is a symlink')
    os.unlink(T + '/webui/backend/libexec/ex4-apply'); shutil.copy(APPLY, T + '/webui/backend/libexec/ex4-apply')
    ok(fn(list(base), T)[0] == out, 'a plain copy of the same tree gives the same entries')
    open(T + '/webui/FILES', 'w').write(rd(TOP + '/webui/FILES').decode().replace('/usr/libexec/ex4/ex4-apply', '/usr/libexec/ex4/ex4-helper'))
    ok(refused(lambda: fn(list(base), T)), 'REFUSED: webui/FILES no longer installs ex4-apply where REPLACE puts it (drift)')
    os.unlink(T + '/webui/FILES')
    ok(refused(lambda: fn(list(base), T)), 'REFUSED (not a traceback): a tree with no webui/FILES, e.g. a copy of persist/ alone')
finally:
    shutil.rmtree(T)
print('RESULT %d pass, %d fail' % (len(P), len(F)))
sys.exit(1 if F else 0)
