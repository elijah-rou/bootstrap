import { readFileSync, realpathSync, statSync } from "node:fs";
import { join } from "node:path";

const kit = realpathSync(process.argv[2]);
const { skills } = JSON.parse(readFileSync(join(kit, "package.json"), "utf8")).pi;
if (!Array.isArray(skills) || !skills.includes("./skills/verification") || new Set(skills).size !== skills.length) {
	throw new Error("Expected distinct Agent Kit skill directories including verification");
}
for (const entry of skills) {
	if (typeof entry !== "string" || !/^\.\/skills\/[a-z0-9]+(?:-[a-z0-9]+)*$/.test(entry)) {
		throw new Error("Invalid Agent Kit skill path");
	}
	const file = join(kit, entry, "SKILL.md");
	if (realpathSync(file) !== file || !statSync(file).isFile()) throw new Error("Invalid skill file " + file);
}
for (const entry of skills) console.log(entry.slice("./skills/".length));
