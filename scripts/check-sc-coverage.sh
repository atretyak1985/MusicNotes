#!/bin/bash
# Checks that every success criterion SC-1…SC-28 of plan 001 is covered either
# by a test tagged `SC<n>_` in Tests/CoreTests/*.swift or by a step marked
# `(SC-<n>` in the plan's quickstart.md. Run from the repository root.
set -euo pipefail

TESTS_DIR="Tests/CoreTests"
QUICKSTART="specs/001-compositions-and-player/quickstart.md"
FIRST=1
LAST=28

missing=()
for n in $(seq "$FIRST" "$LAST"); do
  # `SC<n>_` cannot collide with a longer number: SC1_ never matches SC11_.
  if grep -q "SC${n}_" "$TESTS_DIR"/*.swift; then
    continue
  fi
  # The trailing non-digit keeps (SC-2 from matching (SC-22.
  if grep -qE "\(SC-${n}([^0-9]|$)" "$QUICKSTART"; then
    continue
  fi
  missing+=("SC-${n}")
done

if [ "${#missing[@]}" -gt 0 ]; then
  for sc in "${missing[@]}"; do
    echo "missing: ${sc}"
  done
  exit 1
fi

echo "All SC-${FIRST}…SC-${LAST} covered."
