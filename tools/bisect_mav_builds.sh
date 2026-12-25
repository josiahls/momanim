#!/usr/bin/env bash
# Triage Mojo compiler crashes vs MAV imports. Run from repo root:
#   pixi run -e use-openh264 bash tools/bisect_mav_builds.sh
set -uo pipefail

classify() {
    local out="$1"
    local code="$2"
    if grep -qE "Please submit a bug report|Segmentation fault" <<<"$out"; then
        echo "COMPILER_CRASH"
    elif grep -q "error:" <<<"$out"; then
        echo "COMPILE_ERROR"
    elif [[ "$code" -eq 0 ]]; then
        echo "OK"
    else
        echo "FAIL(exit=$code)"
    fi
}

for f in tests/test_io_backends/test_mav_probe_*.mojo \
    tests/test_io_backends/test_mav_bare_*.mojo \
    tests/test_io_backends/test_mav_split_*.mojo \
    tests/test_io_backends/test_mav.mojo; do
    [[ -f "$f" ]] || continue
    echo "==== $f ===="
    out=$(mojo build "$MOJO_COMPILE_FLAGS" "$f" -o "/tmp/$(basename "${f%.mojo}")" 2>&1) || true
  code=$?
    echo "$(classify "$out" "$code")"
    if grep -q "error:" <<<"$out"; then
        grep "error:" <<<"$out" | head -3
    fi
done