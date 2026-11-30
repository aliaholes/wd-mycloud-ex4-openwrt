#!/bin/bash
# sim-nfs-switch.sh (Nov 29 2026): THE NFS SWITCH in ex4-svc (`ex4-svc nfs on|off|status` + the boot's `nfs` setting) run OFF
# the box against FAKE devices, the way sim-persist.sh runs the rest of ex4-svc (same copy rule: only the path-constant lines
# and the named test lines differ from the shipped script, counted and printed at the end). Its own file because
# strict-ubi-forms.sh pins sim-persist.sh by md5 (a C4 receipt). The fakes here also keep LISTEN lines for rpcbind (111),
# rpc.mountd (32780) and nfsd (2049) so `nfs off` can be checked by what still listens.
#   bash sim-nfs-switch.sh SRC_FILES_DIR WORK SHELL     (SHELL = dash, as sim-persist.sh's device cases)
set -u
SRC=$(readlink -f "$1"); WORK=$2; SH=$3
[ -e "$WORK" ] && { echo "WORK $WORK exists"; exit 2; }
mkdir -p "$WORK/bin"; WORK=$(readlink -f "$WORK"); B=$WORK/bin
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "PASS $*"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $*"; }
chk() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }

# ------------------------------------------------------------------ fakes (CASE = the case root, exported per case)
cat > $B/_guard <<'EOF'
g() { for a in "$@"; do case "$a" in /*) case "$a" in "$CASE"/*|"$CASE") ;; *) echo "FAKE REFUSED path outside the case: $a" >> "$CASE/calls.log"; exit 99;; esac;; esac; done; }
lsn() { echo "   9: 00000000:$1 00000000:0000 0A 00000000:00000000 00:00000000 00000000     0        0 1 1 0 $2" >> "$CASE/proc/net/tcp"; }
unlsn() { grep -v " $1\$" "$CASE/proc/net/tcp" > "$CASE/proc/net/tcp.t"; mv "$CASE/proc/net/tcp.t" "$CASE/proc/net/tcp"; }
EOF
mk() { printf '#!/bin/bash\n. %s/_guard\necho "%s $*" >> "$CASE/calls.log"\n%s\n' "$B" "$1" "$2" > "$B/$1"; chmod 755 "$B/$1"; }
for t in logger sync sleep modprobe ex4log; do mk $t 'exit 0'; done
mk pidof 'exit 1'
mk dmesg 'echo "EXT4-fs (md1): fake"; exit 0'
mk mount 'g "$@"; M=$CASE/proc/mounts
if [ "$1" = -o ] && [ "$2" = remount,ro ]; then sed -i "s# $3 ext4 rw# $3 ext4 ro#" $M; exit 0; fi
if [ "$1" = -t ] && [ "$2" = ext4 ]; then d=$6; rmdir "$d" || exit 1; mkdir -p "$CASE/md1fs"; ln -s "$CASE/md1fs" "$d"; echo "/dev/md1 $d ext4 $4 0 0" >> $M; exit 0; fi
if [ "$1" = -t ] && [ "$2" = nfsd ]; then echo "nfsd $4 nfsd rw 0 0" >> $M; mkdir -p "$4"; exit 0; fi
exit 1'
mk umount 'g "$@"; M=$CASE/proc/mounts; d=$1; grep -q " $d " $M || exit 1
grep -v " $d " $M > $M.t; mv $M.t $M; if [ -L "$d" ]; then rm "$d"; mkdir "$d"; fi; exit 0'
mk uci 'U=$CASE/uci; mkdir -p $U; [ "$1" = -q ] && shift; case "$1" in
get) [ -f "$U/$2" ] && cat "$U/$2" || exit 1;; set) k=${2%%=*}; v=${2#*=}; printf "%s\n" "$v" > "$U/$k";; commit) :;; esac; exit 0'
mk mdadm 'g "$@"; S=$CASE/sys/block/md1; case "$1" in
--examine) cat "$CASE/examine/${2##*/}" || exit 1;;
--assemble) printf "md1 : active raid5 sdd2[3] sdc2[2] sdb2[1] sda2[0]\n      11720655360 blocks super 1.0 level 5, 64k chunk, algorithm 2 [4/4] [UUUU]\n" >> "$CASE/proc/mdstat"
  mkdir -p $S/md $S/queue; echo 256 > $S/md/stripe_cache_size; echo 0 > $S/md/skip_copy; echo idle > $S/md/sync_action; echo clean > $S/md/array_state; echo 128 > $S/queue/read_ahead_kb;;
