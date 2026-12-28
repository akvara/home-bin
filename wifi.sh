#!/bin/bash
# Measures Wi-Fi and internet speed on macOS and saves everything to one text file.
# Usage: bash wifi_measure.sh [target file]

set +o noclobber  # allow > to overwrite files even if the shell is set to refuse

f="${1:-$HOME/Downloads/wifi_measure.txt}"

# Expected seconds per step (only used to draw the bar and the time left)
T_SPEED=20 T_WIFI=6 T_SSID=1 T_ARP=5 T_ROUTE=1 T_NETTOP=12
TOTAL=$((3 * T_SPEED + T_WIFI + T_SSID + T_ARP + T_ROUTE + T_NETTOP))
DONE=0
FAILED=0
SPIN=""

# Results go to a temporary file that replaces the target only at the end
tmp=$(mktemp "$f.XXXXXX") || exit 1
work=$(mktemp -d "${TMPDIR:-/tmp}/wifi_measure.XXXXXX") || { rm -f "$tmp"; exit 1; }

if [ -t 1 ]; then
  TTY=1
  B=$'\033[1m' D=$'\033[2m' G=$'\033[32m' R=$'\033[31m' C=$'\033[36m' N=$'\033[0m'
  CLR=$'\r\033[K'
  printf '\033[?25l'
else
  TTY="" B="" D="" G="" R="" C="" N="" CLR=""
fi

stop_spinner() {
  [ -n "$SPIN" ] || return 0
  kill "$SPIN" 2>/dev/null
  wait "$SPIN" 2>/dev/null
  SPIN=""
}

cleanup() {
  stop_spinner
  [ -n "$TTY" ] && printf '\033[?25h'
  rm -rf "$work"
  rm -f "$tmp"
}
trap cleanup EXIT
trap 'stop_spinner; printf "%s%sStopped. %s was not changed.%s\n" "$CLR" "$R" "$f" "$N"; exit 130' INT TERM

mmss() { printf '%d:%02d' $(($1 / 60)) $(($1 % 60)); }

# animate <label> <expected seconds>: redraws the live line until killed
animate() {
  trap - EXIT INT TERM
  local label="$1" est="$2" start=$SECONDS frames i=0 t pos pct width=24 fill bar k left
  frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  while :; do
    t=$((SECONDS - start))
    # A step that runs longer than expected waits at 95% of its share
    pos=$((t * 100))
    [ "$pos" -gt $((est * 95)) ] && pos=$((est * 95))
    pos=$((DONE * 100 + pos))
    pct=$((pos / TOTAL))
    fill=$((pct * width / 100))
    left=$((TOTAL - pos / 100))
    bar="$C"
    for ((k = 0; k < width; k++)); do
      [ "$k" -eq "$fill" ] && bar="$bar$D"
      if [ "$k" -lt "$fill" ]; then bar="${bar}█"; else bar="${bar}░"; fi
    done
    printf '%s %s%s%s %s%s %s%3d%%%s  %s  %s~%s left%s' "$CLR" \
      "$C" "${frames[i % 10]}" "$N" "$bar" "$N" "$B" "$pct" "$N" \
      "$label" "$D" "$(mmss "$left")" "$N"
    i=$((i + 1))
    sleep 0.1
  done
}

# Mbps from networkQuality's JSON, empty if it is not there
mbps() {
  local bits
  bits=$(sed -n "s/.*\"$1\"[^0-9]*\([0-9][0-9]*\).*/\1/p" "$work/out" | head -n 1)
  [ -n "$bits" ] && echo $((bits / 1000000))
}

# step <label> <expected seconds> <command...>: runs it and adds its output to the file
step() {
  local label="$1" est="$2" start=$SECONDS rc note="" down up
  shift 2
  if [ -n "$TTY" ]; then animate "$label" "$est" & SPIN=$!; fi
  "$@" > "$work/out" 2> "$work/err"
  rc=$?
  stop_spinner
  cat "$work/out" >> "$tmp"
  DONE=$((DONE + est))

  if [ "$rc" -eq 0 ]; then
    down=$(mbps dl_throughput)
    up=$(mbps ul_throughput)
    [ -n "$down" ] && [ -n "$up" ] && note="↓ $down  ↑ $up Mbps"
    printf '%s %s✓%s %-18s %s%5s%s  %s\n' "$CLR" "$G" "$N" "$label" \
      "$D" "$(mmss $((SECONDS - start)))" "$N" "$note"
  else
    FAILED=$((FAILED + 1))
    note=$(head -n 1 "$work/err")
    printf '%s %s✗%s %-18s %s%5s%s  %s\n' "$CLR" "$R" "$N" "$label" \
      "$D" "$(mmss $((SECONDS - start)))" "$N" "${note:-exit code $rc}"
  fi
}

section() { echo "=== $1 ===" >> "$tmp"; }
default_route() { netstat -rn | grep default; }

printf '\n %sWi-Fi check%s  %sabout %s%s\n\n' "$B" "$N" "$D" "$(mmss "$TOTAL")" "$N"
SECONDS=0

section SPEED
for n in 1 2 3; do
  step "Speed test $n/3" "$T_SPEED" networkQuality -c
  echo >> "$tmp"
done
section WIFI
step "Wi-Fi details" "$T_WIFI" system_profiler SPAirPortDataType
section SSID
step "Network name" "$T_SSID" ipconfig getsummary en0
section ARP
step "Devices nearby" "$T_ARP" arp -a
step "Default route" "$T_ROUTE" default_route
section NETTOP
step "Traffic by app" "$T_NETTOP" nettop -P -L 2 -s 10 -x

# -f replaces an existing file without asking
mv -f "$tmp" "$f" || exit 1

printf '\n %sDone%s in %s: %s\n' "$B$G" "$N" "$(mmss "$SECONDS")" "$f"
[ "$FAILED" -gt 0 ] && printf ' %s%d step(s) failed, see ✗ above.%s\n' "$R" "$FAILED" "$N"
exit 0
