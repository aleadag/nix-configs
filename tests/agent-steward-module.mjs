import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { spawnSync } from "node:child_process";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";
const f = JSON.parse(readFileSync(process.argv[2], "utf8"));
assert.ok(statSync(`${f.stopPlugin}/run.sh`).isFile());
assert.ok(statSync(`${f.realPackagedRecover}/run.sh`).isFile());
assert.ok(readFileSync(`${f.realStopPlugin}/run.sh`, "utf8").includes(`${f.realPackagedRecover}/run.sh`));
assert.equal(statSync(`${f.stopPlugin}/herdr-plugin.toml`).mode & 0o111, 0);
assert.match(readFileSync(`${f.stopPlugin}/herdr-plugin.toml`, "utf8"), /min_herdr_version/);
assert.ok(readFileSync(`${f.stopPlugin}/run.sh`, "utf8").includes(`${f.packagedRecover}/run.sh`));
assert.doesNotMatch(readFileSync(`${f.stopPlugin}/run.sh`, "utf8"), /AGENT_STEWARD_HERDR_ADAPTER/);
assert.doesNotMatch(readFileSync(`${f.stopPlugin}/run.sh`, "utf8"), /sessionVariables/);
assert.equal(readFileSync(`${f.stopPlugin}/herdr-plugin.toml`, "utf8"),
  readFileSync(`${f.upstreamRecover}/herdr-plugin.toml`, "utf8"));
const root = mkdtempSync(join(tmpdir(), "steward-plugin-wrapper-"));
const syntheticKey = "synthetic-wrapper-key";
try {
  writeFileSync(join(root, "synthetic secret.key"), syntheticKey, { mode: 0o600 });
  for (const command of ["event"]) {
    const result = spawnSync(`${f.stopPlugin}/run.sh`, [command], {
      cwd: root, env: {}, encoding: "utf8", timeout: 5000,
    });
    assert.equal(result.status, 0, result.stderr);
    assert.equal(result.stdout, `\n${command}\n`);
  }
  const rejected = spawnSync(`${f.stopPlugin}/run.sh`, ["invalid"], {
    cwd: root, env: {}, encoding: "utf8", timeout: 5000,
  });
  assert.equal(rejected.status, 2);
  assert.equal(rejected.stdout, "");
  assert.doesNotMatch(readFileSync(`${f.stopPlugin}/run.sh`, "utf8"), new RegExp(syntheticKey));
} finally {
  rmSync(root, { recursive: true, force: true });
}
const read = p => readFileSync(p, "utf8");
// Only the dedicated option controls approval; CLI settings pass through unchanged.
assert.deepEqual(JSON.parse(read(f.approvalEnabledJson)), { auto_approve: true });
assert.deepEqual(JSON.parse(read(f.approvalDisabledJson)), { auto_approve: false });
assert.deepEqual(JSON.parse(read(f.approvalMissingJson)), { auto_approve: false });
const original = JSON.parse(read(f.defaultJson));
assert.equal(Object.hasOwn(original, "auto_approve"), false);
assert.deepEqual(JSON.parse(read(f.approvalEnabledCliJson)), original);
assert.deepEqual(JSON.parse(read(f.passthroughJson)), { ...original, auto_approve: true });
assert.deepEqual(JSON.parse(read(f.passthroughApprovalJson)), { auto_approve: false });
const packagedConfig = JSON.parse(read(f.packagedConfig));
const { ConfigSchema } = await import(pathToFileURL(f.packagedContracts).href);
assert.doesNotThrow(() => ConfigSchema.parse(packagedConfig));
assert.deepEqual(original.quota_buckets, [
  { bucket: "codex", auth_source: "pi" },
  { bucket: "antigravity" },
]);
assert.equal(Object.hasOwn(original, "tools"), false);
assert.equal(Object.hasOwn(original, "candidates"), false);
if (f.legacySchema) {
  const { tools, candidates, ...settings } = packagedConfig;
  const { quota_buckets: _buckets, ...expected } = original;
  assert.deepEqual(settings, expected);
  assert.deepEqual(tools, ["pi", "agy"]);
  assert.deepEqual(candidates.map(candidate => candidate.quota_bucket), ["pi_codex", "antigravity"]);
  assert.deepEqual(candidates.map(candidate => candidate.quota_pool), ["primary", "gemini"]);
  assert.deepEqual(candidates.map(candidate => candidate.model), ["quota-only-pi_codex", "quota-only-antigravity"]);
} else {
  assert.deepEqual(packagedConfig, original);
}
const changed = JSON.parse(read(f.overrideJson));
const expected = structuredClone(original);
expected.thresholds.risky = 0.7;
expected.quota_buckets = [{ bucket: "xai" }];
assert.deepEqual(changed, expected);
const expectedPartial = structuredClone(original);
expectedPartial.thresholds.risky = 0.8;
assert.deepEqual(JSON.parse(read(f.partialJson)), expectedPartial);
assert.doesNotMatch(read(f.defaultWrapper), /--config/);
assert.doesNotMatch(read(f.overrideWrapper), /--config/);
assert.notEqual(f.defaultJson, f.overrideJson);
assert.doesNotMatch(f.piModule, /skills\.agent-steward\s*=/);
assert.match(f.stewardModule, /skills\.agent-steward\s*=/);
assert.match(f.defaultModule, /\.\/agent-steward(?:\s|$)/);
assert.deepEqual(
  [f.newModule, f.newConfig, f.newWrapper, f.oldModule, f.oldConfig, f.oldWrapper],
  [true, true, true, false, false, false]
);
assert.doesNotMatch(f.stewardModule, /import \.\/wrapper\.nix/);
assert.match(f.stewardModule, /import \.\/config\.nix/);
assert.match(f.sopsModule, /defaultSopsFile\s*=/); // existing production default retained, no secret contents read
assert.match(f.stewardModule, /systemd\.user\.timers\.agent-steward-quota-refresh/);
assert.match(f.stewardModule, /quota refresh/);
assert.match(f.stewardModule, /OnCalendar = "\*:0\/15"/);
assert.doesNotMatch(f.stewardModule, /temp\/config|readFile.*secret|launchd|sessionVariables/);
assert.doesNotMatch(readFileSync(`${f.stopPlugin}/run.sh`, "utf8"), /TYPESAFE_API_KEY_FILE/);
assert.doesNotMatch(f.stewardModule, /--set AGENT_STEWARD_HERDR_ADAPTER/);
assert.doesNotMatch(f.stewardModule, /TYPESAFE_API_KEY\s*=\s/);
assert.ok(["x86_64-linux", "aarch64-linux", "aarch64-darwin"].includes(f.system));
