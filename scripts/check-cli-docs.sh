#!/usr/bin/env bash
# Checks that notchctl's help text and the Markdown docs agree with the
# commands the CLI dispatches in Sources/NotchCLI/NotchCLI.swift:
#   1. `notchctl help` mentions every command and lists no command that the
#      CLI no longer handles.
#   2. Code in the docs (fenced blocks and inline code) names only commands
#      that exist, whether written as `notchctl <command>` or as a bare
#      install-*/remove-* command.
# Dated audit records under docs/security-audit-* are history and are skipped.
set -euo pipefail
cd "$(dirname "$0")/.."

cli=Sources/NotchCLI/NotchCLI.swift
status=0
fail() {
  echo "check-cli-docs: $*" >&2
  status=1
}

# String labels of the cases in `switch command` inside run(arguments:),
# without option aliases such as --help.
commands=$(awk '
  /switch command \{/ { inside = 1; next }
  inside && /^    \}/ { exit }
  inside && /^    case "/ {
    line = $0
    while (match(line, /"[^"]+"/)) {
      print substr(line, RSTART + 1, RLENGTH - 2)
      line = substr(line, RSTART + RLENGTH)
    }
  }
' "$cli" | grep -v '^-' | sort -u)

if [ -z "$commands" ]; then
  echo "check-cli-docs: found no commands in $cli; update this script's parser." >&2
  exit 1
fi

# The text between the first two triple quotes of printHelp().
help=$(awk '
  /static func printHelp\(\)/ { found = 1 }
  found && /"""/ { quotes++; if (quotes == 2) exit; next }
  found && quotes == 1
' "$cli")

if [ -z "$help" ]; then
  echo "check-cli-docs: found no help text in $cli; update this script's parser." >&2
  exit 1
fi

for command in $commands; do
  [ "$command" = help ] && continue
  if ! grep -qwF -e "$command" <<<"$help"; then
    fail "notchctl help does not mention '$command'; add it to printHelp() in $cli."
  fi
done

docs=$(git ls-files -- '*.md' ':(exclude)docs/security-audit-*')

# Prints "file:line command" for each command named in code.
references=$(awk '
  function scan(text,   name) {
    while (match(text, /notchctl[[:space:]]+[a-z][a-z-]*/)) {
      name = substr(text, RSTART, RLENGTH)
      sub(/^notchctl[[:space:]]+/, "", name)
      print FILENAME ":" FNR " " name
      text = substr(text, RSTART + RLENGTH)
    }
  }
  function scan_bare(text,   name) {
    while (match(text, /(install|remove)-[a-z][a-z-]*/)) {
      name = substr(text, RSTART, RLENGTH)
      print FILENAME ":" FNR " " name
      text = substr(text, RSTART + RLENGTH)
    }
  }
  FNR == 1 { fence = 0 }
  /^[[:space:]]*```/ { fence = !fence; next }
  fence { scan($0); scan_bare($0); next }
  {
    line = $0
    while (match(line, /`[^`]+`/)) {
      # scan() calls match() too, which resets RSTART and RLENGTH.
      span = substr(line, RSTART + 1, RLENGTH - 2)
      line = substr(line, RSTART + RLENGTH)
      scan(span)
      scan_bare(span)
    }
  }
' $docs | sort -u)

while read -r name; do
  [ -z "$name" ] && continue
  if ! grep -qxF -e "$name" <<<"$commands"; then
    fail "notchctl help lists '$name', which $cli does not handle."
  fi
done <<<"$(grep -oE 'notchctl[[:space:]]+[a-z][a-z-]*' <<<"$help" | awk '{ print $2 }' | sort -u)"

while read -r location name; do
  [ -z "$location" ] && continue
  if ! grep -qxF -e "$name" <<<"$commands"; then
    fail "$location names 'notchctl $name', which $cli does not handle."
  fi
done <<<"$references"

if [ "$status" -eq 0 ]; then
  echo "check-cli-docs: $(wc -w <<<"$commands" | tr -d ' ') commands, help and docs agree."
fi
exit "$status"
