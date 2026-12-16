import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import test from "node:test";

const piRoot = new URL("../", import.meta.url);

async function readPiFile(relativePath) {
	const contents = await readFile(new URL(relativePath, piRoot), "utf8");
	assert.ok(contents.length > 0, `${relativePath} must not be empty`);
	return contents;
}

test("Pi leaves model choice to the client or workstation and has no specialist routing", async () => {
    const settings = JSON.parse(await readPiFile("settings.json"));
    for (const key of ["defaultModel", "defaultProvider", "defaultThinkingLevel"]) {
        assert.equal(settings[key], undefined);
    }
    assert.equal(settings.subagents, undefined);
    assert.ok(settings.packages.includes("@AGENT_KIT@"));
    for (const entry of settings.packages) {
        assert.doesNotMatch(entry, /localhost|\/home\/|\/Users\/|router|pi-subagents|pi-effort|pi-sub-limits/);
        assert.match(entry, /^(?:@AGENT_KIT@|git:.*@[a-f0-9]{40}|npm:.*@\d+\.\d+\.\d+)$/);
    }
});
