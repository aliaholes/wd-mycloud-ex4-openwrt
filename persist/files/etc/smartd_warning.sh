#!/bin/sh
# /etc/smartd_warning.sh (EX4 persistent system, r5, Nov 29 2026): the warning script smartd ALWAYS runs. Minimal + POSIX.
#
# WHY THIS FILE EXISTS (from the source in the build, smartmontools 7.5, OpenWrt feeds/packages utils/smartmontools 7.5-r1):
# smartd.cpp MailWarning() never runs the `-M exec` program itself. It exports the SMARTD_* variables, sets SMARTD_MAILER to
# the -M exec path, and popen()s "<warning_script> 2>&1", where warning_script defaults to SMARTMONTOOLS_SMARTDSCRIPTDIR
# "/smartd_warning.sh" = /etc/smartd_warning.sh (sysconfdir /etc; `-w FILE` on smartd's command line changes it, and the
# stock /etc/init.d/smartd passes no -w). Upstream's script then `exec`s "$SMARTD_MAILER" </dev/null when SMARTD_ADDRESS is
# empty (-m <nomailer>). OpenWrt ships that script only in the `smartd-mail` package (with nail + msmtp), which this image
# does not have, so every warning died "sh: /etc/smartd_warning.sh: not found" (exit 127) and the hook never ran (seen on
# the EX4 Nov 27 2026, install-20261127 D2.8).
#
# THE CONTRACT KEPT (smartd_warning.sh.in, smartmontools 7.5): refuse recursion (smartd sets SMARTD_SUBJECT to ""; a
# non-empty one means someone pointed -M exec at this script); one of SMARTD_ADDRESS / SMARTD_MAILER must be set; export
# SMARTD_SUBJECT and SMARTD_FULLMESSAGE; with no address: unset SMARTD_ADDRESS and exec "$SMARTD_MAILER" </dev/null.
# NOT KEPT: plugins (@name addresses; this build has smartdplugindir=no) and mail (no mailer in this image: an address is
# refused with one line). Every byte this script or the hook writes to stdout/stderr is logged by smartd as CRIT
# "produced unexpected output", so the happy path is silent.
if [ -n "${SMARTD_SUBJECT:-}" ]; then
	echo "$0: SMARTD_SUBJECT is already set - possible recursion" >&2; exit 1
fi
if [ -z "${SMARTD_ADDRESS:-}${SMARTD_MAILER:-}" ]; then
	echo "$0: SMARTD_ADDRESS or SMARTD_MAILER must be set" >&2; exit 1
fi
h=$(cat /proc/sys/kernel/hostname 2>/dev/null); [ -n "$h" ] || h=ex4
SMARTD_SUBJECT="SMART error (${SMARTD_FAILTYPE:-[SMARTD_FAILTYPE]}) detected on host: $h"
SMARTD_FULLMESSAGE="The following warning/error was logged by the smartd daemon on $h:

${SMARTD_MESSAGE:-[SMARTD_MESSAGE]}

Device info:
${SMARTD_DEVICEINFO:-[SMARTD_DEVICEINFO]}
"
export SMARTD_SUBJECT SMARTD_FULLMESSAGE
if [ -n "${SMARTD_ADDRESS:-}" ]; then
	echo "$0: no mailer in this image (smartd-mail not installed): use -m <nomailer> -M exec PROGRAM" >&2; exit 1
fi
unset SMARTD_ADDRESS
exec "$SMARTD_MAILER" </dev/null
