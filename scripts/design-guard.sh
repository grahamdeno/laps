#!/usr/bin/env bash
# Fails when a view writes its own font, colour or corner size instead of the design system's names
# (docs/design-system.md). Theme.swift is where the names are defined, so it is skipped.
set -u
dir="${1:-RecapLaps}"
fail=0
check() {
  local what="$1" pattern="$2"
  local hits
  hits=$(grep -rnE "$pattern" "$dir" --include='*.swift' | grep -v '/Theme.swift:' || true)
  if [ -n "$hits" ]; then echo "FAIL: $what"; echo "$hits"; fail=1; fi
}
check "system font (use a Theme font)" '\.font\(\.(largeTitle|title|title2|title3|headline|subheadline|body|callout|footnote|caption|caption2|system)'
check "font made outside Theme" 'Font\.custom\(|Font\.system\('
check "corner size written as a number (use Theme.Radius)" 'cornerRadius: [0-9]'
check "system colour (use a Theme colour)" '\.foregroundStyle\(\.(secondary|primary|white|black|red|blue|green|orange|gray)\)|Color\.(white|black|gray|red|blue|green|orange|yellow|purple)\b|Color\(red:'
if [ "$fail" -eq 0 ]; then echo "Design guard passed."; fi
exit $fail
