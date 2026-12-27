#!/usr/bin/env bash
# Build the standalone map and the workout field from the same map reader.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${GARMIN_KEY:?Provide a private Connect IQ developer key outside this checkout}"
command -v monkeyc >/dev/null || { echo 'Add the Connect IQ SDK bin directory to PATH.' >&2; exit 1; }
mkdir -p bin
mode="${1:-release}"
case "${2:-both}" in
  both) sizes=(41 45) ;;
  41|45) sizes=("$2") ;;
  *) echo 'Use 41, 45 or both.' >&2; exit 2 ;;
esac
case "${3:-both}" in
  both) targets=(Wayloom WayloomWorkout) ;;
  app) targets=(Wayloom) ;;
  field) targets=(WayloomWorkout) ;;
  *) echo 'Use app, field or both.' >&2; exit 2 ;;
esac
for app in "${targets[@]}"; do
  config=monkey.jungle
  if [[ $app == WayloomWorkout ]]; then
    config=field.jungle
  elif [[ $mode == test || $mode == compile-tests ]]; then
    config=test.jungle
  fi
  common=(-f "$config" -y "$GARMIN_KEY" -l 3 -w)
  if [[ $mode == package ]]; then
    monkeyc "${common[@]}" -r -O 2z -e -o "bin/$app.iq"
    continue
  fi
  for mm in "${sizes[@]}"; do
    id="venu4${mm}mm"
    filename="$app-${mm}mm.prg"
    case "$mode" in
      release) flags=(-r -O 2z); output="bin/$filename" ;;
      run) flags=(-O 1); output="bin/debug-$filename" ;;
      test|compile-tests) flags=(-t); output="bin/tests-$app-$id.prg" ;;
      *) echo 'Use release, run, test, compile-tests or package.' >&2; exit 2 ;;
    esac
    monkeyc "${common[@]}" -d "$id" "${flags[@]}" -o "$output"
    if [[ $mode == run ]]; then
      monkeydo "$output" "$id"
    elif [[ $mode == test ]]; then
      log="bin/$app-$id.tests.log"
      monkeydo "$output" "$id" -t >"$log" 2>&1 || true
      cat "$log"
      grep -Eq '^PASSED \(passed=[1-9][0-9]*, failed=0, errors=0\)' "$log"
    fi
  done
done
