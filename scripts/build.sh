#!/usr/bin/env bash
# Build one or both Venu 4 variants. GARMIN_KEY must name a local DER file.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GARMIN_KEY:?Set GARMIN_KEY to the path to a private Connect IQ developer key outside this checkout}"
command -v monkeyc >/dev/null || { echo 'Put the Connect IQ SDK bin directory on PATH.' >&2; exit 1; }
mkdir -p bin
app="$(sed -n 's|.*<string id="AppName">\(.*\)</string>.*|\1|p' resources/strings.xml)"
common=(-f monkey.jungle -y "$GARMIN_KEY" -l 3 -w)
mode="${1:-release}"
size="${2:-both}"
case "$size" in
  both) sizes=(41 45) ;;
  41|45) sizes=("$size") ;;
  *) echo 'Use 41, 45 or both.' >&2; exit 2 ;;
esac
if [[ $mode == package ]]; then
  exec monkeyc "${common[@]}" -r -O 2z -e -o "bin/$app.iq"
fi
for mm in "${sizes[@]}"; do
  id="venu4${mm}mm"
  output="bin/$app-${mm}mm.prg"
  case "$mode" in
    release) options=(-r -O 2z) ;;
    run) options=(-O 1); output="bin/debug-$id.prg" ;;
    test|compile-tests) options=(-t); output="bin/tests-$id.prg" ;;
    *) echo 'Use release, run, test, compile-tests or package.' >&2; exit 2 ;;
  esac
  monkeyc "${common[@]}" -d "$id" "${options[@]}" -o "$output"
  if [[ $mode == run ]]; then
    monkeydo "$output" "$id"
  elif [[ $mode == test ]]; then
    # On macOS monkeydo can report status 1 even after a complete pass.
    log="bin/$id.tests.log"
    monkeydo "$output" "$id" -t >"$log" 2>&1 || true
    cat "$log"
    grep -Eq '^PASSED \(passed=[1-9][0-9]*, failed=0, errors=0\)' "$log"
  fi
done
