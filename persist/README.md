# persist/: the INSTALLED system ("persist-v1"), the one that lives in `mtd3`

This folder builds the modern system an install puts into `mtd3`: the kernel set `stage2.sh` boots (`kernel.bin`, ATAGs,
`initrd.cpio`, `EXPECT`, `ADDRS`, the `tries` counter) in a UBIFS volume `ex4boot`, and the box's own settings in a second
small UBIFS volume `ex4data`. Read [../INSTALL.md](../INSTALL.md) and [../docs/LESSONS-2026-11.md](../docs/LESSONS-2026-11.md)
first. **This writes flash only through `../box/ex4-mtd3.sh` (ships `ARMED=0`), never by itself.**

## Status, plainly (one unit, ours)

| What | Status |
|---|---|
| Built off the box (our image: `mtd3.ubi` md5 `547b8337cf349d8b8a11e3a8c8eaae17`) | done Nov 26 2026; the off-box sims pass (`tests/`) |
| Under WD's 3.2.40 against a simulated mtd3 (nandsim): attach, both volumes mount, tries 0 -> 3 -> rescue | **proven** Nov 26-27 2026 (stage2 v2 r4, see `../stage2/v2/README.md`) |
| Under OpenWrt 6.12 from RAM, against the same simulated NAND (the C4 trial, `../c4/`) | **proven** Nov 27 2026: first-boot seed, mark-good 1 -> 0 read back, no auto-return, the stored config restored on the next boot, safe mode at tries 2, the not-good deadman reboots by itself |
| Written to the real `mtd3`, booted from flash | **done Nov 27 2026** (phase D2 in INSTALL.md): persist-v1 `547b8337` is the system on our unit |
| **r5** built off the box Nov 29 2026 (`mtd3.ubi` md5 `d14fc2843f26d7996aa924a10f010576`, same kernel.bin `c4bea1be`): the NFS switch fix, no backup copies in the image, the smartd alert chain, F5, the memory logger (below) | built + its checker PASS; **flashed on our unit Nov 29 2026** (in place: `atags.bin`, `initrd.cpio`, `EXPECT` replaced inside `ex4boot`, old ones kept as `*.v1`, EXPECT last; read back = MANIFEST; booted 6.12, marked good, smartd's first alert ran) |

What C4 does NOT prove: the real NAND driver under 6.12 on the real `mtd3` (C4 ran on nandsim with mtd3's geometry), and
3.2.40 and 6.12 taking turns writing the SAME UBI (each was seen reading the image as built and its own writes back).
Both are first seen at D2.

## What the installed system does at boot

- **No auto-return.** The trial's 20-minute reboot to stock, its deadman-to-stock and the read-write bench are taken out.
- **The tries counter.** stage2 (in mtd2, under WD's kernel) writes `tries = N+1` into `ex4boot` before every jump and refuses
  to jump at 3 (rescue: telnet, LAN). `ex4-markgood` (S98) writes `tries = 0` once the box is REACHABLE (br-lan has IPv4 AND
  sshd listens on 22, three checks 10 s apart), and reads it back.
- **The not-good deadman** (`ex4-notgood`, S04): no good mark within 10 minutes with carrier = reboot, so tries climbs.
- **Safe mode** (tries >= 2): the stored `/etc/config` is NOT used and nothing is written to the store (image defaults: DHCP,
  key-only ssh). The stored config is left for a person to fix.
- **What persists** (`ex4-persist`, an allow-list): `/etc/config/*` (bind-mounted live from `/ex4data`), dropbear's HOST keys
  (never `authorized_keys`: the image's key is the only key), the HTTPS cert, `/etc/ex4/smtp-pass`, `/etc/ups-watch/*`.
- **SERVICE MODE** (`ex4-svc`, `/etc/config/ex4svc`, **`enabled '1'` in this image**): behind THE RECOVERY WALL (the
  read-only checks of `ex4-md-ro`: 4 SATA members, raid5, one UUID, equal events, nothing rebuilding or reshaping) it assembles
  `md1` **read-write**, sets the measured knobs, mounts ext4 rw at `/mnt/md1` and serves NFSv3 (exports only from
  `/etc/config/ex4`). SMB stays off. **On first boot your existing WD array is mounted read-write.** If that is not what you
  want, set `enabled '0'` in `files/etc/config/ex4svc` before you build.
  **THE NFS SWITCH, FIXED IN THE TREE Nov 29 2026** (the web switch delegates to ex4-svc; persisted `nfs` setting; honest
  status). **In the r5 image, flashed on our unit Nov 29 2026** (in place: the three changed `ex4boot` files, old ones kept as `*.v1`; booted, marked good). A persist image built before this date still has the bug (the switch ran the
  stock `/etc/init.d/nfsd`, which fails here with rpc.nfsd errno 111; workaround: don't use the switch, reboot). The verbs:
  - `ex4-svc nfs on`: REFUSED (rc 1) unless service mode is up (md1 ext4 read-write at `/mnt/md1` and `/tmp/ex4-rw-active`).
    Saves `option nfs '1'`; if the stock `/etc/init.d/nfsd` was left enabled by the old switch, disables it and says so; if NFS
    is already up, only re-exports; otherwise stops the stock script's half-start and any stray daemon, then runs the same
    start as at boot. rc 0 only when NFS is really up (nfsd threads > 0 and 2049 listening), or when `/etc/exports` has no
    line yet (said: NFS then starts at boot, or at the next `nfs on`, once an export is set).
  - `ex4-svc nfs off`: stops NFS, saves `option nfs '0'` (no NFS at the next boot either); rc 0 when nothing listens on
    2049, 111 or 32780.
  - `ex4-svc nfs status` (also in `ex4-svc status`): `nfs: setting on|off, up|down, N threads, N export(s)`.
  The web interface's `service nfs on|off` runs these on this image (and never the stock init script). **For a build:**
  `mkpersist.py` REPLACES `usr/libexec/ex4/ex4-apply` and `usr/share/rpcd/ucode/ex4.uc` in the bundle overlay with
  `../webui/backend/libexec/ex4-apply` and `../webui/backend/ex4.uc` (Nov 29 2026: each must sit in the base once, keeps its
  mode, is listed `REPLACED old -> new md5` in OVERLAY-DIFF.txt; checked by `tests/mkpersist-replace.py`), so an image built
  from this tree carries both halves. Run on the real EX4 Nov 29 2026 (RAM hot-copy; receipts in the top README): the verbs, the web
  switch, honest status and a live re-export all worked; the run found BusyBox `flock` has no `-w`, so ex4-svc takes its lock with
  `lock_wait` (a `flock -n` retry loop; this also fixes `stop`). Built into r5 and flashed on our unit the same evening (Nov 29 2026).
- The **install DTB** (`install.dtsi`): every flash partition read-only except `image` (mtd3). `mkpersist.py` proves the
  compiled DTB differs from the trial DTB by exactly that one line.
- The UPS watcher is in the image and off (`files/etc/ups-watch/ups-watch.conf.example`).
- **smartd alerts (r5).** smartd 7.5 never runs the `-M exec` program itself: it exports the `SMARTD_*` variables and runs
  `/etc/smartd_warning.sh` (its built-in default; `-w` would change it, the stock init script passes none), which then execs
  the `-M exec` program. OpenWrt ships that script only in `smartd-mail`, not in this image, so on persist-v1 every warning
  died with `sh: /etc/smartd_warning.sh: not found` and `smart-alert` never ran (seen on our unit Nov 27 2026). r5 ships a
  minimal POSIX `files/etc/smartd_warning.sh` (upstream's contract: recursion guard, exports `SMARTD_SUBJECT` +
  `SMARTD_FULLMESSAGE`, execs `$SMARTD_MAILER`; no mail, no plugins), so a warning lands as one line in
  `/tmp/ex4-alerts.log`, `/ex4data/var/alerts.log`, syslog and the black box. Nothing on the box sends it anywhere: a
  home machine can PULL that log over ssh (we do; no token or listener on the NAS).
- **The memory logger (r5).** `/usr/sbin/ex4-memlog`, every 10 min from cron (`uci-defaults/97_ex4_memlog` adds the line):
  one line of date, uptime, MemFree, MemAvailable, Cached, Shmem, Slab, SUnreclaim, AnonPages, VmallocUsed, md1's
  sync_action + sync_completed and ex4fan's `frames_in` (from `/tmp/ex4fan.status`). To `/ex4data/var/memlog` (128 KiB, one
  older generation `memlog.1`) only while ex4data is mounted read-write and the boot is NOT in safe mode, and to
  `/mnt/md1/alia/sys/memlog` (4 MiB, one generation) only while md1 is mounted read-write (change that path for your own
  box). Never part of the boot or of mark-good; one run at a time (`flock -n`).

## Building it

`mkpersist.py` takes a v9 bundle that has already booted on your unit (its kernel and its proven overlay, both pinned by md5)
and makes `kernel.bin` (that zImage + the install DTB) and `overlay.cpio` (the proven overlay, entry by entry, with the trial's
self-return taken out, `files/` added, and the web backend's two files taken from `../webui/backend`). Since r5 the walk of
`files/` leaves out every name matching `*.bak-*` or `__pycache__` (backup copies kept beside the files they back up; listed
`SKIPPED` in OVERLAY-DIFF.txt and said in build.log; `tests/mkpersist-skip.py`). Then `../build/build-mtd3.py build` makes `mtd3.ubi` (UBIFS format 4: a newer format
mounts read-only under WD's 3.2.40; `ex4boot` uncompressed, `ex4data` zlib; ubinize -p 128KiB -m 2048 -s 512 -O 2048) and
`build-mtd3.py check` re-reads every PEB and rebuilds every file from its nodes. The builders refuse to write outside
`~/ex4-build/finalize/` (make that folder; it is a self-imposed wall, not a requirement of the tools they call).

**The pins are ours, so as published this is a reference, not a recipe you can run unchanged.** `mkpersist.py` refuses any
base bundle, zImage or UPS-watcher source whose md5 is not the one we booted. That is on purpose: you build from YOUR booted
bundle, and you change the pins only after reading each gate. The UPS watcher's two source files (`ups_watch.sh` and its
OpenWrt init script, the `--ups DIR` input) are not in this repository yet.

## F5: FIXED IN THE TREE (r5, Nov 29 2026); persist-v1 on a box still has it

Was: in `files/usr/sbin/ex4-persist`, `T=$(read_tries)` also captured `read_tries`' own log line. On one failure path only
(the `ex4boot` volume does not mount read-only) `T` was not a number, the safe-mode test errored out
(`[: Illegal number: ex4-persist: ...`) and the boot went on as attempt 0. Now that log line goes to stderr (and the log),
and `cmd_boot` forces `T` to a number; the documented policy is unchanged (an unreadable tries counts as 0). Never hit on our
box. `tests/sim-r5.sh` F01-F04 (they fail on the old file).

## Tests (off the box, fake devices)

| File | What |
|---|---|
| `tests/sim-persist.sh` | ex4-persist, ex4-markgood, ex4-svc, the timeout shim and the uci-defaults against fake devices (`bash sim-persist.sh files WORK dash`) |
| `tests/sim-nfs-switch.sh` | `ex4-svc nfs on\|off\|status` and the boot's `nfs` setting against the same kind of fakes (`bash sim-nfs-switch.sh files WORK dash`; its own file because `strict-ubi-forms.sh` pins sim-persist.sh by md5) |
| `tests/sim-r5.sh` | r5's box-side changes: F5 (dash, device fakes), the smartd alert chain with the environment smartd 7.5 sets (smartd itself is not run), `ex4-memlog` + `97_ex4_memlog` (both shells: `bash sim-r5.sh files WORK dash\|busybox`; its own file for the same md5 pin) |
| `tests/mkpersist-skip.py` | mkpersist's walk of `files/` leaves backups + caches out, in v1's order |
| `tests/strict-ubi-forms.sh` + `tests/fakes/ubi-strict` | the same with STRICT fakes of mtd-utils' `ubiattach`/`ubidetach` (the real option strings). A fake that accepts any arguments let a real bug through once (see LESSONS) |

Comments in these files cite our internal design notes (FINALIZE-PLAN B2, C4 ...), which are not published.
