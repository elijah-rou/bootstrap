#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
fail() { printf 'FAIL %s\n' "$1" >&2; exit 1; }

fixture="$work/bootstrap"
cp -R "$repo" "$fixture"
rm -rf "$fixture/.git"
printf 'claude\ttools\tlatest\tany\t-\tnpm:@anthropic-ai/claude-code\tclaude\n' >"$fixture/catalog.tsv"

mkdir -p "$work/bun-bin" "$work/claude-bin"
cat >"$work/bun-bin/bun" <<'SH'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$BUN_TEST_LOG"
SH
chmod +x "$work/bun-bin/bun"
printf '#!/usr/bin/env bash\nexit 0\n' >"$work/claude-bin/claude"
chmod +x "$work/claude-bin/claude"

run_product() {
    local home="$1" path="$2" log="$3" output="$4"
    shift 4
    : >"$log"
    env -i HOME="$home" PATH="$path" TERM=dumb USER=tester BUN_TEST_LOG="$log" \
        /bin/bash "$fixture/install.sh" "$@" >"$output" 2>&1
}

existing_home="$work/home-existing"
upgrade_home="$work/home-upgrade"
install_home="$work/home-install"
mkdir -p "$existing_home" "$upgrade_home" "$install_home"
existing_path="$work/claude-bin:$work/bun-bin:/usr/bin:/bin:/usr/sbin:/sbin"
run_product "$existing_home" "$existing_path" "$work/existing-bun.log" "$work/existing.out" --tools claude
[[ ! -s "$work/existing-bun.log" ]] || fail 'Bun install ran despite an existing system claude'
grep -Fq "using existing claude at $work/claude-bin/claude" "$work/existing.out" || fail 'did not report the existing system claude'
grep -qxF $'select\ttools\tclaude' "$existing_home/.local/share/bootstrap/state.tsv" || fail 'did not record the claude selection'
run_product "$existing_home" "$existing_path" "$work/existing-bun.log" "$work/doctor.out" doctor
grep -Eq '^ok +claude +claude$' "$work/doctor.out" || fail 'doctor did not find the selected claude command'

bun_global="$upgrade_home/.local/share/bootstrap/tools/bun"
mkdir -p "$bun_global/bin" "$bun_global/install/global/node_modules/@anthropic-ai/claude-code" \
    "$bun_global/install/global/node_modules/@anthropic-ai/claude-code-darwin-arm64"
touch "$bun_global/install/global/node_modules/@anthropic-ai/claude-code/package.json"
printf '#!/usr/bin/env bash\nexit 0\n' >"$bun_global/install/global/node_modules/@anthropic-ai/claude-code-darwin-arm64/claude"
chmod +x "$bun_global/install/global/node_modules/@anthropic-ai/claude-code-darwin-arm64/claude"
ln -s ../install/global/node_modules/@anthropic-ai/claude-code-darwin-arm64/claude "$bun_global/bin/claude"
run_product "$upgrade_home" "$existing_path" "$work/upgrade-bun.log" "$work/upgrade.out" --tools claude
[[ "$(cat "$work/upgrade-bun.log")" == 'remove --global @anthropic-ai/claude-code' ]] ||
    fail "unexpected Bun migration: $(cat "$work/upgrade-bun.log")"
grep -Fq "using existing claude at $work/claude-bin/claude" "$work/upgrade.out" || fail 'did not report the existing system claude during migration'
[[ ! -e "$bun_global/bin/claude" && ! -L "$bun_global/bin/claude" ]] || fail 'stale Bun claude still shadows the system command'
run_product "$upgrade_home" "$existing_path" "$work/upgrade-bun.log" "$work/upgrade-doctor.out" doctor
grep -Eq '^ok +claude +claude$' "$work/upgrade-doctor.out" || fail 'doctor did not find the migrated claude command'

install_path="$work/bun-bin:/usr/bin:/bin:/usr/sbin:/sbin"
run_product "$install_home" "$install_path" "$work/install-bun.log" "$work/install.out" --tools claude
[[ "$(cat "$work/install-bun.log")" == 'install --global --exact @anthropic-ai/claude-code@latest' ]] ||
    fail "unexpected Bun fallback: $(cat "$work/install-bun.log")"
grep -qxF $'select\ttools\tclaude' "$install_home/.local/share/bootstrap/state.tsv" || fail 'did not record the installed claude selection'

printf 'PASS existing claude selection\n'
