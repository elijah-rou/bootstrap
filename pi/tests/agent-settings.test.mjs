import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";

const helper = fileURLToPath(new URL("../../bin/agent-settings.mjs", import.meta.url));

for (const previous of [undefined, "/kit", { source: "/kit", extensions: ["old"] }]) {
	test("preserve Pi filters across two renders with " + JSON.stringify(previous), () => {
		const dir = mkdtempSync(join(tmpdir(), "pi-merge-"));
		try {
			const target = join(dir, "settings.json");
			const stamp = join(dir, ".settings.json.rendered");
			const rendered = join(dir, "next.json");
			const write = (path, value) => writeFileSync(path, JSON.stringify(value));
			const read = path => JSON.parse(readFileSync(path, "utf8"));
			const kit = { source: "/kit", extensions: [], skills: ["verification"] };
			const other = { source: "/personal", themes: [] };
			const original = { custom: true, packages: [kit, other] };
			const next = { defaultThinkingLevel: "high", packages: ["/kit"] };
			if (previous) write(stamp, { packages: [previous] });
			write(target, original);
			write(rendered, next);
			write(target + ".bak", "saved");
			symlinkSync(target, target + ".bak.1");
			const run = () => execFileSync("node", [helper, rendered, target, stamp]);
			run();
			assert.deepEqual(read(target), { ...next, ...original });
			assert.deepEqual(read(stamp), next);
			assert.equal(read(target + ".bak"), "saved");
			assert.deepEqual(read(target + ".bak.2"), original);
			const files = readdirSync(dir);
			run();
			assert.deepEqual(read(target), { ...next, ...original });
			assert.deepEqual(readdirSync(dir), files);
		} finally {
			rmSync(dir, { recursive: true, force: true });
		}
	});
}