--stop) sed -i "/^md1 /,+1d" "$CASE/proc/mdstat";;
--readwrite) :;; *) exit 1;; esac; exit 0'
mk rpcbind 'lsn 006F rpcbind; exit 0'
mk rpc.statd 'exit 0'
mk rpc.mountd 'lsn 800C rpc.mountd; exit 0'
mk exportfs 'exit 0'
mk killall '[ -e "$CASE/ctl/mountd_stuck" ] || for p in "$@"; do unlsn "$p"; done; exit 0'
mk rpc.nfsd 'N=$CASE/proc/fs/nfsd; if [ "$1" = 0 ]; then echo 0 > $N/threads; unlsn nfsd; exit 0; fi; echo 8 > $N/threads; lsn 0801 nfsd; exit 0'

mkroot() {      # $1 = case name: members sda..sdd behind ata hosts, clean examine text, a stock /etc/init.d/nfsd fake
	CASE=$WORK/$1; export CASE; [ -e "$CASE" ] && { echo "case $CASE exists"; exit 2; }
	mkdir -p $CASE/{sys/block,proc/net,proc/sys/vm,proc/fs/nfsd,dev,etc/config,etc/init.d,etc/rc.d,tmp,mnt/md1,vln,examine,uci,ctl}
	: > $CASE/proc/mounts; : > $CASE/proc/mdstat; : > $CASE/calls.log
	printf '  sl  local_address rem_address   st\n' > $CASE/proc/net/tcp
	printf 'MemFree:  100000 kB\n' > $CASE/proc/meminfo; echo 0 > $CASE/proc/sys/vm/drop_caches; echo 0 > $CASE/proc/sys/vm/dirty_bytes; echo 0 > $CASE/proc/sys/vm/dirty_background_bytes
	echo 0 > $CASE/proc/fs/nfsd/threads
	n=0; for d in sda sdb sdc sdd; do n=$((n + 1))
		mkdir -p $CASE/devices/pci0/ata$n/host0/target/$d $CASE/sys/block/$d/queue; ln -s $CASE/devices/pci0/ata$n/host0/target/$d $CASE/sys/block/$d/device
		echo 128 > $CASE/sys/block/$d/queue/read_ahead_kb; touch $CASE/dev/${d}2
		printf '          Magic : a92b4efc\n        Version : 1.0\n    Feature Map : 0x1\n     Array UUID : 11111111:22222222:33333333:44444444\n     Raid Level : raid5\n   Raid Devices : 4\n     Chunk Size : 64K\n         Layout : left-symmetric\n          State : clean\n         Events : 4242\n    Array State : AAAA ("A" == active, "." == missing, "R" == replacing)\n' > $CASE/examine/${d}2
	done
	# OpenWrt's stock nfsd init script, faked: enable/disable make/remove the rc.d links like the real one; every call logged
	printf '#!/bin/sh\necho "init.d/nfsd $*" >> "%s/calls.log"\ncase "$1" in enable) : > "%s/etc/rc.d/S99nfsd"; : > "%s/etc/rc.d/K60nfsd";; disable) rm -f "%s/etc/rc.d/S99nfsd" "%s/etc/rc.d/K60nfsd";; enabled) [ -e "%s/etc/rc.d/S99nfsd" ]; exit;; esac\nexit 0\n' \
		"$CASE" "$CASE" "$CASE" "$CASE" "$CASE" "$CASE" > $CASE/etc/init.d/nfsd; chmod 755 $CASE/etc/init.d/nfsd
	S=$SRC/usr/sbin/ex4-svc; O=$CASE/svc
	sed -e "s#^SYS=/sys; PROC=/proc; DEV=/dev; ETC=/etc; TMPD=/tmp; MNT=/mnt/md1; MD=/dev/md1; MDN=md1\$#SYS=$CASE/sys; PROC=$CASE/proc; DEV=$CASE/dev; ETC=$CASE/etc; TMPD=$CASE/tmp; MNT=$CASE/mnt/md1; MD=$CASE/dev/md1; MDN=md1#" \
	    -e "s#^VMP=/proc/sys/vm; NFSD=/proc/fs/nfsd; VLN=/var/lib/nfs; NFSD_WAIT=30\$#VMP=$CASE/proc/sys/vm; NFSD=$CASE/proc/fs/nfsd; VLN=$CASE/vln; NFSD_WAIT=3#" \
	    -e 's#\[ -b "\$DEV/\${d}2" \]#[ -e "$DEV/${d}2" ]#' \
	    -e "s#/usr/sbin/ex4log#$B/ex4log#g; s#/usr/libexec/ex4/ex4-apply#$CASE/no-ex4-apply#g" "$S" > "$O"
	diff "$S" "$O" | grep -c '^<' > "$O.changed"; chmod 755 "$O"
}
X() { PATH=$B:/usr/bin:/bin "$SH" $CASE/svc "$@"; }
exp1() { printf '/mnt/md1/Backups 192.0.2.10(rw,sync,no_subtree_check)\n' > $CASE/etc/exports; }
calls() { grep -c "^$1" $CASE/calls.log; }
uval() { cat $CASE/uci/ex4svc.main.nfs 2>/dev/null; }
listen() { grep -q ":$1 00000000:0000 0A" $CASE/proc/net/tcp; }

