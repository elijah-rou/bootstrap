import { constants, copyFileSync, existsSync, lstatSync, mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { isDeepStrictEqual as same } from "node:util";

const [rendered, target, stamp] = process.argv.slice(2);
const read = path => existsSync(path) ? JSON.parse(readFileSync(path, "utf8")) : {};
const old = read(stamp);
const user = read(target);
const next = read(rendered);
const object = value => value && typeof value === "object" && !Array.isArray(value);
const source = item => typeof item === "string" ? item : item.source;

function update(previous, current, wanted) {
	if (current === undefined || same(previous, current)) return wanted;
	if (!object(current) || (wanted !== undefined && !object(wanted))) return current;
	const keys = new Set([...Object.keys(previous ?? {}), ...Object.keys(current), ...Object.keys(wanted ?? {})]);
	const values = [];
	for (const key of keys) {
		const value = update(previous?.[key], current[key], wanted?.[key]);
		if (value !== undefined) values.push([key, value]);
	}
	return values.length || wanted ? Object.fromEntries(values) : undefined;
}

function save(path, contents) {
	const temp = path + ".new-" + process.pid;
	writeFileSync(temp, JSON.stringify(contents, null, 2) + "\n", { mode: 0o600, flag: "wx" });
	renameSync(temp, path);
}

function backup(file) {
	for (let i = 0; ; i++) {
		const name = file + ".bak" + (i ? "." + i : "");
		try {
			copyFileSync(file, name, constants.COPYFILE_EXCL);
			return;
		} catch (error) {
			if (error.code !== "EEXIST") throw error;
		}
	}
}

const result = update(old, user, next);
if (next.packages) {
	const previous = new Map((old.packages ?? []).map(item => [source(item), item]));
	const current = new Map((user.packages ?? []).map(item => [source(item), item]));
	const managed = next.packages.map(item => {
		const key = source(item);
		const local = current.get(key);
		const prior = previous.get(key);
		if (!object(local) || same(local, prior)) return item;
		const bare = { source: key };
		return update(object(prior) ? prior : bare, local, object(item) ? item : bare);
	});
	const keep = (user.packages ?? []).filter(item => !previous.has(source(item)) && !next.packages.some(x => source(x) === source(item)));
	result.packages = [...managed, ...keep];
	if (old.subagents && !next.subagents) delete result.subagents;
	const agent = dirname(target);
	for (const pkg of previous.keys()) {
		const match = /^git:github\.com\/elijah-rou\/(pi-(?:subagents|sub-limits|effort|unveil))@[0-9a-f]{40}$/.exec(pkg);
		const name = match?.[1] ?? (pkg === "npm:@lolipopshock/pi-clm@1.0.0" ? "pi-clm" : undefined);
		if (!name || result.packages.some(item => source(item).includes("/" + name + "@") || source(item).endsWith("/" + name))) continue;
		const path = match ? join(agent, "git/github.com/elijah-rou", name) : join(agent, "npm/node_modules/@lolipopshock", name);
		const retired = join(agent, "..", "retired");
		if (!match && existsSync(join(agent, "npm/package.json"))) {
			const file = join(agent, "npm/package.json");
			if (!lstatSync(file).isFile()) continue;
			const manifest = read(file);
			const dependency = "@lolipopshock/pi-clm";
			if (manifest.dependencies?.[dependency] !== "1.0.0") continue;
			delete manifest.dependencies[dependency];
			save(file, manifest);
		}
		if (existsSync(path)) {
			mkdirSync(retired, { recursive: true, mode: 0o700 });
			renameSync(path, join(retired, name + "-" + Date.now()));
		}
	}
}
if (!same(result, user) || !existsSync(target)) {
	if (existsSync(target)) backup(target);
	save(target, result);
}
if (!same(old, next) || !existsSync(stamp)) save(stamp, next);
