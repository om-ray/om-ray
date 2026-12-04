import { test } from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const here = new URL("./", import.meta.url);
const jsonc = (url) => JSON.parse(fs.readFileSync(url, "utf8").replace(/^\s*\/\/.*$/gm, ""));
const rules = fs.readdirSync(here).filter((f) => f.endsWith(".cjs")).sort();
const ruleTests = fs.readFileSync(new URL("rules.test.mjs", here), "utf8");

test("every rule in lint-rules/ runs in npm run lint and in the fixture config", () => {
  const root = jsonc(new URL("../.markdownlint-cli2.jsonc", here));
  const fixtures = jsonc(new URL("fixtures/.markdownlint-cli2.jsonc", here));
  assert.deepEqual(root.customRules.map((p) => p.replace("./lint-rules/", "")).sort(), rules);
  assert.deepEqual(fixtures.customRules.map((p) => p.replace("../", "")).sort(), rules);
  for (const file of rules) {
    const name = require(`./${file}`).names[0];
    assert.equal(fixtures.config[name], true, `fixtures config turns on ${name}`);
  }
});

test("every rule in lint-rules/ has a fixture case in rules.test.mjs", () => {
  for (const file of rules) {
    const name = require(`./${file}`).names[0];
    assert.match(ruleTests, new RegExp(`test\\("${name} `), `rules.test.mjs has a test for ${name}`);
  }
});