echo "== shell: $SH; ex4-svc: $(md5sum < $SRC/usr/sbin/ex4-svc | cut -d' ' -f1)"
chk "sh -n ex4-svc ($SH)" "$SH" -n "$SRC/usr/sbin/ex4-svc"
[ "$SH" = dash ] || { echo "== $SH: device cases skipped (its mount/umount applets shadow the fakes, as in sim-persist.sh)"; echo "RESULT $PASS pass, $FAIL fail"; [ $FAIL = 0 ]; exit; }
chk "N00 ex4-svc never calls 'ex4-apply service' (ex4-apply calls ex4-svc nfs: no loop)" sh -c "! grep -E 'ex4-apply[^|;&]* service' '$SRC/usr/sbin/ex4-svc' | grep -v '^#' | grep -q ."
chk "N00 ex4-svc never enables the stock nfsd (no 'init.d/nfsd enable' / 'nfsd start' in it)" sh -c "! grep -v '^[[:space:]]*#' '$SRC/usr/sbin/ex4-svc' | grep -qE 'init\.d/nfsd (enable|start)'"
chk "N00 ex4-svc never uses 'flock -w' (BusyBox flock has no -w: found on the EX4 Nov 29 2026; lock_wait retries flock -n)" sh -c "! grep -v '^[[:space:]]*#' '$SRC/usr/sbin/ex4-svc' | grep -qE 'flock[^|;&]* -w'"
chk "N00 files/etc/config/ex4svc ships option nfs '1' (default ON = the boot behavior before the switch)" grep -q "^	option nfs '1'\$" $SRC/etc/config/ex4svc

mkroot n01; exp1; X start > $CASE/out 2>&1
chk "N01 boot, nfs setting absent (default 1) + an export -> NFS up as before (rpc.nfsd -N 4 -U 8, 2049 listening)" sh -c "grep -q 'NFSv3 up (try 1' $CASE/out && [ \$(grep -c 'rpc.nfsd -N 4 -U 8' $CASE/calls.log) = 1 ] && grep -q ':0801 00000000:0000 0A' $CASE/proc/net/tcp"
X nfs status > $CASE/st 2>&1
chk "N01 nfs status: one line 'nfs: setting on, up, 8 threads, 1 export(s)'" sh -c "[ \"\$(cat $CASE/st)\" = 'nfs: setting on, up, 8 threads, 1 export(s)' ]"
X status > $CASE/st2 2>&1
chk "N01 ex4-svc status carries the nfs line" grep -qx 'nfs: setting on, up, 8 threads, 1 export(s)' $CASE/st2

