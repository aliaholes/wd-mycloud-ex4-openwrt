#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
# nfs-switch-ucode.sh (Nov 29 2026, THE NFS SWITCH FIX): the web backend's NFS code run by a REAL ucode, against a fake root.
# The ucode in webui/backend (ex4-apply: has_svc, nfsd_running, service_svc_nfs, sync_nfs; ex4.uc: nfs_svc_state in m_services)
# is not covered by fakebox.py (a model of the API, not the helper). This runs the files themselves:
#   - on the EX4 itself (the image's own /usr/bin/ucode):      sh nfs-switch-ucode.sh --work /tmp/nfsu1 [--backend DIR]
#   - on a build host with the image's rootfs + qemu-arm:      sh nfs-switch-ucode.sh --work NEW --rootfs ROOTFS [--backend DIR]
#   --backend DIR   a webui/backend folder (default: this tree's). Point it at the pre-change copies to see the checks fail.
# Safe on the box by construction: everything it writes is under --work (must not exist); ex4-apply and the plugin run with
# EX4_ROOT=--work/root (their every path goes through P()), PATH holds ONLY the stubs in --work/stub (each one just logs its
# argv), EX4_UBUS_SOCK names a socket that does not exist. No init script, no exportfs, no daemon, no uci of the real box runs.
# Busybox ash or dash. Exit 0 = all passed, 1 = a check failed, 77 = no ucode here (SKIP), 64 = usage.
set -u
W=; RFS=; BK=
while [ $# -gt 0 ]; do case "$1" in --work) W=$2;; --rootfs) RFS=$2;; --backend) BK=$2;; *) sed -n '6,8p' "$0" >&2; exit 64;; esac; shift 2; done
[ -n "$W" ] && [ ! -e "$W" ] || { echo "REFUSED: --work NEW (must not exist)" >&2; exit 64; }
TOP=$(cd "$(dirname "$0")/../.." && pwd); [ -n "$BK" ] || BK=$TOP/webui/backend; BK=$(cd "$BK" && pwd) || exit 64
[ -f "$BK/libexec/ex4-apply" ] && [ -f "$BK/ex4.uc" ] || { echo "REFUSED: $BK has no libexec/ex4-apply + ex4.uc" >&2; exit 64; }
if [ -n "$RFS" ]; then
	QEMU=$(command -v qemu-arm) || { echo "SKIP: qemu-arm is not installed" >&2; exit 77; }
	RFS=$(cd "$RFS" && pwd); [ -x "$RFS/usr/bin/ucode" ] || { echo "REFUSED: $RFS/usr/bin/ucode missing" >&2; exit 64; }
	UC() { "$QEMU" -L "$RFS" "$RFS/usr/bin/ucode" -L "$RFS/usr/lib/ucode/*.so" "$@"; }
else
	UCB=$(command -v ucode) || { echo "SKIP: no ucode on this machine (run it on the box, or give --rootfs with qemu-arm)" >&2; exit 77; }
	UC() { "$UCB" "$@"; }
fi
mkdir -p "$W" && W=$(cd "$W" && pwd) || exit 2
R=$W/root; ST=$W/stub; CL=$W/calls.log; : > "$CL"
mkdir -p "$ST" "$R/etc/config" "$R/etc/rc.d" "$R/etc/init.d" "$R/proc/fs/nfsd" "$R/proc/sys/kernel" "$R/tmp" "$R/usr/sbin" "$R/mnt/md1"
P=0; F=0
ok() { P=$((P + 1)); echo "PASS  $*"; }
bad() { F=$((F + 1)); echo "FAIL  $*"; }
check() { if eval "$2"; then ok "$1"; else bad "$1   [$2]"; fi; }

# ---- the fake root
cp "$BK/etc/config/ex4" "$R/etc/config/ex4"; echo ex4 > "$R/proc/sys/kernel/hostname"; : > "$R/proc/mounts"
printf 'root:x:0:0:root:/root:/bin/ash\nnobody:*:65534:65534:nobody:/var:/bin/false\n' > "$R/etc/passwd"
printf 'root:*:0:0:99999:7:::\n' > "$R/etc/shadow"; printf 'root:x:0:\nnogroup:x:65534:\n' > "$R/etc/group"
cfg() { printf "config svc 'main'\n\toption enabled '1'\n\toption nfs '%s'\n" "$1" > "$R/etc/config/ex4svc"; echo "$2" > "$R/proc/fs/nfsd/threads"; }
# stubs: shell builtins only (PATH has nothing else)
printf '#!/bin/sh\necho "exportfs $*" >> %s\n' "$CL" > "$ST/exportfs"
printf '#!/bin/sh\necho "init.d/nfsd $*" >> %s\n' "$CL" > "$R/etc/init.d/nfsd"
# the fake ex4-svc: plays `nfs on|off` through the fixture (threads + the saved setting); $W/svc.fail makes `nfs on` refuse
cat > "$R/usr/sbin/ex4-svc" <<'EOF'
#!/bin/sh
echo "ex4-svc $*" >> "@CL@"
case "$1 $2" in
'nfs on') if [ -e "@W@/svc.fail" ]; then echo 'ex4-svc: nfs on: REFUSED: service mode is not up (md1 is not mounted rw)'; exit 1; fi
	echo 8 > "@R@/proc/fs/nfsd/threads"; printf "config svc 'main'\n\toption enabled '1'\n\toption nfs '1'\n" > "@R@/etc/config/ex4svc"
	echo 'ex4-svc: nfs: on, NFSv3 up (8 threads, 2049 listening, 1 export(s))';;
