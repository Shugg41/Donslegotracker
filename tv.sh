#!/bin/bash
# tv.sh: switch off the ad, tracking and promo apps on a TCL Google TV, from a Mac.
#
#   bash ~/tv-fix/tv.sh setup     download Google's official ADB tool (once)
#   bash ~/tv-fix/tv.sh connect   connect to the TV (asks for its IP address)
#   bash ~/tv-fix/tv.sh scan      list what's on the TV and copy it, to paste to Claude
#   bash ~/tv-fix/tv.sh apply     switch off the apps in the list (asks first)
#   bash ~/tv-fix/tv.sh undo      switch everything back on
#   bash ~/tv-fix/tv.sh check     after a TV software update: see if anything came back, fix it
#   bash ~/tv-fix/tv.sh finish    disconnect (then turn USB debugging off on the TV)
#
# Apps are DISABLED (pm disable-user), never uninstalled: `undo` brings every one back, and so
# does a factory reset. Everything lives in ~/tv-fix/. Nothing is sent anywhere except to the TV.
#
# Written for the bash an old Mac ships (3.2): no associative arrays, mapfile or ${x,,}.

set -u

REPO_RAW="https://raw.githubusercontent.com/Shugg41/Donslegotracker/main"   # GitHub redirects it if the repo is renamed
DIR="$HOME/tv-fix"
TOOLS="$DIR/platform-tools"
ADB="$TOOLS/adb"
SERIAL_FILE="$DIR/tv-address.txt"   # the TV's address on your home network; stays on this Mac
DISABLED_LOG="$DIR/disabled.txt"    # every app this script switched off, so `undo` is exact

# Extras set up by hand (see README, "Extras"); `check` puts them back after a TV update.
ADBLOCK_DNS="dns.adguard-dns.com"
PROJECTIVY="com.spocky.projengmenu"
AERIAL="com.neilturner.aerialviews"
AERIAL_DREAM="com.neilturner.aerialviews/.ui.screensaver.DreamActivity"

# Google's official downloads. Newest first; the older ones are for older macOS versions
# (r31.0.3 is the last Intel-only build and still has `adb pair`).
ADB_URLS="https://dl.google.com/android/repository/platform-tools-latest-darwin.zip
https://dl.google.com/android/repository/platform-tools_r33.0.3-darwin.zip
https://dl.google.com/android/repository/platform-tools_r31.0.3-darwin.zip"

# Never switched off, whatever a list says. Core Android (the TV may not boot without these; the
# same set CleanYourTV's tools refuse), plus the Google TV home screen, Google Play, the TV's
# inputs/HDMI, keyboard, remote, and the replacement launcher.
PROTECTED_RE='^(android|android\.ext\.(services|shared)|com\.(google\.)?android\.sdksandbox|com\.android\.location\.fused|com\.android\.systemui|com\.android\.shell|com\.android\.phone|com\.android\.settings|com\.android\.tv\.settings|com\.(google\.)?android\.(permissioncontroller|packageinstaller|ext\.services|ext\.shared|modulemetadata)|com\.google\.android\.overlay\.modules.*|com\.android\.providers\..*|com\.cltv\.mal|com\.mediatek\.(tis|tv\.service|tv\.agent)|com\.google\.android\.apps\.tv\.launcherx|com\.google\.android\.tvlauncher|com\.google\.android\.tungsten\.setupwraith|com\.google\.android\.gms|com\.google\.android\.gsf|com\.android\.vending|com\.google\.android\.webview|com\.google\.android\.tv\.remote\.service|com\.google\.android\.katniss|com\.tcl\.tv|com\.tcl\.tvinput|com\.tcl\.suspension|com\.tcl\.inputmethod.*|com\.google\.android\.inputmethod.*|com\.google\.android\.tvrecommendations|com\.spocky\.projengmenu)$'

# ---------- helpers ----------

