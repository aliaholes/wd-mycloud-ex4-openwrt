#!/bin/bash
# sim-r5.sh (r5, Nov 29 2026): the three box-side changes of persist r5 run OFF the box, the way sim-persist.sh runs the rest
# (same copy rule: only path-constant lines and NAMED test lines differ from the shipped scripts; counted and printed at the end).
# Its own file because strict-ubi-forms.sh pins sim-persist.sh by md5 (a C4 receipt).
#   F  ex4-persist F5: the tries read when ex4boot does not mount read-only -> T is a number (0), no '[: integer expression
#      expected', the mode follows the documented policy (unreadable = 0). Device fakes: dash only (see sim-persist.sh).
#   H  the smartd alert chain: what smartd 7.5 does (smartd.cpp MailWarning: the SMARTD_* environment, SMARTD_SUBJECT="",
#      SMARTD_ADDRESS="" for -m <nomailer>, SMARTD_MAILER = the -M exec path, then popen("/etc/smartd_warning.sh 2>&1")) ->
#      /etc/smartd_warning.sh -> smart-alert -> the alert line in /tmp/ex4-alerts.log + /ex4data/var/alerts.log, with
#      NOTHING on stdout/stderr (smartd logs any output as CRIT). Both shells.
#   M  ex4-memlog (+ 97_ex4_memlog): where it writes, where it never writes (no ex4data, safe mode, ro mounts), the caps and
#      the one-generation rotation, the lock. Both shells.
#   bash sim-r5.sh SRC_FILES_DIR WORK SHELL       (SHELL = dash | busybox)
# smartd itself is NOT run (no real disk offline): H replays the environment smartd's source sets, nothing more.
set -u
SRC=$(readlink -f "$1"); WORK=$2; SH=$3
[ -e "$WORK" ] && { echo "WORK $WORK exists"; exit 2; }
mkdir -p "$WORK/bin"; WORK=$(readlink -f "$WORK"); B=$WORK/bin
if [ "$SH" = busybox ]; then mkdir -p "$WORK/bbsh"; ln -s "$(command -v busybox)" "$WORK/bbsh/ash"; SH=$WORK/bbsh/ash; fi
SHP=$(command -v "$SH")
PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); echo "PASS $*"; }
bad() { FAIL=$((FAIL + 1)); echo "FAIL $*"; }
chk() { local d=$1; shift; if "$@"; then ok "$d"; else bad "$d"; fi; }

