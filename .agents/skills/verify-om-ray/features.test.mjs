import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";

const dir = new URL("./features/", import.meta.url);
const featureFiles = fs.readdirSync(dir).filter((f) => f.endsWith(".md"));
const charterLine = /^[a-z0-9-]+\|aside-(1440|390)\|[a-z-]+\|\S.*$/;

const charters = (file) => {
  const text = fs.readFileSync(new URL(file, dir), "utf8");
  const block = /## Charters\s+```text\n([\s\S]*?)```/.exec(text);
  assert.ok(block, `${file} has a Charters section with a text block`);
  return block[1].split("\n").filter((line) => line.trim());
};

test("every charter is slug|aside-1440 or aside-390|persona|charter, with unique slugs", () => {
  const slugs = new Set();
  for (const file of featureFiles) {
    const lines = charters(file);
    assert.ok(lines.length > 0, `${file} has at least one charter`);
    for (const line of lines) {
      assert.match(line, charterLine, `${file}: ${line}`);
      const slug = line.split("|")[0];
      assert.ok(!slugs.has(slug), `charter slug ${slug} is used twice`);
      slugs.add(slug);
    }
  }
});