say()  { printf '%s\n' "$*"; }
bold() { printf '\033[1m%s\033[0m\n' "$*"; }
ok()   { printf '\033[32m%s\033[0m\n' "$*"; }
warn() { printf '\033[33m%s\033[0m\n' "$*"; }
die()  { printf '\033[31m%s\033[0m\n' "$*" >&2; exit 1; }

need_adb() {
  [ -x "$ADB" ] || die "ADB isn't set up yet. Run this first:  bash ~/tv-fix/tv.sh setup"
}

SERIAL=""   # the TV's address, saved by `connect`; loaded by need_tv

tv() {  # run a shell command on the TV; strips the carriage returns adb adds
  "$ADB" -s "$SERIAL" shell "$@" 2>&1 | tr -d '\r'
}

state_of() {  # device / unauthorized / offline / (empty)
  "$ADB" -s "$1" get-state 2>&1 | tr -d '\r' | tail -n 1
}

need_tv() {
  need_adb
  # Not in a $( ) subshell, so die really stops the script.
  [ -s "$SERIAL_FILE" ] || die "Not connected yet. Run:  bash ~/tv-fix/tv.sh connect"
  SERIAL=$(head -n 1 "$SERIAL_FILE")
  local s="$SERIAL" st
  st=$(state_of "$s")
  if [ "$st" != "device" ]; then
    "$ADB" connect "$s" >/dev/null 2>&1
    sleep 1
    st=$(state_of "$s")
  fi
  case "$st" in
    device) return 0 ;;
    *unauthorized*) die "The TV hasn't allowed this Mac yet. Look at the TV, choose Allow, then run this again." ;;
    *) die "Can't reach the TV at $s. Is it on? If its address changed, run:  bash ~/tv-fix/tv.sh connect" ;;
  esac
}

valid_ip() {
  printf '%s' "$1" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
}

valid_pkg() {
  printf '%s' "$1" | grep -Eq '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$'
}

is_protected() {
  printf '%s' "$1" | grep -Eq "$PROTECTED_RE"
}

# Package names from a list file: drop comments and blank lines, first word only.
read_list() {
  sed 's/#.*//' "$1" | awk 'NF { print $1 }'
}

# ---------- commands ----------

cmd_setup() {
  mkdir -p "$DIR" || die "Couldn't create $DIR"
  bold "Setting up ADB (Google's official Android Debug Bridge) in $DIR"
  say "macOS version: $(sw_vers -productVersion 2>/dev/null || echo unknown)"

  if [ -x "$ADB" ] && "$ADB" version >/dev/null 2>&1; then
    ok "ADB is already set up: $("$ADB" version | head -n 1)"
    return 0
  fi

  local url zip worked=""
  zip="$DIR/platform-tools.zip"
  for url in $ADB_URLS; do
    say ""
    say "Downloading $(basename "$url") ..."
    rm -rf "$TOOLS" "$zip"
    if ! curl -fL --progress-bar -o "$zip" "$url"; then
      warn "That download didn't work, trying the next one."
      continue
    fi
    if ! unzip -q -o "$zip" -d "$DIR"; then
      warn "Couldn't unpack it, trying the next one."
      continue
    fi
    rm -f "$zip"
    if "$ADB" version >/dev/null 2>&1; then
      worked="$url"
      break
    fi
    warn "This version doesn't run on this Mac's macOS, trying an older one."
  done

  [ -n "$worked" ] || die "Couldn't get a version of ADB that runs on this Mac. Copy everything above and paste it to Claude."
  ok "Done: $("$ADB" version | head -n 1)"
  # Keep a copy of this script next to ADB, so the same commands work from anywhere.
  if [ ! -f "$DIR/tv.sh" ]; then
    curl -fsSL -o "$DIR/tv.sh" "$REPO_RAW/tv.sh" || true
  fi
  say ""
  say "Next:  bash ~/tv-fix/tv.sh connect"
}