# ------------------------------------------------------------------ fakes (as sim-persist.sh's; CASE exported per case)
cat > $B/_guard <<'EOF'
g() { for a in "$@"; do case "$a" in /*) case "$a" in "$CASE"/*|"$CASE") ;; *) echo "FAKE REFUSED path outside the case: $a" >> "$CASE/calls.log"; exit 99;; esac;; esac; done; }
EOF
mk() { printf '#!/bin/bash\n. %s/_guard\necho "%s $*" >> "$CASE/calls.log"\n%s\n' "$B" "$1" "$2" > "$B/$1"; chmod 755 "$B/$1"; }
mk ubiattach 'g "$@"; [ -e "$CASE/ctl/attach_fail" ] && exit 1; mkdir -p "$CASE/sys/class/ubi/ubi3"; echo 3 > "$CASE/sys/class/ubi/ubi3/mtd_num"; touch "$CASE/dev/ubi3_0" "$CASE/dev/ubi3_1"; exit 0'
mk ubidetach 'exit 0'
for t in logger sync sleep ex4log; do mk $t 'exit 0'; done
mk mount 'g "$@"; M=$CASE/proc/mounts
ro=rw; if [ "$1" = -t ] && [ "$2" = ubifs ]; then shift 2; [ "$1" = -o ] && { ro=$2; shift 2; }; v=${1#ubi3:}; d=$2
  [ -e "$CASE/sys/class/ubi/ubi3" ] || exit 1; [ -e "$CASE/ctl/nomount_$v" ] && exit 1; [ -d "$CASE/vol/$v" ] || exit 1
  rmdir "$d" 2>/dev/null || exit 1; ln -s "$CASE/vol/$v" "$d"; echo "ubi3:$v $d ubifs $ro 0 0" >> $M; exit 0; fi
if [ "$1" = -o ] && [ "$2" = bind ]; then s=$3; d=$4; mv "$d" "$d.under" && ln -s "$s" "$d" && echo "$s $d none rw,bind 0 0" >> $M; exit $?; fi
exit 1'
mk umount 'g "$@"; M=$CASE/proc/mounts; d=$1; grep -q " $d " $M || exit 1
grep -v " $d " $M > $M.t; mv $M.t $M; if [ -L "$d" ]; then rm "$d"; if [ -e "$d.under" ]; then mv "$d.under" "$d"; else mkdir "$d"; fi; fi; exit 0'

mkroot() {
	CASE=$WORK/$1; export CASE; [ -e "$CASE" ] && { echo "case $CASE exists"; exit 2; }
	mkdir -p $CASE/{sys/class/ubi,sys/block/md1/md,proc/sys/kernel,dev,etc/config,etc/dropbear,etc/uci-defaults,etc/ex4,etc/crontabs,tmp,ex4data,ctl,vol/ex4boot,vol/ex4data/etc/config,mnt/md1}
	printf 'dev:    size   erasesize  name\nmtd3: 0cd00000 00020000 "image"\n' > $CASE/proc/mtd
	: > $CASE/proc/mounts; : > $CASE/calls.log
	echo 1 > $CASE/vol/ex4boot/tries; printf "config ex4 main\n" > $CASE/etc/config/ex4; printf "x\n" > $CASE/etc/uci-defaults/95_ex4_webui
	printf 'MemTotal:         508640 kB\nMemFree:          240744 kB\nMemAvailable:     362412 kB\nBuffers:               0 kB\nCached:            56012 kB\nShmem:             55100 kB\nSlab:              32700 kB\nSReclaimable:       1500 kB\nSUnreclaim:        31200 kB\nAnonPages:          4600 kB\nVmallocTotal:     507904 kB\nVmallocUsed:        3800 kB\n' > $CASE/proc/meminfo
	echo "139012.56 130000.00" > $CASE/proc/uptime; echo idle > $CASE/sys/block/md1/md/sync_action; echo none > $CASE/sys/block/md1/md/sync_completed
	echo "status up=60 level=1(LOW) acked=1 rpm=1020 tach=ok drives=sda:39 main=49 sata=0 soc=53 T=41 micro=answers frames_in=18295 acks=20 cmds=20/20 other=0 ready=acked events=2 clock=set" > $CASE/tmp/ex4fan.status
}
CHG=""
cpy() {         # $1 = shipped file, $2 = name in the case: constants (+ the shebang -> the shell under test) rewritten
	local s=$SRC/$1 o=$CASE/$2
	[ -f "$s" ] || { echo "MISSING $1 (not in this files/ tree)"; return 1; }
	sed -e "s#^SYS=/sys; PROC=/proc; DEV=/dev; ETC=/etc; TMPD=/tmp; DATA=/ex4data\$#SYS=$CASE/sys; PROC=$CASE/proc; DEV=$CASE/dev; ETC=$CASE/etc; TMPD=$CASE/tmp; DATA=$CASE/ex4data#" \
	    -e "s#^PROC=/proc; SYS=/sys; TMPD=/tmp; DATA=/ex4data; MNT=/mnt/md1\$#PROC=$CASE/proc; SYS=$CASE/sys; TMPD=$CASE/tmp; DATA=$CASE/ex4data; MNT=$CASE/mnt/md1#" \
	    -e "1s#^\#!/bin/sh\$#\#!$SHP#" \
	    -e "s#/usr/sbin/ex4log#$B/ex4log#g" "$s" > "$o"
	chmod 755 "$o"; CHG="$CHG $1:$(diff "$s" "$o" | grep -c '^<')"
}
X() { PATH=$B:/usr/bin:/bin "$SH" "$@"; }

echo "== shell: $SH; sources: $SRC"
for f in usr/sbin/ex4-persist usr/sbin/ex4-memlog etc/uci-defaults/97_ex4_memlog etc/smartd_warning.sh usr/libexec/ex4/smart-alert; do
	if [ -f "$SRC/$f" ]; then chk "sh -n $f" "$SH" -n "$SRC/$f"; else bad "sh -n $f (MISSING from files/)"; fi
done

# ------------------------------------------------------------------ H: the smartd alert chain (both shells)
hroot() {       # $1 = case; $2 = mount ex4data (1/0): the warning script + the hook as the image has them
	mkroot $1
	[ -f "$SRC/etc/smartd_warning.sh" ] && cpy etc/smartd_warning.sh etc/smartd_warning.sh
	mkdir -p $CASE/usr/libexec/ex4
	# smart-alert has no constants line: its five paths are the NAMED test lines (counted below), every other byte equal
	sed -e "1s#^\#!/bin/sh\$#\#!$SHP#" -e "s#/tmp/ex4-alerts.log#$CASE/tmp/ex4-alerts.log#" -e "s# /ex4data ' /proc/mounts# $CASE/ex4data ' $CASE/proc/mounts#" \
	    -e "s#/ex4data/var#$CASE/ex4data/var#g" -e "s#^logger #$B/logger #" -e "s#/usr/sbin/ex4log#$B/ex4log#g" \
	    $SRC/usr/libexec/ex4/smart-alert > $CASE/usr/libexec/ex4/smart-alert; chmod 755 $CASE/usr/libexec/ex4/smart-alert
	HCHG=$(diff $SRC/usr/libexec/ex4/smart-alert $CASE/usr/libexec/ex4/smart-alert | grep -c '^<')
	[ "$2" = 1 ] && echo "ubi3:ex4data $CASE/ex4data ubifs rw,relatime 0 0" >> $CASE/proc/mounts
	return 0
}
smartd() {      # what MailWarning() does for '-m <nomailer> -M exec smart-alert', then popen(warning_script " 2>&1"); $1 = subject
	env -i CASE=$CASE PATH=$B:/usr/bin:/bin SMARTD_MAILER=$CASE/usr/libexec/ex4/smart-alert \
	    SMARTD_MESSAGE="Device: /dev/sdd [SAT], 1 Currently unreadable (pending) sectors" SMARTD_PREVCNT=0 \
	    SMARTD_TFIRST="Sat Nov 28 06:23:55 2026 PST" SMARTD_TFIRSTEPOCH=1796394235 SMARTD_FAILTYPE=CurrentPendingSector \
	    SMARTD_ADDRESS="${ADDR-}" SMARTD_DEVICESTRING="/dev/sdd [SAT]" SMARTD_DEVICETYPE=sat SMARTD_DEVICE=/dev/sdd \
	    SMARTD_DEVICEINFO="WDC WD40EFRX-68WT0N0, S/N:WD-WCC4E0713549, WWN:5-0014ee-2099da2c4, FW:80.00A80, 4.00 TB" \
	    SMARTD_NEXTDAYS= SMARTD_SUBJECT="${1-}" "$SH" -c "$CASE/etc/smartd_warning.sh 2>&1" > $CASE/popen.out; echo $? > $CASE/popen.rc
}
hroot h01 1; ADDR= smartd ""
chk "H01 nomailer warning -> rc 0 (got $(cat $CASE/popen.rc)), NOTHING on stdout/stderr (smartd logs any byte as CRIT; got $(wc -c < $CASE/popen.out) B)" \
	sh -c "[ \$(cat $CASE/popen.rc) = 0 ] && [ ! -s $CASE/popen.out ]"
chk "H01 the alert line lands in /tmp/ex4-alerts.log AND /ex4data/var/alerts.log (device, type, first, message)" sh -c \
	"grep -q 'smartd device=/dev/sdd type=CurrentPendingSector first=Sat Nov 28 06:23:55 2026 PST msg=Device: /dev/sdd \[SAT\], 1 Currently unreadable (pending) sectors' $CASE/tmp/ex4-alerts.log && cmp -s $CASE/tmp/ex4-alerts.log $CASE/ex4data/var/alerts.log"
[ -s $CASE/tmp/ex4-alerts.log ] && echo "   line: $(cat $CASE/tmp/ex4-alerts.log)"
chk "H01 the hook's syslog + black-box calls made (logger -t ex4-alert -p daemon.crit; ex4log note ALERT)" sh -c "grep -q '^logger -t ex4-alert -p daemon.crit' $CASE/calls.log && grep -q '^ex4log note ALERT' $CASE/calls.log"
hroot h02 0; ADDR= smartd ""
chk "H02 ex4data not mounted -> the /tmp line only, no /ex4data/var created" sh -c "[ -s $CASE/tmp/ex4-alerts.log ] && [ ! -e $CASE/ex4data/var ]"
hroot h03 1; ADDR= smartd "SMART error (x) detected on host: ex4"
chk "H03 SMARTD_SUBJECT already set (recursion: -M exec pointed at the script) -> rc 1, no alert line" sh -c "[ \$(cat $CASE/popen.rc) = 1 ] && [ ! -e $CASE/tmp/ex4-alerts.log ] && grep -q 'possible recursion' $CASE/popen.out"
hroot h04 1; ADDR="root@example.invalid" smartd ""
chk "H04 a mail address (-m ADDR, no mailer in this image) -> rc 1, one line saying so, the hook not run" sh -c "[ \$(cat $CASE/popen.rc) = 1 ] && [ ! -e $CASE/tmp/ex4-alerts.log ] && grep -q 'no mailer in this image' $CASE/popen.out"

# ------------------------------------------------------------------ M: ex4-memlog (both shells)
mroot() { mkroot $1; cpy usr/sbin/ex4-memlog memlog || return 1; }
rwmounts() { [ "$1" = 1 ] && echo "ubi3:ex4data $CASE/ex4data ubifs rw,relatime 0 0" >> $CASE/proc/mounts; [ "$2" = 1 ] && echo "/dev/md1 $CASE/mnt/md1 ext4 rw,noatime,nodiratime 0 0" >> $CASE/proc/mounts; return 0; }
LINE_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9:]{8} up=139012\.56 MemFree=240744 MemAvailable=362412 Cached=56012 Shmem=55100 Slab=32700 SUnreclaim=31200 AnonPages=4600 VmallocUsed=3800 md1=idle sync=none frames_in=18295$'
if mroot m01; then
	rwmounts 1 1; X $CASE/memlog > $CASE/out 2>&1; echo $? > $CASE/rc
	chk "M01 ex4data rw + md1 rw -> rc 0, silent, ONE line in each, every field a real value" sh -c "[ \$(cat $CASE/rc) = 0 ] && [ ! -s $CASE/out ] && [ \$(wc -l < $CASE/ex4data/var/memlog) = 1 ] && [ \$(wc -l < $CASE/mnt/md1/alia/sys/memlog) = 1 ] && grep -Eq '$LINE_RE' $CASE/ex4data/var/memlog && cmp -s $CASE/ex4data/var/memlog $CASE/mnt/md1/alia/sys/memlog"
	[ -s $CASE/ex4data/var/memlog ] && echo "   line: $(cat $CASE/ex4data/var/memlog)"
	X $CASE/memlog; chk "M01 a second run appends (2 lines each)" sh -c "[ \$(wc -l < $CASE/ex4data/var/memlog) = 2 ] && [ \$(wc -l < $CASE/mnt/md1/alia/sys/memlog) = 2 ]"
	mroot m02; rwmounts 1 1; : > $CASE/tmp/ex4-safe-config; X $CASE/memlog
	chk "M02 SAFE MODE (/tmp/ex4-safe-config) -> nothing to the store (no /ex4data/var), md1 still gets its line" sh -c "[ ! -e $CASE/ex4data/var ] && [ \$(wc -l < $CASE/mnt/md1/alia/sys/memlog) = 1 ]"
	mroot m03; X $CASE/memlog; echo $? > $CASE/rc
	chk "M03 nothing mounted (ex4data absent, md1 absent) -> rc 0, NOTHING written, no directory made" sh -c "[ \$(cat $CASE/rc) = 0 ] && [ ! -e $CASE/ex4data/var ] && [ ! -e $CASE/mnt/md1/alia ] && [ -z \"\$(find $CASE/ex4data $CASE/mnt/md1 -mindepth 1)\" ]"
	mroot m04; echo "ubi3:ex4data $CASE/ex4data ubifs ro,relatime 0 0" >> $CASE/proc/mounts; echo "/dev/md1 $CASE/mnt/md1 ext4 ro,noatime 0 0" >> $CASE/proc/mounts; X $CASE/memlog
	chk "M04 both mounted READ-ONLY -> nothing written" sh -c "[ ! -e $CASE/ex4data/var ] && [ ! -e $CASE/mnt/md1/alia ]"
	mroot m05; rwmounts 1 0; mkdir -p $CASE/ex4data/var; head -c 131072 /dev/zero | tr '\0' 'a' > $CASE/ex4data/var/memlog; echo old1 > $CASE/ex4data/var/memlog.1; X $CASE/memlog
	chk "M05 ex4data memlog at 128 KiB -> moved to memlog.1 (the old .1 gone: ONE generation), a new memlog of 1 line" sh -c "[ \$(wc -c < $CASE/ex4data/var/memlog.1) = 131072 ] && [ \$(wc -l < $CASE/ex4data/var/memlog) = 1 ] && [ \$(ls $CASE/ex4data/var | wc -l) = 2 ]"
	head -c 1000 /dev/zero | tr '\0' 'b' > $CASE/ex4data/var/memlog; X $CASE/memlog
	chk "M05 under the cap -> appended, no rotation" sh -c "[ \$(wc -c < $CASE/ex4data/var/memlog) -gt 1000 ] && [ \$(wc -c < $CASE/ex4data/var/memlog.1) = 131072 ]"
	mroot m06; rwmounts 0 1; mkdir -p $CASE/mnt/md1/alia/sys; head -c 4194303 /dev/zero > $CASE/mnt/md1/alia/sys/memlog; X $CASE/memlog
	chk "M06 md1 memlog 1 B under 4 MiB -> appended (no rotation)" sh -c "[ ! -e $CASE/mnt/md1/alia/sys/memlog.1 ] && [ \$(wc -c < $CASE/mnt/md1/alia/sys/memlog) -gt 4194303 ]"
	X $CASE/memlog
	chk "M06 md1 memlog over 4 MiB -> memlog.1 + a new 1-line memlog" sh -c "[ -e $CASE/mnt/md1/alia/sys/memlog.1 ] && [ \$(wc -l < $CASE/mnt/md1/alia/sys/memlog) = 1 ]"
	mroot m07; rwmounts 1 1; flock $CASE/tmp/ex4-memlog.lock sleep 3 & hp=$!; sleep 0.5; s0=$(date +%s); X $CASE/memlog; r=$?; s1=$(date +%s); wait $hp
	chk "M07 another run holds the lock -> exits at once (rc $r, $((s1 - s0)) s), writes nothing" sh -c "[ $r = 0 ] && [ $((s1 - s0)) -le 1 ] && [ ! -e $CASE/ex4data/var ]"
	mroot m08; rwmounts 0 1; rm -f $CASE/tmp/ex4fan.status; rm -rf $CASE/sys/block/md1; X $CASE/memlog > $CASE/out 2>&1
	chk "M08 no ex4fan status, no md1 sysfs -> '?' in their places, the line keeps its shape" grep -Eq ' md1=\? sync=\? frames_in=\?$' $CASE/mnt/md1/alia/sys/memlog
	chk "M08 ... and SILENT (cron would mail or log any byte)" test ! -s $CASE/out
	mkroot m09; sed -e "1s#^\#!/bin/sh\$#\#!$SHP#" -e "s#/etc/crontabs#$CASE/etc/crontabs#g" $SRC/etc/uci-defaults/97_ex4_memlog > $CASE/u97 2>/dev/null; chmod 755 $CASE/u97
	echo '*/5 * * * * /usr/libexec/ex4/ex4-apply watch' > $CASE/etc/crontabs/root; X $CASE/u97; X $CASE/u97
	chk "M09 97_ex4_memlog: the cron line once (run twice), every 10 min, the other lines kept, the logger NOT run" sh -c "[ \$(grep -c ex4-memlog $CASE/etc/crontabs/root) = 1 ] && grep -qx '\*/10 \* \* \* \* /usr/sbin/ex4-memlog' $CASE/etc/crontabs/root && grep -q 'ex4-apply watch' $CASE/etc/crontabs/root && ! ls $CASE/ex4data | grep -q ."
else
	bad "M01-M09 (ex4-memlog is not in this files/ tree)"
fi

# ------------------------------------------------------------------ F: ex4-persist F5 (dash: the device fakes)
if [ "${SH##*/}" = dash ]; then
	mkroot f01; cpy usr/sbin/ex4-persist p; touch $CASE/ctl/nomount_ex4boot; X $CASE/p boot > $CASE/out 2>&1
	chk "F01 ex4boot does not mount ro, empty store -> tries=0 recorded (a number), MODE first" sh -c "grep -qx 'tries=0' $CASE/tmp/ex4-persist.state && grep -q '^mode=first' $CASE/tmp/ex4-persist.state && [ \$(grep -c '^tries=' $CASE/tmp/ex4-persist.state) = 1 ]"
	chk "F01 no '[: ... integer expression expected' (or any shell error) from the boot" sh -c "! grep -Eqi 'integer expression|illegal number|unexpected operator|bad number' $CASE/out"
	chk "F01 the failure is still SAID (log + stderr), never swallowed" sh -c "grep -q 'ex4boot did not mount read-only (tries unknown, taken as 0)' $CASE/tmp/ex4-persist.log && grep -q 'ex4boot did not mount read-only' $CASE/out"
	echo "   state: $(tr '\n' ' ' < $CASE/tmp/ex4-persist.state)"
	mkroot f02; mkdir -p $CASE/vol/ex4data/etc/ex4-persist; : > $CASE/vol/ex4data/etc/ex4-persist/seeded; echo "config ex4 main # STORED" > $CASE/vol/ex4data/etc/config/ex4
	echo 2 > $CASE/vol/ex4boot/tries; cpy usr/sbin/ex4-persist p; touch $CASE/ctl/nomount_ex4boot; X $CASE/p boot > $CASE/out 2>&1
	chk "F02 seeded store, ex4boot unreadable (tries file says 2, unread) -> the documented policy: taken as 0 -> MODE persist, no shell error" sh -c "grep -qx 'tries=0' $CASE/tmp/ex4-persist.state && grep -q '^mode=persist' $CASE/tmp/ex4-persist.state && ! grep -Eqi 'integer expression|illegal number' $CASE/out"
	mkroot f03; mkdir -p $CASE/vol/ex4data/etc/ex4-persist; : > $CASE/vol/ex4data/etc/ex4-persist/seeded; echo 2 > $CASE/vol/ex4boot/tries; cpy usr/sbin/ex4-persist p; X $CASE/p boot > $CASE/out 2>&1
	chk "F03 (unchanged) readable tries 2 -> MODE safe, the flag file" sh -c "grep -qx 'tries=2' $CASE/tmp/ex4-persist.state && grep -q '^mode=safe' $CASE/tmp/ex4-persist.state && [ -e $CASE/tmp/ex4-safe-config ]"
	mkroot f04; cpy usr/sbin/ex4-persist p; echo 1 > $CASE/vol/ex4boot/tries; X $CASE/p boot > $CASE/out 2>&1
	chk "F04 (unchanged) readable tries 1 -> tries=1, MODE first" sh -c "grep -qx 'tries=1' $CASE/tmp/ex4-persist.state && grep -q '^mode=first' $CASE/tmp/ex4-persist.state"
else
	echo "== ${SH##*/}: F cases skipped (its mount/umount applets shadow the fakes; sim-persist.sh's rule)"
fi

echo "== copies: lines changed vs the shipped files (path constants + the shebang -> the shell under test):$CHG; smart-alert: ${HCHG:-?} named test line(s) (shebang, its 2 log paths, logger, ex4log)"
grep -h 'FAKE REFUSED' $WORK/*/calls.log 2>/dev/null && bad "a fake was handed a path outside its case" || ok "no fake was ever handed a path outside its case root"
echo "RESULT $PASS pass, $FAIL fail"
[ $FAIL = 0 ]