mkroot n02; exp1; echo 0 > $CASE/uci/ex4svc.main.nfs; X start > $CASE/out 2>&1
chk "N02 boot with nfs '0' + an export -> md1 rw, NO NFS (no rpcbind / rpc.nfsd call), one line says why" sh -c "grep -q 'ext4 rw at' $CASE/out && ! grep -qE '^(rpcbind|rpc.nfsd|rpc.mountd)' $CASE/calls.log && grep -q 'ex4svc.main.nfs is 0 .*NFS not started' $CASE/out"

mkroot n03; exp1; X nfs on > $CASE/out 2>&1; r=$?
chk "N03 nfs on, service mode NOT up (no array) -> REFUSED rc 1, nothing started, setting not written" sh -c "[ $r = 1 ] && grep -q 'REFUSED: nfs on: service mode is not up' $CASE/out && ! grep -qE '^(rpcbind|rpc.nfsd|rpc.mountd|init.d/nfsd)' $CASE/calls.log && [ ! -e $CASE/uci/ex4svc.main.nfs ]"
mkroot n03b; exp1; X start > /dev/null 2>&1; X stop > /dev/null 2>&1; : > $CASE/calls.log; X nfs on > $CASE/out 2>&1; r=$?
chk "N03b nfs on after ex4-svc stop (md1 unmounted, rw-active gone) -> REFUSED rc 1" sh -c "[ $r = 1 ] && grep -q 'REFUSED: nfs on' $CASE/out && ! grep -q '^rpc.nfsd -N' $CASE/calls.log"

mkroot n04; exp1; echo 0 > $CASE/uci/ex4svc.main.nfs; X start > /dev/null 2>&1; : > $CASE/calls.log; X nfs on > $CASE/out 2>&1; r=$?
chk "N04 nfs on in service mode (booted with nfs 0) -> rc 0, NFS up (one rpc.nfsd -N 4 -U 8), setting saved 1, last line 'nfs: on, NFSv3 up'" sh -c "[ $r = 0 ] && [ \$(grep -c '^rpc.nfsd -N 4 -U 8' $CASE/calls.log) = 1 ] && [ \"\$(cat $CASE/uci/ex4svc.main.nfs)\" = 1 ] && tail -n 1 $CASE/out | grep -q '^ex4-svc: nfs: on, NFSv3 up (8 threads, 2049 listening, 1 export(s))'"
chk "N04 nfs on: stock script's half-start stopped + strays cleared BEFORE the start (init.d/nfsd stop, killall, then rpcbind)" sh -c "a=\$(grep -n '^init.d/nfsd stop' $CASE/calls.log | head -n 1 | cut -d: -f1); k=\$(grep -n '^killall' $CASE/calls.log | head -n 1 | cut -d: -f1); b=\$(grep -n '^rpcbind' $CASE/calls.log | head -n 1 | cut -d: -f1); [ -n \"\$a\" ] && [ -n \"\$k\" ] && [ -n \"\$b\" ] && [ \$a -lt \$b ] && [ \$k -lt \$b ]"
chk "N04 nfs on never enables or starts the stock nfsd" sh -c "! grep -qE '^init.d/nfsd (enable|start)' $CASE/calls.log && [ ! -e $CASE/etc/rc.d/S99nfsd ]"
n1=$(calls 'rpc.nfsd -N'); e1=$(calls 'exportfs -ra'); X nfs on > $CASE/out2 2>&1; r=$?
chk "N05 nfs on again (already up) -> rc 0, NO second rpc.nfsd, one more exportfs -ra, says re-exported" sh -c "[ $r = 0 ] && [ \$(grep -c '^rpc.nfsd -N' $CASE/calls.log) = $n1 ] && [ \$(grep -c '^exportfs -ra' $CASE/calls.log) = $((e1 + 1)) ] && tail -n 1 $CASE/out2 | grep -q 'NFS was already up (8 threads, 2049 listening): re-exported, 1 export(s)'"
X nfs off > $CASE/out3 2>&1; r=$?
chk "N06 nfs off -> rc 0, rpc.nfsd 0 + killall, setting saved 0, 0 listeners on 2049/111/32780, threads 0" sh -c "[ $r = 0 ] && grep -q '^rpc.nfsd 0' $CASE/calls.log && grep -q '^killall rpc.mountd rpc.statd rpcbind' $CASE/calls.log && [ \"\$(cat $CASE/uci/ex4svc.main.nfs)\" = 0 ] && ! grep -q ':0801 00000000:0000 0A' $CASE/proc/net/tcp && ! grep -q ':006F 00000000:0000 0A' $CASE/proc/net/tcp && ! grep -q ':800C 00000000:0000 0A' $CASE/proc/net/tcp && [ \$(cat $CASE/proc/fs/nfsd/threads) = 0 ] && tail -n 1 $CASE/out3 | grep -q 'nfs: off (saved), NFS down (0 listeners on 2049/111/32780)'"
X nfs status > $CASE/st 2>&1
chk "N06 nfs status after off: 'nfs: setting off, down, 0 threads, 1 export(s)'" sh -c "[ \"\$(cat $CASE/st)\" = 'nfs: setting off, down, 0 threads, 1 export(s)' ]"
X stop > /dev/null 2>&1; : > $CASE/calls.log; X start > $CASE/out4 2>&1
chk "N07 the next boot after nfs off (setting 0 persisted) -> no NFS started, line says why" sh -c "grep -q 'ext4 rw at' $CASE/out4 && ! grep -qE '^(rpcbind|rpc.nfsd)' $CASE/calls.log && grep -q 'ex4svc.main.nfs is 0' $CASE/out4"