cmd_connect() {
  need_adb
  mkdir -p "$DIR"
  say "On the TV: Settings > Network & Internet > (your Wi-Fi) shows the IP address."
  say "It looks like 192.168.1.23"
  local ip st
  printf 'TV IP address: '
  read -r ip
  ip=$(printf '%s' "$ip" | tr -d ' ')
  valid_ip "$ip" || die "\"$ip\" doesn't look like an IP address (four numbers with dots)."

  "$ADB" start-server >/dev/null 2>&1
  say "Connecting to $ip ..."
  local out
  out=$("$ADB" connect "$ip:5555" 2>&1 | tr -d '\r')
  say "$out"
  sleep 2
  st=$(state_of "$ip:5555")

  # First time: the TV shows "Allow USB debugging?" and adb reports unauthorized or
  # "failed to authenticate" until someone presses Allow. Wait for that, then try again.
  if printf '%s %s' "$st" "$out" | grep -Eq 'unauthorized|failed to authenticate'; then
    bold "Look at the TV now: it asks \"Allow USB debugging?\""
    say "Tick \"Always allow from this computer\", choose Allow, then press Return here."
    read -r _
    "$ADB" connect "$ip:5555" >/dev/null 2>&1
    sleep 2
    st=$(state_of "$ip:5555")
  fi

  if [ "$st" = "device" ]; then
    printf '%s\n' "$ip:5555" > "$SERIAL_FILE"
    ok "Connected to the TV."
    say "Next:  bash ~/tv-fix/tv.sh scan"
    return 0
  fi

  # Some Google TVs only open ADB through "Wireless debugging" with a pairing code.
  warn "The quick way didn't connect. Let's try pairing with a code instead."
  say ""
  say "On the TV: Settings > System > Developer options > Wireless debugging (turn it on)."
  say "Then choose \"Pair device with pairing code\". The TV shows a 6-digit code"
  say "and an address with a port, like 192.168.1.23:37215."
  local pairport code connport
  printf 'The port number shown under the pairing code (after the colon): '
  read -r pairport
  printf 'The 6-digit code: '
  read -r code
  pairport=$(printf '%s' "$pairport" | tr -cd '0-9')
  code=$(printf '%s' "$code" | tr -cd '0-9')
  [ -n "$pairport" ] && [ -n "$code" ] || die "Need both the port and the code. Run connect again."
  "$ADB" pair "$ip:$pairport" "$code" 2>&1 | tr -d '\r'

  say ""
  say "Now go back one screen on the TV. Wireless debugging shows \"IP address & Port\","
  say "with a DIFFERENT port than the pairing one."
  printf 'That port number: '
  read -r connport
  connport=$(printf '%s' "$connport" | tr -cd '0-9')
  [ -n "$connport" ] || die "Need the port. Run connect again."
  "$ADB" connect "$ip:$connport" 2>&1 | tr -d '\r'
  sleep 2
  st=$(state_of "$ip:$connport")
  if [ "$st" = "device" ]; then
    printf '%s\n' "$ip:$connport" > "$SERIAL_FILE"
    ok "Connected to the TV."
    say "Next:  bash ~/tv-fix/tv.sh scan"
    return 0
  fi
  die "Still couldn't connect (state: ${st:-none}). Copy everything above and paste it to Claude."
}

cmd_scan() {
  need_tv
  local stamp out
  stamp=$(date +%Y%m%d-%H%M%S)
  out="$DIR/scan-$stamp.txt"
  say "Reading the TV's app list ..."
  {
    echo "=== tv.sh scan $stamp ==="
    echo "model: $(tv getprop ro.product.model)"
    echo "device: $(tv getprop ro.product.device)"
    echo "android: $(tv getprop ro.build.version.release)"
    echo "firmware: $(tv getprop ro.build.display.id)"
    echo "home: $(tv cmd package resolve-activity --brief -a android.intent.action.MAIN -c android.intent.category.HOME | tail -n 1)"
    echo "=== already disabled ==="
    tv pm list packages -d | sed 's/^package://' | sort
    echo "=== all packages ==="
    tv pm list packages | sed 's/^package://' | sort
    echo "=== end ==="
  } > "$out"

  # A full backup of the enabled/disabled state, before anything changes.
  [ -f "$DIR/backup-original.txt" ] || cp "$out" "$DIR/backup-original.txt"

  local n
  n=$(sed -n '/=== all packages ===/,/=== end ===/p' "$out" | grep -c '\.')
  if [ "$n" -lt 20 ]; then
    cat "$out"
    die "That list looks too short ($n apps). Copy everything above and paste it to Claude."
  fi
  if command -v pbcopy >/dev/null 2>&1; then
    pbcopy < "$out"
    ok "Found $n apps. The list is COPIED: go to the Claude chat and paste it (Command-V)."
  else
    cat "$out"
    ok "Found $n apps. Copy the text above and paste it to Claude."
  fi
  say "(Also saved in $out)"
}

