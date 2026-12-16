#!/usr/bin/env bash
# Edge cases for install link and uninstall that the full round-trip does not reach. Uses the
# offline link command, so it needs no downloads; it does need a Node-compatible runtime.
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'chmod -R u+w "$work" 2>/dev/null; rm -rf "$work"' EXIT
home="$work/home with space"
mkdir -p "$home" "$work/stub-bin"
fail() { printf 'FAIL %s\n' "$1" >&2; exit 1; }

# security and launchctl are always stubs, so no run reaches this machine's keychain or launchd. Each logs
# its arguments; the keychain item exists while $work/keychain does, and launchctl tracks loaded labels.
# uname reports STUB_KERNEL when it is set, so both platforms' paths run on either host; a stubbed Linux
# also needs getconf to report glibc.
real_uname="$(command -v uname)"
real_getconf="$(command -v getconf || printf false)"
cat >"$work/stub-bin/security" <<STUB
#!/bin/sh
printf '%s\\n' "\$*" >>"$work/security.log"
case "\$1" in find-generic-password) ;; *) exit 0 ;; esac
[ -f "$work/keychain" ] || exit 44
case " \$* " in *" -w "*) cat "$work/keychain" ;; *) printf 'keychain: "login.keychain-db"\\n' ;; esac
STUB
cat >"$work/stub-bin/launchctl" <<STUB
#!/bin/sh
printf '%s\\n' "\$*" >>"$work/launchctl.log"
mkdir -p "$work/loaded"
case "\$1" in
    print) [ -e "$work/loaded/\${2##*/}" ] || exit 113 ;;
    bootstrap) label="\${3##*/}"; touch "$work/loaded/\${label%.plist}" ;;
    bootout) [ -e "$work/loaded/\${2##*/}" ] || exit 3; rm "$work/loaded/\${2##*/}" ;;
esac
STUB
cat >"$work/stub-bin/uname" <<STUB
#!/bin/sh
[ -n "\${STUB_KERNEL:-}" ] || exec "$real_uname" "\$@"
case "\$1" in -s) echo "\$STUB_KERNEL" ;; -m) if [ "\$STUB_KERNEL" = Darwin ]; then echo arm64; else "$real_uname" -m; fi ;; *) exec "$real_uname" "\$@" ;; esac
STUB
cat >"$work/stub-bin/getconf" <<STUB
#!/bin/sh
if [ "\${STUB_KERNEL:-}" = Linux ] && [ "\$1" = GNU_LIBC_VERSION ]; then echo 'glibc 2.36'; exit 0; fi
exec "$real_getconf" "\$@"
STUB
chmod +x "$work/stub-bin/security" "$work/stub-bin/launchctl" "$work/stub-bin/uname" "$work/stub-bin/getconf"
run() { env -i HOME="$home" PATH="$work/stub-bin:$PATH" TERM=dumb USER="${USER:-tester}" STUB_KERNEL="${kernel:-}" /bin/bash "$repo/install.sh" "$@"; }

# A root that is HOME (or holds other files) is refused before anything is written.
if env -i HOME="$home" PATH="$PATH" BOOTSTRAP_ROOT="$home" /bin/bash "$repo/install.sh" link >/dev/null 2>&1; then fail 'HOME accepted as root'; fi
mkdir -p "$work/elsewhere" "$home/subdir"
ln -s "$work/elsewhere" "$home/redirect"
for outside in "$work/elsewhere" "$home/subdir/../../elsewhere" "$home/redirect/bootstrap"; do
    if env -i HOME="$home" PATH="$PATH" BOOTSTRAP_AGENT_KIT="$work" BOOTSTRAP_ROOT="$outside" /bin/bash "$repo/install.sh" link >/dev/null 2>&1; then fail 'external root accepted'; fi
done
for key in CODEX_HOME XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME; do
    if env -i HOME="$home" PATH="$PATH" BOOTSTRAP_AGENT_KIT="$work" "$key=$work/elsewhere" /bin/bash "$repo/install.sh" link >/dev/null 2>&1; then fail "inherited $key accepted"; fi
