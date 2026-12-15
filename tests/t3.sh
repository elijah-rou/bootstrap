#!/usr/bin/env bash
# The T3 CLI belongs to the user and can outlive this checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export HOME="$work/new home" PATH="$work/bin:$PATH" TMPDIR="$work/tmp"
export BOOTSTRAP_ROOT="$work/bootstrap" T3CODE_HOME="$work/desktop" T3CODE_VERSION=old
mkdir -p "$work/bin" "$TMPDIR" "$HOME/.local/bin"

cat >"$work/bin/curl" <<'SH'
#!/bin/bash
set -eu
while [[ "$1" != --output ]]; do shift; done
printf 'touch "$HOME/bad-installer"\n' >"$2"
SH
chmod +x "$work/bin/curl"
if ./install.sh t3 nightly >"$work/log" 2>&1; then exit 1; fi
grep -q 'checksum mismatch' "$work/log"
[[ ! -e "$HOME/bad-installer" && -z "$(ls -A "$TMPDIR")" ]]

cat >"$HOME/.local/bin/t3" <<'SH'
#!/bin/bash
set -eu
[[ "$T3CODE_HOME" == "$HOME/.t3" ]]
case "$1" in
    --version) echo "t3 v${VERSION:-0.1.17-nightly.20261215.6288}" ;;
    update) printf '%s\n' "$@" >"$HOME/args" ;;
    *) exit 1 ;;
esac
SH
chmod +x "$HOME/.local/bin/t3"
./install.sh t3 nightly
./install.sh t3
[[ ! -e "$HOME/args" ]]
VERSION=0.1.16 ./install.sh t3 nightly
printf '%s\n' update --base-dir "$HOME/.t3" --channel nightly | cmp - "$HOME/args"
if ./install.sh t3 invalid >/dev/null 2>&1; then exit 1; fi
[[ ! -e "$BOOTSTRAP_ROOT" && ! -e "$work/desktop" ]]
echo 'T3 standalone CLI tests passed'