cmd_apply() {
  need_tv
  local list="${1:-}" tmp pkgs disabled_now p todo="" refused="" missing="" already=""
  if [ -z "$list" ]; then
    list="$DIR/tcl-google-tv.txt"
    say "Downloading the latest list ..."
    curl -fsSL -o "$list.new" "$REPO_RAW/packages/tcl-google-tv.txt" || die "Couldn't download the list. Check the Mac's internet."
    mv "$list.new" "$list"
  fi
  [ -f "$list" ] || die "List not found: $list"

  pkgs=$(read_list "$list")
  [ -n "$pkgs" ] || die "The list is empty: $list"
  for p in $pkgs; do
    valid_pkg "$p" || die "The list has a line that isn't an app name: \"$p\". Nothing was changed."
  done

  tmp="$DIR/.state"
  tv pm list packages | sed 's/^package://' | sort > "$tmp.all"
  tv pm list packages -d | sed 's/^package://' | sort > "$tmp.dis"

  for p in $pkgs; do
    if is_protected "$p"; then refused="$refused $p"
    elif ! grep -qx "$p" "$tmp.all"; then missing="$missing $p"
    elif grep -qx "$p" "$tmp.dis"; then already="$already $p"
    else todo="$todo $p"
    fi
  done

  [ -z "$refused" ] || warn "Protected, will NOT be touched:$refused"
  [ -z "$already" ] || say "Already off:$already"
  # shellcheck disable=SC2086  # word-splitting the space-separated names is intended
  [ -n "$missing" ] && say "Not on this TV (skipped): $(printf '%s\n' $missing | wc -l | tr -d ' ') apps"

  if [ -z "$todo" ]; then
    ok "Nothing to do: everything on the list is already off."
    rm -f "$tmp.all" "$tmp.dis"
    return 0
  fi

  say ""
  bold "These apps will be switched off (undo any time with: bash ~/tv-fix/tv.sh undo):"
  for p in $todo; do say "  $p"; done
  say ""
  printf 'Type yes to go ahead: '
  local answer
  read -r answer
  [ "$answer" = "yes" ] || { say "OK, nothing changed."; rm -f "$tmp.all" "$tmp.dis"; return 0; }

  local done_n=0 fail=""
  for p in $todo; do
    if tv pm disable-user --user 0 "$p" | grep -q 'disabled-user'; then
      printf '%s\n' "$p" >> "$DISABLED_LOG"
      ok "  off: $p"
      done_n=$((done_n + 1))
    else
      fail="$fail $p"
      warn "  the TV refused: $p"
    fi
  done

  # Check: anything the TV claims it disabled but is still on?
  tv pm list packages -d | sed 's/^package://' | sort > "$tmp.dis"
  disabled_now=""
  for p in $todo; do
    grep -qx "$p" "$tmp.dis" || disabled_now="$disabled_now $p"
  done
  rm -f "$tmp.all" "$tmp.dis"

  say ""
  ok "Switched off $done_n apps."
  [ -z "$fail" ] || warn "The TV refused:$fail (that's fine, they're just left on)"
  [ -z "$disabled_now" ] || warn "Still showing as on:$disabled_now"
  say ""
  say "Now: turn the TV off and on again (hold the remote's power button until it restarts),"
  say "then check that HDMI inputs, your streaming apps and casting all work."
  say "If anything's wrong:  bash ~/tv-fix/tv.sh undo"
  say "When you're happy:    bash ~/tv-fix/tv.sh finish"
}

