# bootstrap

Sets up a terminal development environment on a machine you may not own, and removes it again.

```sh
git clone https://github.com/elijah-rou/bootstrap.git ~/bootstrap
~/bootstrap/install.sh
# ...work...
~/bootstrap/install.sh uninstall
rm -rf ~/bootstrap
```

Supported hosts: glibc Linux on x86_64 or aarch64, and Apple Silicon macOS. Prerequisites are git,
curl, tar, gzip, and sha256sum or shasum. No sudo is needed for the core install.

## What install does

- Downloads pinned, checksum-verified binaries into `~/.local/share/bootstrap/tools`:
  Bun, evil-helix (`hx`), ripgrep, fd, fzf, bat, eza, zoxide, jq, delta, gh, and hyperfine
  (eza comes from Homebrew on macOS, where no release binary exists).
  Bun is the only JavaScript runtime; `node` runs Bun.
- Keeps Pi and GitHub CLI data under `~/.local/share/bootstrap/private`. Codex and OpenCode use their native homes.
- Adds marked shell and Git blocks and links the Helix configuration. Saves replaced files as `*.bootstrap-backup`.
- Records managed changes in `~/.local/share/bootstrap/state.tsv`.

Rerun `install.sh` to update selected tools. The JavaScript CLIs use the versions selected by `catalog.tsv`, including `latest` where indicated. Use `install.sh link` for an offline relink at the installed pin.

## T3 Code CLI

On a machine you keep, run `./install.sh t3 nightly` to install the standalone T3 Code CLI.
Use `./install.sh t3 stable` for stable releases. The command verifies the upstream installer,
reuses a matching CLI, and delegates channel changes to `t3 update`. Run `t3 update` for
new releases on your selected channel.

This is an explicit, persistent install. T3 owns `~/.local/bin/t3` and `~/.t3`, including
any service you later set up. The command leaves service setup and network access to you.
Ordinary bootstrap installs, links, and uninstalls leave T3 alone. Use `t3 uninstall`
to remove its runtime and service.

## Selections

```sh
./install.sh --languages rust go python --lsp rust-analyzer gopls basedpyright --tools zsh tmux codex pi opencode
```

`./install.sh --help` lists the available selections. A few require a system package manager. Selections persist until uninstall.

## Coding agents

`--tools codex pi opencode` installs three clients and the pinned [Agent Kit](https://github.com/elijah-rou/agent-kit). Codex is primary. Each client can be installed separately. They share one instruction file through relative symlinks and use the same six skills for product and UX decisions, code design, operational diagnosis, verification, creating reusable checks and keeping those checks current. Design discussions and investigations can finish in chat without a repository or a code change. Codex and OpenCode use one set of links in `~/.agents/skills`, derived from the same package manifest Pi loads. A personal skill with the same name stays in place and produces a warning. The kit supplies the `agentic` CLI. The optional `claude` selection installs only its standalone executable, or uses an existing `claude` command outside bootstrap, such as a Homebrew install, and removes an older bootstrap-installed Claude package so the existing command wins.

Choose models, providers and reasoning settings in each client or in optional workstation files under `~/.config/bootstrap/`. The instructions, skill links and Git guards work without a preset.

- Codex uses the system command when one is available. Set initial preferences with `codex-config.toml` and an optional `codex-persistent.config.toml` for `codex --profile persistent`. The installer updates untouched managed templates and preserves personal edits. Review the Bash Git guard in `/hooks` before trusting it.
- Pi loads the local kit package. Search and confirmed system operations are separate tools. Set optional preferences in `pi-settings.json` and provider definitions in `pi-models.json`. Relinking preserves personal filters on managed package sources. Pi keeps replaced settings in the first free `.bak`, `.bak.1` or later numbered file.
- OpenCode uses a checksum-pinned release and the kit's Git guard in `$XDG_CONFIG_HOME/opencode/plugins/`. Supply optional preferences in `~/.config/bootstrap/opencode.json`. Sign in through OpenCode itself. Bootstrap never copies credentials. It preserves personal instructions and can add the kit through an extra `instructions` entry. It uses the available `opencode.json` or `opencode.jsonc` and preserves a personal model selection. If both files are personal or you edit a generated file, bootstrap leaves them in place. Check the effective settings with `opencode debug config --standalone`. Keep the output private.

## Uninstall

`./install.sh uninstall` signs gh out of every account (removing keyring tokens), stops Herdr
and tmux servers it started, and purges the system packages it installed. Then it removes its
blocks and links, restores backups, deletes caches
and directories it created, and deletes the bootstrap root. Packages and files that existed before
install are left alone, and so is a file you put in place of one of its links. Use `--yes` when not on a terminal.

Package removal comes first and never cascades: if something installed since depends on a
package, or the account can no longer run sudo, uninstall stops before changing anything else.
Any failure keeps `state.tsv`, so fixing the cause and rerunning finishes the job.

Uninstall cannot reach copies made by others with access to the machine, provider-side sessions,
or machine snapshots. On a machine you do not control, prefer short-lived or narrowly scoped
credentials. Uninstall preserves user-managed accounts, external worktrees and pre-existing configuration. Back up private data before purging the root.

## Local customization

Install reads optional `env.sh`, `bashrc`, `zshrc`, `gitconfig`, `pi-settings.json`, `pi-models.json`, `codex-config.toml`, `codex-persistent.config.toml`, `codex-hooks.json` and `opencode.json` files from `~/.config/bootstrap/`. JSON overlays merge into the corresponding defaults.

## Maintenance

- `scripts/pin NAME VERSION` moves a catalog entry to a new version and records its checksums. It
  refuses agent-kit, whose pin moves only through `scripts/pin-agent-kit`.
- `scripts/pin-agent-kit [--dry-run] [COMMIT]` opens the pull request that moves agent-kit's pin to
  COMMIT, a full commit on agent-kit's main (default: its current main). From a temporary worktree of
  `origin/main` it moves the agent-kit row of `catalog.tsv`,
  runs `scripts/validate`, pushes `agent/pin-agent-kit-<12-char sha>`, and prints the pull request's
  URL last. It exits 0 without a branch when `origin/main` already pins COMMIT, prints the URL of this
  repository's open pull request on that branch instead of opening another, exits 1 naming any other
  open pin pull request, exits 2 for a commit main does not reach, and never merges. `--dry-run` stops
  before the commit, prints the diff summary, and calls no GitHub API. Use it only for a requested pin update.
- `scripts/validate` runs static checks, the offline link and uninstall edge cases, the
  pin script tests, and the Pi configuration tests (needs Bun, shellcheck,
  Python, and jq).
- `tests/container.sh IMAGE root|user [install arguments...]` runs the install, rerun, doctor,
  and uninstall round-trip in a container and fails if HOME or the package list changed.
  `tests/roundtrip.sh` does the same on the current machine for a disposable account.
