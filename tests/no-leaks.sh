#!/usr/bin/env bash
# Fails if a file in the repo looks like it holds private network or personal details:
# tailnet names and addresses, private (RFC 1918) addresses, home folders other than /home/lab,
# Windows/macOS user folders, or email addresses (other than GitHub noreply ones).
# Owner-specific words are checked separately with a list that is never committed.
set -u
cd "$(dirname "$0")/.."
mapfile -t files < <(git ls-files -co --exclude-standard | grep -vE '^tests/no-leaks(-test)?\.sh$')
patterns=(
  '[A-Za-z0-9-]+\.ts\.net'
  '\b100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3}\b'
  'fd7a:115c:a1e0'
  '\b10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\b'
  '\b172\.(1[6-9]|2[0-9]|3[01])\.[0-9]{1,3}\.[0-9]{1,3}\b'
  '\b192\.168\.[0-9]{1,3}\.[0-9]{1,3}\b'
  '/home/[A-Za-z0-9_.-]+'
  '/Users/[A-Za-z0-9_.-]+'
  'C:\\\\Users'
  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
)
found=0
for p in "${patterns[@]}"; do
  while IFS= read -r hit; do
    # grep -o prints FILE:LINE:MATCH, so these compare the match itself.
    case "$hit" in *:/home/lab|*noreply.github.com) continue ;; esac
    echo "$hit"; found=1
  done < <(grep -EnoH "$p" "${files[@]}" 2>/dev/null)
done
[ "$found" -eq 0 ] && echo "no leaks found in ${#files[@]} files"
exit "$found"
