import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { cpSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { runInNewContext } from 'node:vm';

const root = new URL('../../', import.meta.url);
const shared = {};
runInNewContext(readFileSync(new URL('site/assets/shared.js', root), 'utf8'), shared);
const { readReleaseMetadata } = shared.FlClashSite;

const siteUrl = 'https://example.com/FlClash/';
const changelog = '# Changelog\n\n## v1.3.0-beta.1 (2026-11-10)\n\nBeta entry\n\n## v1.2.3 (2026-11-01)\n\nStable entry\n';
function render(t, release) {
  const out = mkdtempSync(join(tmpdir(), 'flclash-site-test-'));
  t.after(() => rmSync(out, { recursive: true, force: true }));
  cpSync(new URL('site/', root), out, { recursive: true });
  writeFileSync(join(out, 'CHANGELOG.md'), changelog);
  if (release !== null) writeFileSync(join(out, 'release.json'), release);
  execFileSync(process.execPath, [fileURLToPath(new URL('tool/render_site.mjs', root)), out, siteUrl]);
  return {
    en: readFileSync(join(out, 'index.html'), 'utf8'),
    zh: readFileSync(join(out, 'zh', 'index.html'), 'utf8'),
    sitemap: readFileSync(join(out, 'sitemap.xml'), 'utf8'),
  };
}

test('site renders both languages and falls back to the stable changelog with malformed metadata', (t) => {
  for (const release of [null, '{bad json', '{"tag":"unrecognized"}']) {
    const { en, zh, sitemap } = render(t, release);
    assert.match(en, /<html lang="en"/);
    assert.match(zh, /<html lang="zh-CN"/);
    assert.match(zh, /src="\.\.\/assets\/app\.js"/);
    assert.match(zh, /zh\/"[^>]*>/);
    assert.match(en, /"softwareVersion":"1\.2\.3"/);
    assert.match(zh, /"softwareVersion":"1\.2\.3"/);
    assert.doesNotMatch(en, /data-count=/);
    assert.match(sitemap, /<lastmod>2026-11-01<\/lastmod>/);
  }
});

test('site prefers valid release metadata over fallback in both languages', (t) => {
  const { en, zh, sitemap } = render(t, '{"tag":"v1.2.4","publishedAt":"2026-11-20T13:00:00Z","stars":42}');
  for (const page of [en, zh]) {
    assert.match(page, /"softwareVersion":"1\.2\.4"/);
    assert.match(page, /data-count="42"/);
  }
  assert.match(sitemap, /<lastmod>2026-11-20<\/lastmod>/);
});

test('metadata parser rejects bad tags and safely handles incomplete optional fields', () => {
  assert.equal(readReleaseMetadata('{"tag":42}'), null);
  assert.equal(readReleaseMetadata('{"tag":"v1.2.3/other"}'), null);
  const partial = readReleaseMetadata('{"tag":"v1.2.3","publishedAt":"2026-02-30","assets":{},"stars":-1}');
  assert.equal(partial.date, '');
  assert.equal(partial.assets, null);
  assert.equal(partial.stars, null);
  const digest = 'sha256:' + 'b'.repeat(64);
  const result = readReleaseMetadata(JSON.stringify({
    tag: 'v1.2.3',
    assets: [null, { name: 'FlClash-1.2.3.apk', size: 123, digest }, { name: 'incomplete.zip', size: -1, digest: {} }],
  }));
  assert.equal(result.assets.size, 2);
  assert.equal(result.assets.get('FlClash-1.2.3.apk').size, 123);
  assert.equal(result.assets.get('FlClash-1.2.3.apk').digest, digest);
  assert.equal(result.assets.get('incomplete.zip').size, null);
  assert.equal(result.assets.get('incomplete.zip').digest, null);
});