done
rm "$home/redirect"
rmdir "$home/subdir" "$work/elsewhere"
[[ -z "$(ls -A "$home")" ]] || fail 'refused root still wrote files'

# An unterminated block is reported and the file left exactly as it was.
printf 'user line\n# >>> bootstrap env >>>\nno end marker\n' >"$home/.bashrc"
cp "$home/.bashrc" "$work/bashrc.before"
if run link >/dev/null 2>&1; then fail 'unterminated block accepted'; fi
cmp -s "$home/.bashrc" "$work/bashrc.before" || fail 'unterminated block file changed'
printf 'user line\n' >"$home/.bashrc"
run uninstall --yes >/dev/null 2>&1

# A file the user puts in place of a bootstrap link survives reruns and uninstall.
run link >/dev/null
rm "$home/.config/helix"
printf 'mine\n' >"$home/.config/helix"
run link >/dev/null 2>&1
[[ "$(cat "$home/.config/helix")" == mine ]] || fail 'rerun replaced a user file'

root="$home/.local/share/bootstrap"
kit="$work/agent-kit"
mkdir -p "$kit/agentic/bin" "$kit/agentic/tools/git-guard" "$kit/skills/mine"
printf '{}\n' >"$kit/package.json"
touch "$kit/agentic/bin/agentic"
chmod +x "$kit/agentic/bin/agentic"
link_kit() {
    env -i HOME="$home" PATH="$work/stub-bin:$PATH" TERM=dumb USER="${USER:-tester}" BOOTSTRAP_AGENT_KIT="$kit" \
        STUB_KERNEL="${kernel:-}" /bin/bash "$repo/install.sh" link
}
mkdir -p "$root/tools/agent-kit"
touch "$root/tools/agent-kit/keep"
if link_kit >/dev/null 2>&1; then fail 'override accepted an existing checkout'; fi
[[ -f "$root/tools/agent-kit/keep" ]] || fail 'override removed the checkout'
rm "$root/tools/agent-kit/keep"
rmdir "$root/tools/agent-kit"

mkdir -p "$kit/codex/agents"
managed_skills=(code-design create-verification diagnosis product-design verification)
shared_skills=("${managed_skills[@]}" maintain-verification)
for name in "${shared_skills[@]}"; do
    mkdir -p "$kit/skills/$name"
    touch "$kit/skills/$name/SKILL.md"