mkroot n08; exp1; echo 0 > $CASE/uci/ex4svc.main.nfs; X start > /dev/null 2>&1; : > $CASE/etc/rc.d/S99nfsd; : > $CASE/etc/rc.d/K60nfsd; : > $CASE/calls.log
X nfs on > $CASE/out 2>&1; r=$?
chk "N08 stock nfsd left ENABLED (rc.d links, the old switch) -> nfs on disables it (says so), links gone, then NFS up rc 0" sh -c "[ $r = 0 ] && grep -q '^init.d/nfsd disable' $CASE/calls.log && [ ! -e $CASE/etc/rc.d/S99nfsd ] && [ ! -e $CASE/etc/rc.d/K60nfsd ] && grep -q 'the stock /etc/init.d/nfsd was enabled (the old web switch): disabled' $CASE/out && grep -q 'nfs: on, NFSv3 up' $CASE/out"

mkroot n09; X start > /dev/null 2>&1; echo 0 > $CASE/uci/ex4svc.main.nfs; : > $CASE/calls.log; X nfs on > $CASE/out 2>&1; r=$?
chk "N09 nfs on with NO export line -> rc 0, setting saved 1, says NFS starts once an export is set, no rpc.nfsd" sh -c "[ $r = 0 ] && [ \"\$(cat $CASE/uci/ex4svc.main.nfs)\" = 1 ] && tail -n 1 $CASE/out | grep -q 'no export line yet' && ! grep -q '^rpc.nfsd -N' $CASE/calls.log"

mkroot n10; exp1; X start > /dev/null 2>&1; touch $CASE/ctl/mountd_stuck; X nfs off > $CASE/out 2>&1; r=$?
chk "N10 nfs off while rpcbind + mountd will not die -> rc 1, names the ports still listening, setting still saved 0" sh -c "[ $r = 1 ] && tail -n 1 $CASE/out | grep -q 'still listening on: 111 32780' && [ \"\$(cat $CASE/uci/ex4svc.main.nfs)\" = 0 ]"

mkroot n11; X nfs bogus > $CASE/out 2>&1; r=$?
chk "N11 nfs with a wrong word -> usage, rc 64, nothing called" sh -c "[ $r = 64 ] && grep -q 'usage: ex4-svc nfs on | off | status' $CASE/out && ! grep -qE '^(rpc|init.d|killall|uci)' $CASE/calls.log"

echo "== copy: lines changed vs the shipped ex4-svc (path constants + named test lines only): $(cat $WORK/n01/svc.changed)"
diff $SRC/usr/sbin/ex4-svc $WORK/n01/svc | grep '^<' | sed 's/^< /      was: /' | cut -c1-150
grep -h 'FAKE REFUSED' $WORK/*/calls.log && bad "a fake was handed a path outside its case" || ok "no fake was ever handed a path outside its case root"
echo "RESULT $PASS pass, $FAIL fail"
[ $FAIL = 0 ]
