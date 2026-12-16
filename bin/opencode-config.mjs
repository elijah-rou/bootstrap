import { existsSync, readFileSync } from "node:fs";

const [overlay, personal, extra] = process.argv.slice(2);
const object = data => data && typeof data === "object" && !Array.isArray(data);
const preferences = existsSync(overlay) ? JSON.parse(readFileSync(overlay, "utf8")) : {};
if (!object(preferences)) throw new Error("Expected an OpenCode settings object");
const defaults = { $schema: "https://opencode.ai/config.json", ...preferences };
let config = {};
if (existsSync(personal)) {
	try {
		const parse = globalThis.Bun?.JSONC?.parse ?? JSON.parse;
		config = parse(readFileSync(personal, "utf8"));
		if (!object(config)) throw new Error();
	} catch {
		console.error("Preserving existing OpenCode settings. Could not read the personal config.");
		config = { model: true, update: true };
	}
}
if (config.model || config.enabled_providers || config.disabled_providers) delete defaults.model;
if (config.update === undefined && config.autoupdate === undefined && defaults.update === undefined) defaults.update = "disable";
if (extra && !config.instructions?.includes?.(extra)) defaults.instructions = [...new Set([...(defaults.instructions ?? []), extra])];
console.log(JSON.stringify(defaults, null, 2));