done
node -e 'const skills = process.argv.slice(1).map(name => "./skills/" + name); console.log(JSON.stringify({pi: {skills}}))' "${shared_skills[@]}" >"$kit/package.json"
mkdir -p "$home/.agents/skills/maintain-verification"
printf 'mine\n' >"$home/.agents/skills/maintain-verification/SKILL.md"
touch "$kit/codex/AGENTS.md" "$kit/codex/agents/build.toml"
mkdir -p "$home/.codex/agents" "$root/tools/bun/install/global/node_modules/@openai/codex" "$home/.agents/skills"
printf 'user agents\n' >"$home/.codex/AGENTS.md.bootstrap-backup"
printf 'model = "mine"\n' >"$home/.codex/config.toml"
ln -s "$root/tools/agent-kit/codex/AGENTS.md" "$home/.codex/AGENTS.md"
ln -s "$root/tools/agent-kit/codex/agents/build.toml" "$home/.codex/agents/build.toml"
printf 'link\t%s\t-\n' "$home/.codex/agents/build.toml" >>"$root/state.tsv"
ln -s "$root/tools/agent-kit/codex/native-tools.md" "$home/.codex/native-tools.md"
ln -s "$root/tools/agent-kit/skills/mine" "$home/.agents/skills/mine"
ln -s "$root/repo/bin/codex" "$root/tools/bin/codex"
{
    printf 'link\t%s\t%s\n' "$home/.codex/AGENTS.md" "$home/.codex/AGENTS.md.bootstrap-backup"
    printf 'link\t%s\t-\n' "$home/.codex/native-tools.md"
    printf 'own\t%s\n' "$home/.codex/config.toml"
    printf 'dir\t%s\ndir\t%s\n' "$home/.agents" "$home/.agents/skills"
    printf 'link\t%s\t-\n' "$home/.agents/skills/mine"
    printf 'select\ttools\tcodex\n'
} >>"$root/state.tsv"
codex_selected() { grep -qxF 'select'$'\t''tools'$'\t''codex' "$root/state.tsv"; }
link_kit >/dev/null 2>"$work/codex.err" || fail "$(cat "$work/codex.err")"
link_kit >/dev/null 2>&1 || fail 'codex relink failed'
codex_selected || fail 'lost codex selection'
[[ ! -L "$root/tools/bin/codex" ]] || fail 'empty wrapper shadowed system Codex'
mkdir -p "$root/tools/bun/install/global/node_modules/@openai/codex/bin"
touch "$root/tools/bun/install/global/node_modules/@openai/codex/bin/codex.js"
link_kit >/dev/null 2>&1 || fail 'managed Codex relink failed'
[[ "$root/tools/bin/codex" -ef "$repo/bin/codex" ]] || fail 'missing installed Codex wrapper'
[[ ! -e "$home/.codex/persistent.config.toml" && ! -e "$home/.codex/agents/build.toml" && -f "$home/.codex/AGENTS.md" && -f "$home/.codex/hooks.json" ]] || fail 'missing Codex files'
rmdir "$home/.codex/agents"
[[ ! -L "$home/.agents/skills/mine" && ! -L "$home/.codex/native-tools.md" ]] || fail 'obsolete link survived'
[[ "$(cat "$home/.codex/config.toml")" == 'model = "mine"' ]] || fail 'changed model'
for name in "${managed_skills[@]}"; do
    [[ "$(readlink "$home/.agents/skills/$name")" == "$root/tools/agent-kit/skills/$name" && -f "$home/.agents/skills/$name/SKILL.md" ]] || fail "missing skill $name"
done
[[ "$(cat "$home/.agents/skills/maintain-verification/SKILL.md")" == mine ]] || fail 'overwrote a personal skill'
cp "$kit/package.json" "$work/good-manifest"
for bad in ../escape missing code-design; do
    printf '{"pi":{"skills":["./skills/verification","./skills/code-design","./skills/%s"]}}\n' "$bad" >"$kit/package.json"
    if link_kit >/dev/null 2>&1; then fail "accepted invalid skill list $bad"; fi
    [[ -L "$home/.agents/skills/create-verification" ]] || fail 'invalid list removed a live skill'