'nfs off') echo 0 > "@R@/proc/fs/nfsd/threads"; printf "config svc 'main'\n\toption enabled '1'\n\toption nfs '0'\n" > "@R@/etc/config/ex4svc"
	echo 'ex4-svc: nfs: off (saved), NFS down (0 listeners on 2049/111/32780)';;
esac
exit 0
EOF
sed -i "s|@CL@|$CL|g; s|@W@|$W|g; s|@R@|$R|g" "$R/usr/sbin/ex4-svc"
chmod 755 "$ST/exportfs" "$R/etc/init.d/nfsd" "$R/usr/sbin/ex4-svc"
# UC runs in the clean environment: env -i cannot call a shell function, so the binary is named here
EA() { if [ -n "$RFS" ]; then set -- "$QEMU" -L "$RFS" "$RFS/usr/bin/ucode" -L "$RFS/usr/lib/ucode/*.so" "$@"; else set -- "$UCB" "$@"; fi
	env -i PATH="$ST" EX4_ROOT="$R" EX4_JOB=0 EX4_UBUS_SOCK="$W/no-such.sock" HOME="$W" "$@"; }
APPLY() { EA "$BK/libexec/ex4-apply" "$@"; }
# the plugin, loaded the way rpcd loads it (compiled from the file, its return value = the ubus objects), services called
cat > "$W/svc.uc" <<'EOF'
const o = loadfile(ARGV[0], { raw_mode: true })();
const s = (v) => v === null ? 'null' : v === true ? 'true' : v === false ? 'false' : `${v}`;
for (let x in o.ex4.services.call({ args: {} }).list) if (x.id == 'nfs') print(`nfs present=${s(x.present)} enabled=${s(x.enabled)} running=${s(x.running)} rss_kb=${s(x.rss_kb)}\n`);
EOF
SVCS() { EA "$W/svc.uc" "$BK/ex4.uc" 2>> "$W/plugin.err"; }
mark() { wc -l < "$CL"; }
since() { tail -n +$(($1 + 1)) "$CL"; }

# ---- compile (the image's own compiler)
UC -c -o "$W/a.out" "$BK/libexec/ex4-apply" > "$W/c1.log" 2>&1; check "ucode compiles ex4-apply" '[ $? = 0 ]'
UC -c -o "$W/p.out" "$BK/ex4.uc" > "$W/c2.log" 2>&1; check "ucode compiles ex4.uc" '[ $? = 0 ]'

