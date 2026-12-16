import { readdirSync, lstatSync, mkdirSync, readFileSync, readlinkSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { basename, dirname, join } from "node:path";
import { isDeepStrictEqual as same } from "node:util";
import { spawnSync } from "node:child_process";

const [root, home, platform] = process.argv.slice(2);
const state = join(root, "state.tsv");
const rows = readFileSync(state, "utf8").split("\n").filter(Boolean).map(line => line.split("\t"));
const remove = new Set();
const kit = join(root, "tools/agent-kit");
const privateHome = join(root, "private/claude");
const homes = new Set([privateHome]);
let managedClaude = false;
const stat = path => lstatSync(path, { throwIfNoEntry: false });
const link = path => stat(path)?.isSymbolicLink() ? readlinkSync(path) : "";
const read = path => JSON.parse(readFileSync(path, "utf8"));
const recovery = join(root, "private/retired");
const save = (path, value) => {
	const temp = path + ".new-" + process.pid;
	writeFileSync(temp, value, { mode: 0o600, flag: "wx" });
	renameSync(temp, path);
};

for (const [kind, path] of rows) {
	if (kind === "link" && basename(path) === "CLAUDE.md" && link(path) === kit + "/claude/CLAUDE.md") homes.add(dirname(path));
	if (kind === "own" && basename(path) === ".settings.json.rendered") homes.add(dirname(path));
}

function prune(settings, stamp) {
	const restored = { ...settings };
	const model = "claude-opus-5-5";
	if (stamp.model === "opus" && stamp.theme === "dark-daltonized" && stamp.modelSettings?.[model]?.effortLevel === "high") {
		for (const key of ["model", "theme"]) if (settings[key] === stamp[key]) delete restored[key];
		if (same(settings.modelSettings?.[model], stamp.modelSettings[model])) {
			delete restored.modelSettings[model];
			if (!Object.keys(restored.modelSettings).length) delete restored.modelSettings;
		}
	}
	for (const key of ["statusLine", "subagentPromptCacheTtl", "skipDangerousModePermissionPrompt"]) {
		if (same(settings[key], stamp[key])) delete restored[key];
	}
	for (const [name, keys] of Object.entries({
		env: ["CLAUDE_CODE_ENABLE_FUNCTION_HOOKS", "CLAUDE_CODE_EXPERIMENTAL_CODE_MODE"],
		enabledPlugins: ["cc-plugin-you-should-know@builtin"],
		permissions: ["defaultMode"],
	})) {
		if (!restored[name]) continue;
		for (const key of keys) if (same(restored[name][key], stamp[name]?.[key])) delete restored[name][key];
		if (!Object.keys(restored[name]).length) delete restored[name];
	}
	for (const [event, groups] of Object.entries(settings.hooks ?? {})) {
		const previous = (stamp.hooks?.[event] ?? []).flatMap(group => group.hooks);
		restored.hooks[event] = groups.map(group => ({ ...group, hooks: group.hooks.filter(hook =>
			!previous.some(old => same(old, hook) && [kit + "/", root + "/repo/bin/agent-kit-lag", "rex __internal session-start --agent claude"].some(key => old.command?.includes(key)))) }))
			.filter(group => group.hooks.length);
		if (!restored.hooks[event].length) delete restored.hooks[event];
	}
	if (restored.hooks && !Object.keys(restored.hooks).length) delete restored.hooks;
	return restored;
}

for (const dir of homes) {
	const target = join(dir, "settings.json");
	const stamp = join(dir, ".settings.json.rendered");
	if (!stat(stamp)?.isFile() || !readFileSync(stamp, "utf8").includes(kit + "/")) continue;
	managedClaude = true;
	if (stat(target)?.isFile()) {
		const previous = read(stamp);
		const restored = prune(read(target), previous);
		mkdirSync(recovery, { recursive: true, mode: 0o700 });
		writeFileSync(join(recovery, "settings-" + Date.now() + "-" + process.pid + "-" + remove.size + ".json"), readFileSync(target), { mode: 0o600, flag: "wx" });
		if (Object.keys(restored).length) save(target, JSON.stringify(restored, null, 2) + "\n");
		else rmSync(target);
	}
	rmSync(stamp);
	for (const row of rows) {
		if (row[0] === "own" && [stamp, target, target + ".bak"].includes(row[1])) remove.add(row);
	}
}

function unlinkManaged(path, backup = "-") {
	rmSync(path);
	if (backup !== "-" && stat(backup) && !stat(path)) renameSync(backup, path);
}

for (const row of rows) {
	const [kind, path, backup] = row;
	if (managedClaude && kind === "own" && basename(path) === "claude-cli-nodejs") remove.add(row);
	if (managedClaude && kind === "select" && path === "tools" && backup === "claude") remove.add(row);
	if (kind === "own" && basename(path) === "pi" && rows.some(([k, p]) => k === "link" && p === join(path, "web-search.json"))) remove.add(row);
	if (kind !== "link") continue;
	const dest = link(path);
	const router = ["strategy-router.json", "profile-router.json"].includes(basename(path)) && dest === join(root, "repo/pi", basename(path));
	if (router || (basename(path) === "ignore" && dest === root + "/repo/config/gitignore") ||
		[...homes].some(dir => path.startsWith(dir + "/") && (dest.startsWith(kit + "/claude/") || dest.startsWith(kit + "/skills/")))) {
		unlinkManaged(path, backup);
		remove.add(row);
	}
}

for (const name of ["piw", "pi-workspace"]) {
	const path = join(root, "tools/bin", name);
	if (link(path) === root + "/repo/bin/pi-workspace") unlinkManaged(path);
}
if (stat(privateHome)?.isDirectory()) {
	for (const slot of ["", "skills", "agents"]) {
		const dir = join(privateHome, slot);
		if (!stat(dir)?.isDirectory()) continue;
		for (const entry of readdirSync(dir)) {
			const path = join(dir, entry);
			if (link(path).startsWith(kit + "/")) unlinkManaged(path);
		}
	}
}

const domain = "gui/" + process.getuid();
function launch(...args) {
	return spawnSync("launchctl", args, { stdio: "ignore" }).status;
}
for (const row of [...rows].reverse()) {
	const [kind, path] = row;
	if (kind === "agent" && ["watchdog", "claude-token"].some(name => path === join(home, "Library/LaunchAgents/io.github.elijah-rou.bootstrap." + name + ".plist"))) {
		const label = domain + "/" + basename(path, ".plist");
		if (stat(path)?.isFile() && readFileSync(path, "utf8").includes(root + "/tools/libexec/")) {
			if (platform === "darwin-arm64" && launch("bootout", label) !== 0 && launch("print", label) === 0) throw new Error("Could not stop " + label);
			rmSync(path);
		}
		remove.add(row);
	}
	if (kind === "launchenv" && path === "CLAUDE_CODE_OAUTH_TOKEN") {
		if (platform === "darwin-arm64" && launch("unsetenv", path) !== 0) throw new Error("Could not clear recorded login environment");
		remove.add(row);
	}
}
for (const name of ["agent-kit-watchdog", "claude-token-env"]) {
	const file = join(root, "tools/libexec", name);
	if (stat(file)?.isFile()) rmSync(file);
}

if (remove.size) save(state, rows.filter(row => !remove.has(row)).map(row => row.join("\t") + "\n").join(""));