cmd_undo() {
  need_tv
  [ -s "$DISABLED_LOG" ] || die "Nothing to undo: this Mac hasn't switched anything off (no $DISABLED_LOG)."
  local p n=0
  bold "Switching back on everything tv.sh switched off ..."
  # shellcheck disable=SC2013  # one package name per line, no spaces
  for p in $(sort -u "$DISABLED_LOG"); do
    valid_pkg "$p" || continue
    if tv pm enable --user 0 "$p" | grep -q 'enabled'; then
      ok "  on: $p"
      n=$((n + 1))
    else
      warn "  couldn't switch on: $p"
    fi
  done
  mv "$DISABLED_LOG" "$DIR/undone-$(date +%Y%m%d-%H%M%S).txt"
  ok "Switched $n apps back on. Restart the TV to finish."
}

cmd_finish() {
  need_adb
  "$ADB" disconnect >/dev/null 2>&1
  "$ADB" kill-server >/dev/null 2>&1
  ok "Disconnected."
  say ""
  bold "Last step, on the TV:"
  say "Settings > System > Developer options: turn OFF \"USB debugging\""
  say "(and \"Wireless debugging\", if it's there). That closes the door ADB used."
  say "Your changes stay; to undo later, turn it back on and run connect, then undo."
}

ask_yes() {  # true only if the person types yes
  local a
  printf '%s Type yes or no: ' "$1"
  read -r a
  [ "$a" = "yes" ]
}

installed() {
  tv pm list packages "$1" | sed 's/^package://' | grep -qx "$1"
}

app_name() {
  case "$1" in
    "$PROJECTIVY") echo "Projectivy Launcher" ;;
    "$AERIAL") echo "Aerial Views" ;;
    *) echo "$1" ;;
  esac
}

# TCL's TclAppBoot stops apps starting themselves (at boot, or as a screensaver) unless they hold
# an app-op. Android 12/13 call it APP_AUTO_START; Android 14 renamed it AUTO_START and also checks
# ASSOC_START (CleanYourTV, docs/TROUBLESHOOTING.md). A TV update can reset these.
OPS=""
autostart_ok() {
  local op
  for op in $OPS; do
    tv appops get "$1" "$op" | grep -q "$op: allow" || return 1
  done
}

allow_autostart() {
  local op
  for op in $OPS; do
    tv appops set "$1" "$op" allow >/dev/null
  done
  tv appops write-settings >/dev/null   # app-ops are saved lazily; without this a restart drops them
}

