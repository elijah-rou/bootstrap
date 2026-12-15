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
- Keeps credentials, sessions, history, and caches in `~/.local/share/bootstrap/private`.
  Agents, gh, shell history, tmux sockets, and tool caches all point there.
- Adds marked blocks to `~/.bashrc`, the Bash login profile, and `~/.gitconfig`, and links Helix
  and git-ignore configuration. Existing files it would replace are moved to
  `*.bootstrap-backup`.
- Records each change in `~/.local/share/bootstrap/state.tsv`.

Rerunning `install.sh` converges: it updates to the pinned versions in `catalog.tsv` and
reinstalls recorded selections. The Pi and Claude Code CLIs are the exception: they release
often, so every run installs their newest version. Claude Code also updates itself between runs;
Pi changes only when `install.sh` runs. `install.sh link` reapplies only the configuration, offline.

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
./install.sh --languages rust go python --lsp rust-analyzer gopls basedpyright --tools zsh tmux
```

`./install.sh --help` lists every name. Selections are remembered.

Agents and Herdr are selections too: `--tools pi claude herdr`. Their instructions, skills, Pi
extensions, and Claude mods come from [agent-kit](https://github.com/elijah-rou/agent-kit), pinned
by commit in `catalog.tsv` and checked out once under `tools/agent-kit`. Pi loads it as a package;
Claude links from it, including its subagent roles (`claude/agents/*.md`, in pins
that have them) into its `agents/` directory. This repository keeps their configuration: `pi/`
(settings, models, routers, subagent definitions) and `claude/settings.json`.
Fresh Pi and Codex sessions default to GPT-6.3 Astra with medium reasoning on new installs.
Existing Codex configurations and Pi specialist model choices are preserved.
Select `--tools codex` for the CLI, instructions, roles, shared skills and hooks.
Existing unmanaged files in `$CODEX_HOME` (default `~/.codex`) take precedence.
Review the hooks with `/hooks`. Jev sends prompts for external classification only when
you opt in with `CODEX_JEV=1`. Model, login, permissions and sandbox settings stay yours.
When a new pin drops a file that a recorded link points to (agent-kit removing a skill), a run of
`install.sh` or `install.sh link` that otherwise succeeds removes that dangling link, restores what it
replaced, and drops its record. Links bootstrap did not record, and links whose target exists, stay.
Claude Code's configuration directory defaults to the private root, so uninstall also deletes its
macOS keychain login for that directory. agent-kit's locked dependencies are installed with Bun, and its `agentic` CLI
(rulesets, verdicts, the PR watcher) goes on `PATH`. `claude/settings.json` starts Claude Code in
`bypassPermissions` mode, as `--dangerously-skip-permissions` does: no permission prompts, though its hooks
still run. The settings also record that you accept that mode, so Claude Code does not ask. They run
Rex's SessionStart hook when `rex` is on `PATH`, with session naming off as a default `rex skill setup`
installs it, and do nothing otherwise.
Claude Code refuses that mode as root, so a root install leaves out the mode and its acceptance and keeps
the prompts. To keep prompts elsewhere, set `permissions.defaultMode` in
`~/.config/bootstrap/claude-settings.json` (see Local customization). To withdraw the recorded acceptance
as well, also set `"skipDangerousModePermissionPrompt": false` there. It also runs agent-kit's Jev task-class
hint on each prompt in a public repository; it never blocks a prompt. Before each Bash, Monitor, or
PowerShell call it runs agent-kit's git guard (`agentic/tools/git-guard`), the policy Pi's
`git-interceptor` extension applies: it refuses skipping git hooks, and publishing (push, merge, rebase,
`gh pr merge`, and the like) from subagents other than `autopilot-owner`. The hook runs the guard with
bootstrap's own Bun (`tools/bin/bun`), not one from Claude Code's `PATH`. It fails open when the guard
file is absent: with no agent-kit checkout (as after uninstall), or a pin or linked `BOOTSTRAP_AGENT_KIT`
checkout without `agentic/tools/git-guard/cli.ts`, it allows the call. It fails closed when the guard
runs and errors (bootstrap's Bun missing, a crash, or a run past its 5-second timeout): the hook exits
nonzero and sets `"onFailure": "block"`, which tells Claude Code to refuse the call. bootstrap's tests run
the rendered command as Claude Code would and check its output and exit status; they do not observe
Claude Code honoring `onFailure`. Before each Edit, MultiEdit, Write, or NotebookEdit it runs agent-kit's
skill reminder (`agentic/tools/skill-reminder`) the same way, which reminds a session, and each
subagent, on its first file edit to load agent-kit's `code-design` skill before editing code. It only
adds context, so it fails open: it has no `onFailure`, and an absent hook file allows the edit. At session start,
`bin/agent-kit-lag` warns in one line when the installed agent-kit is behind its `origin/main`; the
fix is a bootstrap pull request that bumps agent-kit's pin in `catalog.tsv`, which `scripts/pin-agent-kit`
opens. The hook reads only local refs;
at most hourly it refreshes `origin/main` in the background, so a newly merged commit shows from a
later session. A linked `BOOTSTRAP_AGENT_KIT` is not checked.
Set `BOOTSTRAP_AGENT_KIT` to a local agent-kit checkout to develop both
together. Most come from user-space
downloads; a few (C/C++ compilers, Elixir, clangd on Linux, tmux, zsh) need the system package
manager and therefore root, sudo, or Homebrew. Without those they are reported as unavailable.

On macOS, the claude selection also installs per-user LaunchAgents labeled
`io.github.elijah-rou.bootstrap.*` in `~/Library/LaunchAgents` and loads them into the login session:

- `watchdog` runs agent-kit's run watchdog (`skills/background-run/scripts/watchdog.ts scan`) every
  15 minutes through `bin/agent-kit-watchdog`, which does nothing while the pinned agent-kit lacks it.
- `claude-token` exists only when the keychain holds an item with service `claude-code-oauth`; install
  checks that the item exists and never reads it. At each login, `bin/claude-token-env` copies the item into
  launchd's user environment as `CLAUDE_CODE_OAUTH_TOKEN`, meant for apps started from the Dock, such as
  T3 Code, to pass to their Claude sessions. The value is never written to a file, but every process
  running as your user, including every GUI app and terminal started after login and their children,
  can read it, and any local account can see it in `launchctl setenv`'s arguments for the moment that
  command runs. An app started before the agent ran, such as a T3 Code that macOS reopens at login and
  that wins the race, needs one restart to see it. An item created later is picked up by the next
  `install.sh` or `install.sh link`; a changed item, at the next login. Deleting the item leaves the agent
  in place, and it then sets nothing. Uninstall boots both agents out, unsets the variable, and deletes
  the plists; the keychain item stays.

Install copies both programs into `tools/libexec` with mode 0755 and writes the plists with mode 0644
whatever the umask, since launchd refuses a group- or world-writable plist. The tests
(`tests/uninstall_edges.sh`) replace `launchctl` and `security` with recording stubs. They prove the
plists' contents, modes, and records, which `launchctl` and `security` calls install, rerun, and
uninstall make, and that `claude-token-env` passes the keychain value to `launchctl setenv` without
printing or writing it. They do not prove that launchd's environment on a real Mac carries the variable,
or that a T3 Code Claude session started afterward does; that is checked by hand on the Mac after
installing.

Language servers are found on `PATH` by Helix; `config/helix/languages.toml` holds the overrides.

## Uninstall

`./install.sh uninstall` signs gh out of every account (removing keyring tokens), stops Herdr
and tmux servers it started, and purges the system packages it installed. Then it removes its
blocks and links, unloads and deletes its macOS LaunchAgents, restores backups, deletes caches
and directories it created, and deletes the bootstrap root. Packages and files that existed before
install are left alone, and so is a file you put in place of one of its links. Use `--yes` when not on a terminal.

Package removal comes first and never cascades: if something installed since depends on a
package, or the account can no longer run sudo, uninstall stops before changing anything else.
Any failure keeps `state.tsv`, so fixing the cause and rerunning finishes the job.

Uninstall cannot reach copies made by others with access to the machine, provider-side sessions,
or machine snapshots. On a machine you do not control, prefer short-lived or narrowly scoped
credentials. A `CLAUDE_CONFIG_DIR` set before install, such as `~/.claude`, is used as is, so
Claude Code credentials there are not purged. Worktrees made with `piw` (under `~/piw-worktrees`) are your work and are kept.

## Local customization

Install reads optional files from `~/.config/bootstrap/`: `env.sh`, `bashrc`, `zshrc`,
`gitconfig`, `pi-settings.json`, `pi-models.json`, and `claude-settings.json` (merged over
`pi/settings.json`, `pi/models.json`, and `claude/settings.json`). The private dotfiles repository links its workstation additions there.

## Maintenance

- `scripts/pin NAME VERSION` moves a catalog entry to a new version and records its checksums. It
  refuses agent-kit, whose pin moves only through `scripts/pin-agent-kit`.
- `scripts/pin-agent-kit [--dry-run] [COMMIT]` opens the pull request that moves agent-kit's pin to
  COMMIT, a full commit on agent-kit's main (default: its current main). From a temporary worktree of
  `origin/main` it moves the agent-kit row of `catalog.tsv`, regenerates the body of
  `pi/agents/autopilot-owner.md` from agent-kit's `claude/agents/autopilot-owner.md` at COMMIT (keeping
  the Pi frontmatter and the Pi escalation line, and naming COMMIT in the file's generated-body line),
  runs `scripts/validate`, pushes `agent/pin-agent-kit-<12-char sha>`, and prints the pull request's
  URL last. It exits 0 without a branch when `origin/main` already pins COMMIT, prints the URL of this
  repository's open pull request on that branch instead of opening another, exits 1 naming any other
  open pin pull request, exits 2 for a commit main does not reach, and never merges. `--dry-run` stops
  before the commit, prints the diff summary, and calls no GitHub API. agent-kit landing runs call it
  once, after their last agent-kit merge (`.agents/automations/agent-kit-pin/`); `--help` lists the exit
  statuses and the last line each prints.
- `scripts/validate` runs static checks, the check that the Pi autopilot-owner role was generated from
  the pinned agent-kit (`scripts/check-agent-kit-role`), the offline link and uninstall edge cases, the
  agent-kit lag hook and pin script tests, and the Pi configuration tests (needs Bun, shellcheck,
  Python, and jq).
- `tests/container.sh IMAGE root|user [install arguments...]` runs the install, rerun, doctor,
  and uninstall round-trip in a container and fails if HOME or the package list changed.
  `tests/roundtrip.sh` does the same on the current machine for a disposable account.
