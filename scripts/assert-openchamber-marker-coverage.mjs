#!/usr/bin/env node
// Every change on the pinned OpenChamber fork tag has an entry in
// packages/openchamber/markers.json, and every entry names a change on it.
//
// The patch queue enforced this by listing patches/*.patch; the fork keeps
// its changes as commits, which the pinned source does not carry, so the
// flake checks cannot see them. This script reads them from the fork: it
// takes the tag from the openchamber input in flake.nix, fetches only the
// commits above the release tag it is built on (a shallow, treeless fetch
// excluding v<release>, a few hundred kilobytes), and compares their
// <type>(<slug>): subjects with the manifest. `just check` runs it, so a new
// change cannot reach a jkpkgs pull request unclassified.
//
// Usage: node scripts/assert-openchamber-marker-coverage.mjs [--repo <git url or path>]
//   --repo defaults to the fork over SSH, which needs read access to it.
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const repoAt = args.indexOf('--repo');
const forkUrl = repoAt >= 0 ? args[repoAt + 1] : 'ssh://forgejo@git.jeremyk.net/jeremy/openchamber.git';

const flake = fs.readFileSync(path.join(repoRoot, 'flake.nix'), 'utf8');
const pin = /jeremy\/openchamber\.git\?ref=refs\/tags\/(jk\/v(\d+\.\d+\.\d+)-\d+)&/.exec(flake);
if (!pin) {
  console.error('error: flake.nix pins no jk/v<release>-<n> tag for openchamber');
  process.exit(1);
}
const [, tag, release] = pin;

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'openchamber-markers-'));
let subjects;
try {
  const git = (...a) => execFileSync('git', a, { cwd: scratch, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  git('init', '--quiet', '--bare');
  git('fetch', '--quiet', '--no-tags', '--filter=tree:0', `--shallow-exclude=refs/tags/v${release}`, forkUrl, `refs/tags/${tag}`);
  subjects = git('log', '--format=%s', 'FETCH_HEAD').split('\n').filter(Boolean);
} catch (error) {
  console.error(`error: cannot read the commits of ${tag} above v${release} from ${forkUrl}: ${error.stderr?.toString().trim() || error.message}`);
  process.exit(1);
} finally {
  fs.rmSync(scratch, { recursive: true, force: true });
}

const failures = [];
const slugs = [];
for (const subject of subjects) {
  if (/^(fixup|squash|amend)! /.test(subject)) {
    failures.push(`${tag} carries an unfolded fixup: ${subject}`);
    continue;
  }
  const match = /^[a-z]+\(([a-z0-9-]+)\): /.exec(subject);
  if (!match) failures.push(`${tag} has a commit without a <type>(<slug>): subject: ${subject}`);
  else slugs.push(match[1]);
}
if (!slugs.length) failures.push(`${tag} has no changes above v${release}, which a fork tag never has`);

const manifest = JSON.parse(fs.readFileSync(path.join(repoRoot, 'packages/openchamber/markers.json'), 'utf8'));
const listed = new Set((manifest.changes ?? []).map((entry) => entry.change));
for (const slug of slugs) {
  if (!listed.has(slug)) failures.push(`${slug} is on ${tag} but has no entry in packages/openchamber/markers.json; classify it (client with markers, or server, desktop, logic, tooling with why)`);
}
for (const change of listed) {
  if (!slugs.includes(change)) failures.push(`markers.json lists ${change}, which is not a change on ${tag}; drop the entry`);
}

if (failures.length) {
  for (const failure of failures) console.error(`error: ${failure}`);
  process.exit(1);
}
console.log(`openchamber marker coverage: ${slugs.length} changes on ${tag}, each classified`);