cmd_check() {
  need_tv
  local p back="" n fw_now fw_then android dns_mode dns_host saver issues=0
  bold "Checking the TV ..."
  say ""

  # 1. Has the TV's software changed since the first scan?
  fw_now=$(tv getprop ro.build.display.id)
  fw_then=""
  [ -f "$DIR/backup-original.txt" ] && fw_then=$(sed -n 's/^firmware: //p' "$DIR/backup-original.txt" | head -n 1)
  if [ -n "$fw_then" ] && [ "$fw_now" != "$fw_then" ]; then
    warn "The TV's software was updated: $fw_then  ->  $fw_now"
    say "  After checking below, also run:  bash ~/tv-fix/tv.sh apply   (catches new TCL apps)"
  else
    ok "TV software: $fw_now"
  fi

  android=$(tv getprop ro.build.version.release | cut -d. -f1)
  case "$android" in
    1[4-9]|[2-9][0-9]) OPS="AUTO_START ASSOC_START" ;;
    *) OPS="APP_AUTO_START" ;;
  esac

  # 2. Apps this Mac switched off: has the TV switched any back on?
  if [ -s "$DISABLED_LOG" ]; then
    tv pm list packages | sed 's/^package://' | sort > "$DIR/.check.all"
    tv pm list packages -d | sed 's/^package://' | sort > "$DIR/.check.dis"
    n=0
    # shellcheck disable=SC2013  # one package name per line, no spaces
    for p in $(sort -u "$DISABLED_LOG"); do
      valid_pkg "$p" || continue
      grep -qx "$p" "$DIR/.check.all" || continue   # the update removed it: nothing to do
      n=$((n + 1))
      grep -qx "$p" "$DIR/.check.dis" || back="$back $p"
    done
    rm -f "$DIR/.check.all" "$DIR/.check.dis"
    if [ -z "$back" ]; then
      ok "Switched-off apps: all $n still off"
    else
      issues=$((issues + 1))
      warn "These apps were switched back on:"
      for p in $back; do say "  $p"; done
      if ask_yes "Switch them off again?"; then
        for p in $back; do
          if tv pm disable-user --user 0 "$p" | grep -q 'disabled-user'; then ok "  off: $p"
          else warn "  the TV refused: $p"; fi
        done
      fi
    fi
  else
    say "Switched-off apps: none yet from this Mac (run apply first)"
  fi

  # 3. Projectivy and Aerial Views: still allowed to start by themselves?
  for p in "$PROJECTIVY" "$AERIAL"; do
    installed "$p" || continue
    if autostart_ok "$p"; then
      ok "$(app_name "$p"): allowed to start by itself"
    else
      issues=$((issues + 1))
      warn "$(app_name "$p") is blocked from starting by itself again (TCL's startup blocker)."
      if ask_yes "Allow it again?"; then
        allow_autostart "$p"
        if autostart_ok "$p"; then ok "  fixed"; else warn "  still blocked: copy this window and paste it to Claude"; fi
      fi
    fi
  done

  # 4. Projectivy's Home-button switch (Accessibility). Only the TV's own menu should turn it on.
  if installed "$PROJECTIVY"; then
    if tv settings get secure enabled_accessibility_services | grep -q "$PROJECTIVY"; then
      ok "Projectivy's Home button switch: on"
    else
      issues=$((issues + 1))
      warn "Projectivy's Home button switch is off."
      say "  On the TV: Settings > Accessibility > Projectivy Launcher > Enable (choose Allow)."
    fi
  fi

  # 5. Ad-blocking DNS
  dns_mode=$(tv settings get global private_dns_mode)
  dns_host=$(tv settings get global private_dns_specifier)
  if [ "$dns_mode" = "hostname" ] && [ "$dns_host" = "$ADBLOCK_DNS" ]; then
    ok "Ad-blocking DNS: on"
  else
    issues=$((issues + 1))
    warn "Ad-blocking DNS is off."
    if ask_yes "Turn it back on?"; then
      tv settings put global private_dns_mode hostname >/dev/null
      tv settings put global private_dns_specifier "$ADBLOCK_DNS" >/dev/null
      ok "  on"
    fi
  fi

  # 6. Aerial Views as the screensaver
  if installed "$AERIAL"; then
    saver=$(tv settings get secure screensaver_components)
    if [ "$saver" = "$AERIAL_DREAM" ]; then
      ok "Screensaver: Aerial Views"
    else
      issues=$((issues + 1))
      warn "The screensaver is no longer Aerial Views."
      if ask_yes "Set it back?"; then
        tv settings put secure screensaver_components "$AERIAL_DREAM" >/dev/null
        ok "  set"
      fi
    fi
  fi

  say ""
  if [ "$issues" -eq 0 ]; then
    ok "All good: nothing came back."
  else
    say "Done. Restart the TV, then check that Projectivy comes up."
  fi
  say "When you're finished:  bash ~/tv-fix/tv.sh finish"
}

usage() {
  sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
}

case "${1:-}" in
  setup)   cmd_setup ;;
  connect) cmd_connect ;;
  scan)    cmd_scan ;;
  apply)   shift; cmd_apply "${1:-}" ;;
  undo)    cmd_undo ;;
  check)   cmd_check ;;
  finish)  cmd_finish ;;
  *)       usage ;;
esac