done
mv "$work/good-manifest" "$kit/package.json"
command="$(node -e 'console.log(require(process.argv[1]).hooks.PreToolUse[0].hooks[0].command)' "$home/.codex/hooks.json")"
guard() { (cd / && printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1" | sh -c "$command") 2>"$work/guard.err"; }
[[ "$(guard 'git status')" == *'"permissionDecision":"deny"'* ]] || fail 'missing guard did not refuse'
ln -s "$(command -v bun || command -v node)" "$root/tools/bin/bun"
printf '%s\n' 'if (process.argv[2] !== "--codex-hook") process.exit(1); if (require("node:fs").readFileSync(0,"utf8").includes("--no-verify")) console.log(JSON.stringify({hookSpecificOutput:{permissionDecision:"deny"}}));' > "$kit/agentic/tools/git-guard/cli.ts"
[[ -z "$(guard 'git status')" ]] || fail "read refused under a path with spaces"
[[ "$(guard 'git commit --no-verify')" == *'"permissionDecision":"deny"'* ]] || fail 'skipped hooks allowed'
rm "$root/tools/bin/bun"
sed -i.bak '/^select	tools	codex$/d' "$root/state.tsv" && rm -f "$root/state.tsv.bak"

# A recorded link whose target a new pin removed from the tools tree is undone and its record dropped,
# restoring what it replaced. An unrecorded dangling link, a recorded live link, and a recorded link
# dangling outside the tools tree stay. A run that fails prunes nothing; a prune that fails warns, keeps
# the record, and does not fail link.
skills="$home/.agents/skills"
mkdir -p "$skills/gone.bootstrap-backup"
printf 'user skill\n' >"$skills/gone.bootstrap-backup/SKILL.md"
ln -s "$root/tools/agent-kit/skills/gone" "$skills/gone"
ln -s "$root/tools/agent-kit/skills/also-gone" "$skills/also-gone"
ln -s "$root/tools/agent-kit/skills/gone" "$skills/stray"
ln -s "$root/repo/gone" "$skills/outside"
{
    printf 'link\t%s\t%s\n' "$skills/gone" "$skills/gone.bootstrap-backup"
    printf 'link\t%s\t-\n' "$skills/also-gone" "$skills/outside"
} >>"$root/state.tsv"
link_recorded() { grep -q "^link"$'\t'"$1"$'\t' "$root/state.tsv"; }
printf 'select\ttools\tcodex\n' >>"$root/state.tsv"
if run link >/dev/null 2>"$work/failed-run.err"; then fail 'link accepted an unpinned checkout'; fi
grep -q 'configuration incomplete: codex' "$work/failed-run.err" || fail "unexpected failure: $(cat "$work/failed-run.err")"
sed -i.bak '/^select	tools	codex$/d' "$root/state.tsv" && rm -f "$root/state.tsv.bak"
[[ -L "$skills/gone" ]] && link_recorded "$skills/gone" || fail 'failed link pruned dangling link'
[[ "$(readlink "$root/tools/agent-kit")" == "$kit" ]] || fail 'failed link altered checkout'
chmod a-w "$skills"
link_kit >/dev/null 2>"$work/prune.err" || fail 'link failed when pruning failed'
chmod u+w "$skills"
grep -q 'could not undo every dangling link' "$work/prune.err" || fail 'a failed prune did not warn'
[[ -L "$skills/gone" ]] && link_recorded "$skills/gone" || fail 'a failed prune dropped its record'
link_kit >/dev/null 2>&1 || fail 'link with dangling links failed'
[[ ! -L "$skills/gone" && "$(cat "$skills/gone/SKILL.md")" == 'user skill' ]] || fail 'the replaced skill was not restored'
[[ ! -e "$skills/also-gone" && ! -L "$skills/also-gone" ]] || fail 'a recorded dangling link was kept'
if link_recorded "$skills/gone" || link_recorded "$skills/also-gone"; then fail 'a pruned link kept its record'; fi
[[ "$(readlink "$skills/stray")" == "$root/tools/agent-kit/skills/gone" ]] || fail 'an unrecorded dangling link was removed'
[[ "$(readlink "$skills/outside")" == "$root/repo/gone" ]] && link_recorded "$skills/outside" ||
    fail 'a recorded link dangling outside the tools tree was pruned'
[[ -L "$skills/verification" && -e "$skills/verification" ]] && link_recorded "$skills/verification" || fail 'a recorded live link was pruned'
# Created by this test's fixtures, not by install.
rm -r "$skills/gone" "$skills/stray"

# A failed uninstall keeps its state, and a rerun completes it.
chmod a-w "$home/.bashrc"
if run uninstall --yes >/dev/null 2>&1; then fail 'uninstall ignored a failed step'; fi
[[ -f "$home/.local/share/bootstrap/state.tsv" ]] || fail 'failed uninstall lost its state'
chmod u+w "$home/.bashrc"
run uninstall --yes >/dev/null 2>&1 || fail 'rerun of uninstall failed'
[[ ! -e "$home/.local/share/bootstrap" ]] || fail 'root left behind'
[[ "$(cat "$skills/maintain-verification/SKILL.md")" == mine ]] || fail 'removed a personal skill'
for name in "${managed_skills[@]}"; do
    [[ ! -L "$skills/$name" ]] || fail "left a managed skill $name"
done
[[ "$(cat "$home/.bashrc")" == 'user line' ]] || fail '.bashrc not restored'
[[ "$(cat "$home/.config/helix")" == mine ]] || fail 'uninstall removed a user file'
rm "$skills/maintain-verification/SKILL.md"
rmdir "$skills/maintain-verification" "$skills" "$home/.agents" || fail 'uninstall left unexpected skill files'
[[ "$(cat "$home/.codex/config.toml")" == 'model = "mine"' ]] || fail 'uninstall changed custom Codex preferences'
rm "$home/.codex/config.toml"
[[ "$(cat "$home/.codex/AGENTS.md")" == 'user agents' ]] || fail 'uninstall removed the restored AGENTS.md'
# Created by this test's fixtures, not by install.
rm "$home/.codex/AGENTS.md" && rmdir "$home/.codex"
leftover="$(cd "$home" && find . -mindepth 1 ! -path ./.bashrc ! -path ./.config ! -path ./.config/helix)"
[[ -z "$leftover" ]] || fail "uninstall left: $leftover"

for kernel in Linux Darwin; do
    home="$work/migration $kernel"
    root="$home/.local/share/bootstrap"
    old="$home/.claude"
    settings="$old/settings.json"
    pi="$root/private/pi/agent"
    launch="$home/Library/LaunchAgents"
    mkdir -p "$home" "$old/skills" "$old/agents" "$launch" "$kit/pi"
    touch "$kit/pi/AGENTS.md"
    run link >/dev/null
    runtime=arg0-linux
    if [[ "$kernel" == Darwin ]]; then runtime=arg0-macos; fi
    mkdir -p "$home/.codex/tmp/arg0"
    touch "$home/.codex/tmp/arg0/personal"
    mkdir -p "$pi/agents" "$pi/extensions/subagent" "$pi/git/github.com/elijah-rou/pi-effort" "$root/tools/libexec"
    printf 'select\ttools\tcodex\nselect\ttools\tpi\n' >>"$root/state.tsv"
    link_kit >"$work/link.log" 2>&1 || fail "clean link failed: $(cat "$work/link.log")"
    [[ -f "$home/.codex/AGENTS.md" && -L "$pi/AGENTS.md" ]] || fail 'runtime guidance missing'
    mkdir -p "$home/.codex/tmp/$runtime/codex-arg0"
    touch "$home/.codex/tmp/$runtime/codex-arg0/.lock"
    [[ ! -e "$settings" && ! -L "$old/CLAUDE.md" ]] || fail 'fresh setup activated retired configuration'
    printf 'model = "gpt-6.3-astra"\nmodel_reasoning_effort = "medium"\n' >"$home/.codex/config.toml"
    printf 'own\t%s\n' "$home/.codex/config.toml" >>"$root/state.tsv"
    overlay="$home/.config/bootstrap"
    mkdir -p "$overlay"
    printf 'model = "chosen"\n' >"$overlay/codex-config.toml"
    printf 'model = "extended"\n' >"$overlay/codex-persistent.config.toml"
    printf '%s\n' '{"defaultModel":"chosen","defaultThinkingLevel":"high"}' >"$overlay/pi-settings.json"
    printf 'select\ttools\tclaude\n' >>"$root/state.tsv"
    mkdir -p "$pi/npm/node_modules/@lolipopshock/pi-clm"
    printf '{"dependencies":{"@lolipopshock/pi-clm":"1.0.0","other":"1"}}\n' >"$pi/npm/package.json"
    printf 'own\t%s\n' "$home/.config/pi" >>"$root/state.tsv"
    for router in profile-router strategy-router; do
        config="$home/.config/pi/$router.json"
        ln -s "$root/repo/pi/$router.json" "$config"
        printf 'custom\n' >"$config.bootstrap-backup"
        printf 'link\t%s\t%s\n' "$config" "$config.bootstrap-backup" >>"$root/state.tsv"
    done
    printf 'custom\n' >"$old/preferences"
    printf 'preserve\n' >"$old/CLAUDE.md.bootstrap-backup"
    ln -s "$root/tools/agent-kit/claude/CLAUDE.md" "$old/CLAUDE.md"
    ln -s "$root/tools/agent-kit/claude/agents/build.md" "$old/agents/build.md"
    ln -s "$root/tools/agent-kit/skills/verification" "$old/skills/verification"
    ln -s "$work/mine" "$old/skills/mine"
    ln -s "$root/repo/pi/agents/build.md" "$pi/agents/build.md"
    ln -s "$root/repo/pi/extensions/subagent/config.json" "$pi/extensions/subagent/config.json"
    ln -s "$root/repo/bin/pi-workspace" "$root/tools/bin/piw"
    printf 'auth sentinel\n' >"$pi/auth.json"
    printf 'custom\n' >"$pi/agents/mine.md"
    node - "$root" "$old" "$pi" <<'JS'
const fs = require("node:fs");
const [root, old, pi] = process.argv.slice(2);
const write = (file, value) => fs.writeFileSync(file, JSON.stringify(value));
const settings = {model: "opus", theme: "dark-daltonized", modelSettings: {"claude-opus-5-5": {effortLevel: "high"}}, hooks: {SessionStart: [{hooks: [{command: root + "/tools/agent-kit/old"}]}]}, permissions: { defaultMode: "bypassPermissions" }, skipDangerousModePermissionPrompt: true};
write(old + "/.settings.json.rendered", settings);
settings.theme = "personal";
settings.hooks.SessionStart[0].hooks.push({command: "mine"});
write(old + "/settings.json", settings);
const defaults = require(pi + "/settings.json");
defaults.defaultModel = "old";
defaults.subagents = {enabled: true};
defaults.packages.push("npm:@lolipopshock/pi-clm@1.0.0", "git:github.com/elijah-rou/pi-effort@0123456789abcdef0123456789abcdef01234567");
write(pi + "/.settings.json.rendered", defaults);
defaults.custom = true;
const kit = root + "/tools/agent-kit";
defaults.packages = defaults.packages.map(pkg => pkg === kit ? {source: kit, extensions: []} : pkg);
defaults.packages.push("npm:mine@1.0.0");
write(pi + "/settings.json", defaults);
write(pi + "/settings.json.bak", {saved: true});
JS
    {
        printf 'link\t%s\t%s\n' "$old/CLAUDE.md" "$old/CLAUDE.md.bootstrap-backup"
        printf 'link\t%s\t-\n' "$old/agents/build.md" "$old/skills/verification"
        printf 'own\t%s\n' "$old/.settings.json.rendered" "$settings"
        if [[ "$kernel" == Darwin ]]; then
            printf 'launchenv\tCLAUDE_CODE_OAUTH_TOKEN\n'
            for kind in watchdog claude-token; do
                label="io.github.elijah-rou.bootstrap.$kind"
                plist="$launch/$label.plist"
                printf '<string>%s/tools/libexec/%s</string>\n' "$root" "$kind" >"$plist"
                mkdir -p "$work/loaded"
                touch "$work/loaded/$label"
                printf 'agent\t%s\n' "$plist"
            done
        fi
    } >>"$root/state.tsv"
    touch "$launch/mine.plist" "$root/tools/libexec/agent-kit-watchdog" "$root/tools/libexec/claude-token-env"
    link_kit >"$work/link.log" 2>&1 || fail "upgrade failed: $(cat "$work/link.log")"
    for router in profile-router strategy-router; do
        config="$home/.config/pi/$router.json"
        [[ ! -L "$config" && "$(cat "$config")" == custom ]] || fail "router did not restore user config"
    done
    cmp "$home/.codex/config.toml" "$overlay/codex-config.toml" || fail 'managed model was not updated'
    cmp "$home/.codex/persistent.config.toml" "$overlay/codex-persistent.config.toml" || fail 'missing workstation profile'
    printf 'model = "different"\n' >"$overlay/codex-config.toml"
    printf 'model = "personal"\n' >"$home/.codex/persistent.config.toml"
    if grep -qxF $'select\ttools\tclaude' "$root/state.tsv"; then fail 'Claude remained selected'; fi
    [[ ! -e "$pi/npm/node_modules/@lolipopshock/pi-clm" ]] || fail 'retired npm package left installed'
    cp "$root/state.tsv" "$work/state"
    cp "$pi/settings.json" "$work/pi.json"
    link_kit >"$work/link.log" 2>&1 || fail "second upgrade failed: $(cat "$work/link.log")"
    cmp "$home/.codex/config.toml" "$overlay/codex-config.toml" || fail 'untouched model did not follow workstation'
    grep -q personal "$home/.codex/persistent.config.toml" || fail 'overwrote an edited profile'
    cmp "$work/state" "$root/state.tsv" && cmp "$work/pi.json" "$pi/settings.json" || fail 'upgrade did not converge'
    [[ ! -L "$old/skills/verification" && ! -L "$old/agents/build.md" && -L "$old/skills/mine" ]] || fail 'wrong exports after migration'
    [[ "$(cat "$old/CLAUDE.md")" == preserve && -f "$launch/mine.plist" ]] || fail 'user resources lost'
    node - "$settings" "$pi/settings.json" <<'JS'
const assert = require("node:assert/strict");
const settings = require(process.argv[2]);
const pi = require(process.argv[3]);
const manifest = require(require("node:path").join(require("node:path").dirname(process.argv[3]), "npm/package.json"));
assert.deepEqual(manifest.dependencies, {other: "1"});
assert.deepEqual(settings, {theme: "personal", hooks: {SessionStart: [{hooks: [{command: "mine"}]}]}});
assert.equal(pi.defaultModel, "chosen");
assert.equal(pi.defaultThinkingLevel, "high");
assert.ok(pi.custom && !pi.subagents && pi.packages.includes("npm:mine@1.0.0"));
assert.ok(!pi.packages.some(p => (p.source ?? p).includes("pi-effort")));
assert.deepEqual(pi.packages.find(p => p.source?.endsWith("/tools/agent-kit"))?.extensions, []);
const read = path => JSON.parse(require("node:fs").readFileSync(path, "utf8"));
assert.deepEqual(read(process.argv[3] + ".bak"), {saved: true});
assert.equal(read(process.argv[3] + ".bak.1").defaultModel, "old");
JS
    [[ -f "$pi/agents/mine.md" && ! -L "$pi/agents/build.md" && ! -L "$pi/extensions/subagent/config.json" && ! -L "$root/tools/bin/piw" ]] || fail 'Pi resources did not migrate'
    [[ "$(cat "$pi/auth.json")" == 'auth sentinel' && ! -e "$pi/git/github.com/elijah-rou/pi-effort" ]] || fail 'Pi credentials or packages changed unexpectedly'
    [[ ! -e "$work/security.log" && ! -e "$root/tools/libexec/agent-kit-watchdog" && ! -e "$root/tools/libexec/claude-token-env" ]] || fail 'retired authentication was invoked or installed'
    if [[ "$kernel" == Darwin ]]; then
        [[ "$(grep -c '^bootout ' "$work/launchctl.log")" == 2 && "$(grep -c '^unsetenv ' "$work/launchctl.log")" == 1 ]] || fail 'macOS cleanup did not run exactly once'
        [[ -z "$(find "$launch" -name '*bootstrap*.plist')" ]] || fail 'managed jobs left behind'
    else
        [[ ! -f "$work/launchctl.log" ]] || fail 'launchctl touched on Linux'
    fi
    run uninstall --yes >"$work/uninstall.log" 2>&1 || fail "uninstall failed: $(cat "$work/uninstall.log")"
    [[ ! -e "$home/.codex/tmp/$runtime" && -f "$home/.codex/tmp/arg0/personal" ]] || fail "incorrect Codex temporary directory cleanup for $kernel"
    [[ ! -e "$home/.codex/config.toml" ]] && grep -q personal "$home/.codex/persistent.config.toml" || fail 'incorrect profile ownership on uninstall'
    [[ "$(cat "$home/.config/pi/strategy-router.json")" == custom ]] || fail 'uninstall deleted restored user preferences'
    [[ -f "$settings" && -f "$old/preferences" && ! -e "$root" && -f "$launch/mine.plist" ]] || fail 'uninstall touched user resources'
done
mkdir -p "$kit/opencode"
printf 'shared\n' >"$kit/opencode/AGENTS.md"
touch "$kit/opencode/git-guard.ts"
kernel=Linux
for scenario in clean workstation personal model both edited; do
    home="$work/open code $scenario"
    root="$home/.local/share/bootstrap"
    config="$home/.config/opencode"
    mkdir -p "$config" "$root"
    printf 'select\ttools\topencode\n' >"$root/state.tsv"
    if [[ "$scenario" != clean ]]; then
        mkdir -p "$home/.config/bootstrap"
        printf '%s\n' '{"model":"example/selected","policies":[{"action":"provider.use","resource":"other","effect":"deny"}]}' >"$home/.config/bootstrap/opencode.json"
    fi
    case "$scenario" in
        personal)
            printf '%s\n' '{"theme":"system","autoupdate":false}' >"$config/opencode.json"
            printf 'personal\n' >"$home/AGENTS.md"
            ln -s "$home/AGENTS.md" "$config/AGENTS.md" ;;
        model|both)
            printf '%s\n' '{"model":"mine","instructions":["custom.md"]}' >"$config/opencode.json"
            if [[ "$scenario" == both ]]; then printf '{}\n' >"$config/opencode.jsonc"; fi ;;
    esac
    link_kit >"$work/oc.log" 2>&1 || fail "$(cat "$work/oc.log")"
    if [[ "$scenario" == edited ]]; then printf '%s\n' '{"model":"edited"}' >"$config/opencode.json"; fi
    link_kit >"$work/oc.log" 2>&1 || fail "$(cat "$work/oc.log")"
    [[ "$config/plugins/agent-kit-git-guard.ts" -ef "$kit/opencode/git-guard.ts" ]] || fail 'missing OpenCode guard'
    [[ ! -e "$home/.codex" ]] || fail 'OpenCode depends on Codex'
    for name in "${shared_skills[@]}"; do
        [[ "$home/.agents/skills/$name" -ef "$kit/skills/$name" ]] || fail "missing OpenCode skill $name"
    done
    case "$scenario" in
        clean)
            [[ "$config/AGENTS.md" -ef "$kit/opencode/AGENTS.md" ]] || fail 'missing OpenCode instructions'
            if grep -Eq '"(model|providers|policies)"' "$config/opencode.json"; then fail 'unexpected provider settings'; fi ;;
        workstation)
            grep -q 'example/selected' "$config/opencode.json" && grep -q 'provider.use' "$config/opencode.json" || fail 'missing model or provider policy' ;;
        personal)
            grep -q '/opencode/AGENTS.md' "$config/opencode.jsonc" && grep -q 'example/selected' "$config/opencode.jsonc" || fail 'missing supplemental instructions or model'
            [[ "$(cat "$config/AGENTS.md")" == personal ]] || fail 'replaced personal instructions' ;;
        model)
            if grep -q '"model"' "$config/opencode.jsonc"; then fail 'overrode personal model'; fi ;;
        both) [[ "$(cat "$config/opencode.jsonc")" == '{}' ]] || fail 'overwrote JSONC' ;;
    esac
    run uninstall --yes >"$work/oc-uninstall.log" 2>&1 || fail "$(cat "$work/oc-uninstall.log")"
    [[ ! -L "$config/plugins/agent-kit-git-guard.ts" ]] || fail 'left OpenCode guard'
    for name in "${shared_skills[@]}"; do
        [[ ! -L "$home/.agents/skills/$name" ]] || fail "left OpenCode skill $name"
    done
    if [[ "$scenario" != both && -e "$config/opencode.jsonc" ]]; then fail 'left generated settings'; fi
    case "$scenario" in
        clean|workstation) [[ ! -e "$config/opencode.json" && ! -L "$config/AGENTS.md" ]] || fail 'left managed OpenCode files' ;;
        personal) [[ "$(cat "$config/AGENTS.md")" == personal && "$(cat "$config/opencode.json")" == '{"theme":"system","autoupdate":false}' ]] || fail 'changed personal defaults' ;;
        model|both) grep -q '"mine"' "$config/opencode.json" || fail 'deleted personal model' ;;
        edited) grep -q '"edited"' "$config/opencode.json" || fail 'lost edited OpenCode settings' ;;
    esac
done
printf 'PASS install link and uninstall edge cases\n'
