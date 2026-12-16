#!/usr/bin/env bash
# Install from a copy of SOURCE, check it works, uninstall, and require HOME and the system
# package list to match their state before install. Run it in a disposable account or container.
# Usage: tests/roundtrip.sh SOURCE [install arguments...]
set -euo pipefail

source_dir="$(cd "${1:?usage: roundtrip.sh SOURCE [install arguments...]}" && pwd)"
shift
checkout="$HOME/bootstrap"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# Paths and hashes under HOME, plus installed packages, excluding the checkout itself.
snapshot() {
    (
        cd "$HOME"
        find . -mindepth 1 ! -path './bootstrap' ! -path './bootstrap/*' -print | LC_ALL=C sort | while IFS= read -r path; do
            if [[ -L "$path" ]]; then printf 'link %s -> %s\n' "$path" "$(readlink "$path")"
            elif [[ -f "$path" ]]; then printf 'file %s %s\n' "$path" "$(cksum <"$path")"
            else printf 'dir  %s\n' "$path"; fi
        done
    )
    if command -v dpkg-query >/dev/null; then dpkg-query -W -f='package ${Package}\n'
    elif command -v rpm >/dev/null; then rpm -qa --qf 'package %{NAME}\n'
    elif command -v pacman >/dev/null; then pacman -Qq | sed 's/^/package /'
    elif command -v brew >/dev/null; then brew list --formula -1 | sed 's/^/package /'
    fi | LC_ALL=C sort
}

[[ ! -e "$checkout" ]] || { printf '%s already exists\n' "$checkout" >&2; exit 1; }
snapshot >"$work/before"
cp -R "$source_dir" "$checkout"

"$checkout/install.sh" "$@"
"$checkout/install.sh" "$@"   # a rerun must converge without errors
"$checkout/install.sh" link   # configuration-only relink
"$checkout/install.sh" doctor
bash -ic 'set -e; for command in hx rg fd fzf bat jq delta gh zoxide node hyperfine; do command -v "$command" >/dev/null; done; hx --version; node -e "console.log(process.versions.bun)"; hyperfine --version; hyperfine --shell=none --runs 2 "sleep 0.01"'
# Bootstrap's tools come first on PATH in login shells too, after macOS path_helper has run.
tools="$HOME/.local/share/bootstrap/tools/bin"
[[ "$(bash -lc 'printf %s "${PATH%%:*}"')" == "$tools" ]] || { printf 'FAIL: bash login PATH does not start with %s\n' "$tools" >&2; exit 1; }
if grep -qx "select	tools	zsh" "$HOME/.local/share/bootstrap/state.tsv"; then
    [[ "$(zsh -lc 'printf %s "${PATH%%:*}"')" == "$tools" ]] || { printf 'FAIL: zsh login PATH does not start with %s\n' "$tools" >&2; exit 1; }
fi
for agent in codex pi herdr; do
    if grep -qx "select	tools	$agent" "$HOME/.local/share/bootstrap/state.tsv"; then bash -ic "$agent --version" >/dev/null; fi
done
if grep -Eq '^select	tools	(codex|opencode)$' "$HOME/.local/share/bootstrap/state.tsv"; then
    for name in code-design create-verification diagnosis maintain-verification product-design verification; do
        [[ -L "$HOME/.agents/skills/$name" && -f "$HOME/.agents/skills/$name/SKILL.md" ]]
    done
    for guide in feature-shaping interaction-design; do
        [[ -f "$HOME/.agents/skills/product-design/references/$guide.md" ]]
    done
fi
if grep -qx "select	tools	opencode" "$HOME/.local/share/bootstrap/state.tsv"; then
    OPENCODE_PROBE="$work/opencode" bash -ic 'XDG_CACHE_HOME="$OPENCODE_PROBE/cache" XDG_DATA_HOME="$OPENCODE_PROBE/data" XDG_STATE_HOME="$OPENCODE_PROBE/state" opencode --version'
    config="$HOME/.config/opencode"
    kit="$HOME/.local/share/bootstrap/tools/agent-kit"
    [[ "$config/AGENTS.md" -ef "$kit/instructions/AGENTS.md" && "$config/plugins/agent-kit-git-guard.ts" -ef "$kit/opencode/git-guard.ts" ]]
    "$tools/jq" -e 'has("model") == false and has("providers") == false and has("policies") == false' "$config/opencode.json"
fi
if grep -qx "select	tools	codex" "$HOME/.local/share/bootstrap/state.tsv"; then
    command="$("$tools/jq" -er '.hooks.PreToolUse[0].hooks[0].command' "$HOME/.codex/hooks.json")"
    hook() { printf '%s\n' "$1" | sh -c "$command"; }
    [[ -z "$(hook '{"tool_name":"Bash","tool_input":{"command":"git status"}}')" ]]
    hook '{"tool_name":"Bash","tool_input":{"command":"git commit --no-verify"}}' | "$tools/jq" -e '.hookSpecificOutput.permissionDecision == "deny"'
    [[ ! -e "$HOME/.codex/config.toml" && ! -e "$HOME/.codex/persistent.config.toml" ]]
fi
if grep -qx "select	tools	pi" "$HOME/.local/share/bootstrap/state.tsv"; then
    "$tools/jq" -e 'has("defaultModel") == false and has("defaultProvider") == false and has("defaultThinkingLevel") == false' "$HOME/.local/share/bootstrap/private/pi/agent/.settings.json.rendered"
    PI_OFFLINE=1 "$tools/pi" --list-models >"$work/pi-models" 2>&1
    if grep -Fq 'models.json error' "$work/pi-models"; then
        cat "$work/pi-models" >&2
        exit 1
    fi
fi
# A signed-in gh (file storage) must be signed out without stalling uninstall.
bash -c '. "$HOME/.local/share/bootstrap/repo/shell/env.sh"
printf "github.com:\n    oauth_token: gho_roundtrip\n    user: roundtrip\n    git_protocol: https\n" >"$GH_CONFIG_DIR/hosts.yml"
gh auth status --hostname github.com >/dev/null 2>&1 || true'

"$checkout/install.sh" uninstall --yes
rm -rf "$checkout"
snapshot >"$work/after"

if ! diff -u "$work/before" "$work/after"; then
    printf 'FAIL: uninstall left changes behind\n' >&2
    exit 1
fi
printf 'PASS: install, rerun, doctor, and uninstall left HOME and packages unchanged\n'