# ---- ex4-apply on the persist image (ex4-svc present)
cfg 0 0; m=$(mark); out=$(APPLY service nfs on 2>&1); rc=$?; c=$(since $m)
check "persist: service nfs on -> rc 0" '[ $rc = 0 ]'
check "persist: service nfs on ran ex4-svc nfs on, exactly once" '[ "$(echo "$c" | grep -c "^ex4-svc nfs on$")" = 1 ] && [ "$(echo "$c" | grep -c "^ex4-svc ")" = 1 ]'
check "persist: service nfs on never touched /etc/init.d/nfsd" '! echo "$c" | grep -q "init.d/nfsd"'
check "persist: the job line is ex4-svc's last line ('$out')" 'echo "$out" | grep -q "^nfs on: nfs: on, NFSv3 up"'
m=$(mark); out=$(APPLY service nfs off 2>&1); rc=$?; c=$(since $m)
check "persist: service nfs off -> rc 0, ex4-svc nfs off, no init.d/nfsd ('$out')" '[ $rc = 0 ] && echo "$c" | grep -q "^ex4-svc nfs off$" && ! echo "$c" | grep -q "init.d/nfsd" && echo "$out" | grep -q "^nfs off: nfs: off"'
touch "$W/svc.fail"; m=$(mark); out=$(APPLY service nfs on 2>&1); rc=$?; rm -f "$W/svc.fail"
check "persist: ex4-svc refuses -> ex4-apply rc 1, its line + rc on the page ('$out')" '[ $rc = 1 ] && echo "$out" | grep -q "REFUSED" && echo "$out" | grep -q "(ex4-svc rc 1)"'
# sync_nfs: a changed /etc/exports is re-exported live when nfsd RUNS (threads > 0), even with no rc.d link
cfg 1 8; rm -f "$R/etc/exports"; m=$(mark); APPLY sync > "$W/sync1.out" 2>&1; rc=$?; c=$(since $m)
check "persist: sync with nfsd threads 8 + a changed /etc/exports -> exportfs -r" '[ $rc = 0 ] && echo "$c" | grep -q "^exportfs -r$"'
cfg 1 0; rm -f "$R/etc/exports"; m=$(mark); APPLY sync > "$W/sync2.out" 2>&1; c=$(since $m)
check "persist: sync with nfsd threads 0 and no rc.d link -> no exportfs" '! echo "$c" | grep -q "^exportfs"'

# ---- the plugin's status (m_services) on the persist image
cfg 0 0; n=$(SVCS)
check "plugin: setting 0 + threads 0 -> present, off, not running ('$n')" '[ "$n" = "nfs present=true enabled=false running=false rss_kb=null" ]'
cfg 1 8; mkdir -p "$R/proc/4242" "$R/proc/4243" "$R/proc/4244"
echo rpc.mountd > "$R/proc/4242/comm"; printf 'Name:\trpc.mountd\nVmRSS:\t    1180 kB\n' > "$R/proc/4242/status"
echo rpcbind > "$R/proc/4243/comm"; printf 'Name:\trpcbind\nVmRSS:\t     900 kB\n' > "$R/proc/4243/status"
echo dropbear > "$R/proc/4244/comm"; printf 'Name:\tdropbear\nVmRSS:\t    5000 kB\n' > "$R/proc/4244/status"
n=$(SVCS)
check "plugin: setting 1 + threads 8 -> on, running, rss = rpc.mountd + rpcbind only ('$n')" '[ "$n" = "nfs present=true enabled=true running=true rss_kb=2080" ]'

# ---- the trial images (no ex4-svc): today's path, unchanged
mv "$R/usr/sbin/ex4-svc" "$W/ex4-svc.off"; cfg 1 0
m=$(mark); out=$(APPLY service nfs on 2>&1); rc=$?; c=$(since $m)
check "trial: no ex4-svc -> service nfs on = init.d/nfsd enable, then start ('$out')" '[ $rc = 0 ] && [ "$(echo "$c" | grep "init.d/nfsd" | tr "\n" ";")" = "init.d/nfsd enable;init.d/nfsd start;" ] && [ "$out" = "nfs on" ]'
n=$(SVCS)
check "trial: no ex4-svc -> the plugin reads rc.d links (none: enabled false), procd unreachable (running null) ('$n')" '[ "$n" = "nfs present=true enabled=false running=null rss_kb=null" ]'

[ -s "$W/plugin.err" ] && { echo "-- plugin stderr:"; head -20 "$W/plugin.err"; }
echo "== nfs-switch-ucode: $P passed, $F failed (backend $BK)"; [ $F = 0 ]
