import { mkdtemp, rm, writeFile } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, describe, expect, it } from "vitest";
import { main } from "../src/cli.js";

/**
 * CLI skeleton checks (NFR-020..022): the entrypoint runs offline against
 * the mock gateway, labels mock mode, and fails loudly on bad input.
 * Fixtures are written to a temp directory; `cases/` ships no real sets.
 */
const tempDirs: string[] = [];

async function casesDirWith(files: Record<string, string>): Promise<string> {
  const dir = await mkdtemp(join(tmpdir(), "envoy-eval-"));
  tempDirs.push(dir);
  for (const [name, content] of Object.entries(files)) {
    await writeFile(join(dir, name), content, "utf8");
  }
  return dir;
}

afterEach(async () => {
  await Promise.all(
    tempDirs.splice(0).map((dir) => rm(dir, { recursive: true, force: true })),
  );
});

function capture(): { lines: string[]; write: (line: string) => void } {
  const lines: string[] = [];
  return { lines, write: (line) => lines.push(line) };
}

describe("eval CLI", () => {
  it("exits 0 with an explicit no-cases skeleton message", async () => {
    const dir = await casesDirWith({});
    const { lines, write } = capture();
    const code = await main([], write, { casesDir: dir });
    expect(code).toBe(0);
    expect(lines.join("\n")).toContain("not a release gate result");
    expect(lines.join("\n")).toContain("No evaluation cases found");
    expect(lines.join("\n")).toContain("total=0 passed=0 failed=0");
  });

  it("runs a JSON case file and reports the pass", async () => {
    const dir = await casesDirWith({
      "smoke.json": JSON.stringify({
        id: "feat003-smoke",
        featureId: "FEAT-003",
        messages: [{ role: "user", content: "hello" }],
      }),
    });
    const { lines, write } = capture();
    const code = await main([], write, { casesDir: dir });
    expect(code).toBe(0);
    expect(lines.join("\n")).toContain("PASS FEAT-003 feat003-smoke");
    expect(lines.join("\n")).toContain("total=1 passed=1 failed=0");
  });

  it("fails loudly on a malformed case file", async () => {
    const dir = await casesDirWith({ "broken.json": "{not json" });
    const { lines, write } = capture();
    const code = await main([], write, { casesDir: dir });
    expect(code).toBe(1);
    expect(lines.join("\n")).toContain("broken.json");
  });

  it("rejects unknown flags with a usage exit code", async () => {
    const { lines, write } = capture();
    const code = await main(["--nope"], write, { casesDir: "/nonexistent" });
    expect(code).toBe(2);
    expect(lines.join("\n")).toContain("unknown argument --nope");
  });
});
