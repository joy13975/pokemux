import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';
import { startUpdateChecker } from '../update-check.mjs';

function git(cwd, ...args) {
  return execFileSync('git', ['-C', cwd, ...args], { encoding: 'utf8' }).trim();
}

async function fixture(t) {
  const root = await mkdtemp(join(tmpdir(), 'pokemux-updates-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const origin = join(root, 'origin.git'), source = join(root, 'source'), checkout = join(root, 'checkout');
  git(root, 'init', '--bare', '--initial-branch=stable', origin);
  git(root, 'clone', origin, source);
  const commit = async (dir, file, message) => {
    await writeFile(join(dir, file), message);
    git(dir, 'add', file);
    git(dir, '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-m', message);
    return git(dir, 'rev-parse', 'HEAD');
  };
  const initial = await commit(source, 'base', 'First build');
  git(source, 'push', 'origin', 'stable');
  git(root, 'clone', origin, checkout);
  return { source, checkout, initial, commit };
}

test('checks the tracked origin branch, preserves the checkout, and detects a local update until restart', async t => {
  const { source, checkout, initial, commit } = await fixture(t);
  git(source, 'switch', '-c', 'testers');
  git(source, 'push', 'origin', 'testers');
  git(checkout, 'fetch', 'origin');
  git(checkout, 'switch', '-c', 'phone-build', '--track', 'origin/testers');
  const checker = await startUpdateChecker(checkout);
  assert.equal(checker.running, initial);
  const revision = await commit(source, 'next', 'Improve the terminal');
  git(source, 'push', 'origin', 'testers');
  const available = await checker.check();
  assert.deepEqual(available.origin, { state: 'ahead', ref: 'refs/heads/testers', revision, commits: 1, subjects: ['Improve the terminal'] });
  assert.equal(available.local, initial);
  assert.equal(git(checkout, 'rev-parse', 'HEAD'), initial);
  assert.equal(git(checkout, 'rev-parse', 'origin/testers'), initial);
  assert.equal(git(checkout, 'status', '--porcelain'), '');
  git(checkout, 'merge', '--ff-only', revision);
  const installed = await checker.check();
  assert.equal(installed.local, revision);
  assert.equal(installed.running, initial);
  assert.equal(installed.origin.state, 'current');
  assert.equal((await startUpdateChecker(checkout)).running, revision);
});

test('uses origin HEAD without tracking, distinguishes divergence and works offline for local changes', async t => {
  const { source, checkout, initial, commit } = await fixture(t);
  git(checkout, 'switch', '-c', 'offline');
  const checker = await startUpdateChecker(checkout);
  const local = await commit(checkout, 'mine', 'Local change');
  const remote = await commit(source, 'theirs', 'Remote change');
  git(source, 'push', 'origin', 'stable');
  const result = await checker.check();
  assert.equal(result.local, local);
  assert.deepEqual(result.origin, { state: 'diverged', ref: 'HEAD', revision: remote, commits: 1 });
  git(checkout, 'remote', 'set-url', 'origin', '../missing-origin');
  const offline = await (await startUpdateChecker(checkout)).check();
  assert.equal(offline.origin.state, 'unreachable');
  assert.equal(offline.local, local);
  assert.equal(offline.running, local);
  assert.equal(checker.running, initial);
});

test('subscribers get a fresh status every five minutes without waiting for the check cache, and nothing runs once the last one leaves', async t => {
  t.mock.timers.enable({ apis: ['setInterval'] });
  const { source, checkout, initial, commit } = await fixture(t);
  const checker = await startUpdateChecker(checkout);
  assert.equal((await checker.check()).origin.state, 'current');
  const statuses = [], pending = () => new Promise(resolve => { const poll = () => statuses.length ? resolve() : setTimeout(poll, 10); poll(); });
  const leave = checker.subscribe(status => statuses.push(status));
  const revision = await commit(source, 'next', 'Improve the terminal');
  git(source, 'push', 'origin', 'stable');
  t.mock.timers.tick(5 * 60 * 1000);
  await pending();
  assert.deepEqual(statuses[0].origin, { state: 'ahead', ref: 'refs/heads/stable', revision, commits: 1, subjects: ['Improve the terminal'] });
  assert.equal(statuses[0].running, initial);
  leave();
  statuses.length = 0;
  t.mock.timers.tick(10 * 60 * 1000);
  await new Promise(resolve => setTimeout(resolve, 100));
  assert.equal(statuses.length, 0);
});

test('the status says whether this process would come back after a restart', async t => {
  const { checkout } = await fixture(t);
  assert.equal((await (await startUpdateChecker(checkout, { supervised: true })).check()).canRestart, true);
  assert.equal((await (await startUpdateChecker(checkout, { supervised: false })).check()).canRestart, false);
});

test('applying fast-forwards to the origin commit the status showed and installs only when the dependencies changed', async t => {
  const { source, checkout, commit } = await fixture(t);
  const installs = [], install = async cwd => { installs.push(cwd); };
  const checker = await startUpdateChecker(checkout, { supervised: true, install });
  await commit(source, 'next', 'Improve the terminal');
  git(source, 'push', 'origin', 'stable');
  const target = await commit(source, 'more', 'Tidy the dock');
  git(source, 'push', 'origin', 'stable');
  await checker.apply();
  assert.equal(git(checkout, 'rev-parse', 'HEAD'), target);
  assert.deepEqual(installs, [], 'no dependency file changed');
  assert.equal((await checker.check()).running, checker.running, 'the running build is still the old one until the restart');

  const lock = await commit(source, 'package-lock.json', 'Add a dependency');
  git(source, 'push', 'origin', 'stable');
  await checker.apply();
  assert.equal(git(checkout, 'rev-parse', 'HEAD'), lock);
  assert.deepEqual(installs, [checkout], 'a changed lockfile since the running build is installed');
});

test('a checkout that was updated by hand is installed and restarted without another pull', async t => {
  const { source, checkout, commit } = await fixture(t);
  const installs = [], checker = await startUpdateChecker(checkout, { supervised: true, install: async cwd => { installs.push(cwd); } });
  const revision = await commit(source, 'package.json', 'Add a dependency');
  git(source, 'push', 'origin', 'stable');
  git(checkout, 'pull', '--ff-only', 'origin', 'stable');
  await checker.apply();
  assert.deepEqual(installs, [checkout]);
  assert.equal(git(checkout, 'rev-parse', 'HEAD'), revision);
});

test('applying refuses when there is nothing to apply, when the branches differ, or when the checkout has changes in the way', async t => {
  const { source, checkout, commit } = await fixture(t);
  const checker = await startUpdateChecker(checkout, { supervised: true, install: async () => {} });
  await assert.rejects(checker.apply(), /already running the latest/);
  await commit(checkout, 'mine', 'Local change');
  await commit(source, 'theirs', 'Remote change');
  git(source, 'push', 'origin', 'stable');
  await assert.rejects(checker.apply(), /Your Mac and origin both have commits/);
  git(checkout, 'reset', '--hard', 'HEAD~1');
  const dirty = await startUpdateChecker(checkout, { supervised: true, install: async () => {} });
  await writeFile(join(checkout, 'theirs'), 'uncommitted');
  await assert.rejects(dirty.apply(), /theirs/, 'git says which file is in the way');
});

test('only one update runs at a time and a process that cannot be restarted refuses to start one', async t => {
  const { source, checkout, commit } = await fixture(t);
  let release; const held = new Promise(resolve => { release = resolve; });
  const checker = await startUpdateChecker(checkout, { supervised: true, install: () => held });
  await commit(source, 'package-lock.json', 'Add a dependency');
  git(source, 'push', 'origin', 'stable');
  const first = checker.apply();
  await assert.rejects(checker.apply(), /already updating/);
  release(); await first;
  await assert.rejects((await startUpdateChecker(checkout, { supervised: false })).apply(), /cannot restart itself/);
});

test('commits that only touch the iOS app are not an update for the server', async t => {
  const { source, checkout, initial, commit } = await fixture(t);
  const checker = await startUpdateChecker(checkout);
  await mkdir(join(source, 'ios'));
  const iosOnly = await commit(source, 'ios/App.swift', 'Change the app');
  git(source, 'push', 'origin', 'stable');
  const waiting = await checker.check();
  assert.equal(waiting.origin.state, 'current', 'nothing the server runs is waiting on origin');
  git(checkout, 'merge', '--ff-only', iosOnly);
  const merged = await checker.check();
  assert.equal(merged.local, initial, 'the revision a restart would run is the one that last changed the server');
  assert.equal(merged.running, initial);
  const server = await commit(source, 'server.mjs', 'Change the server');
  git(source, 'push', 'origin', 'stable');
  const later = await startUpdateChecker(checkout);
  const available = await later.check();
  assert.deepEqual([available.origin.state, available.origin.commits, available.origin.subjects], ['ahead', 1, ['Change the server']]);
  git(checkout, 'merge', '--ff-only', server);
  assert.equal((await later.check()).local, server);
});

test('commits that only touch files the server never loads are not an update for the server', async t => {
  const { source, checkout, initial, commit } = await fixture(t);
  const checker = await startUpdateChecker(checkout);
  await mkdir(join(source, 'tests'));
  await mkdir(join(source, 'docs'));
  for (const file of ['CLAUDE.md', 'README.md', 'docs/notes.md', 'tests/some.test.mjs']) await commit(source, file, 'Change ' + file);
  git(source, 'push', 'origin', 'stable');
  assert.equal((await checker.check()).origin.state, 'current', 'nothing the server runs is waiting on origin');
  git(checkout, 'pull', '--ff-only', 'origin', 'stable');
  assert.equal((await checker.check()).local, initial, 'a restart would run the same server');
  for (const file of ['bridge.mjs', 'index.html', 'package-lock.json', 'vendor/kana/wanakana.js']) {
    await mkdir(dirname(join(source, file)), { recursive: true });
    const revision = await commit(source, file, 'Change ' + file);
    git(source, 'push', 'origin', 'stable');
    git(checkout, 'pull', '--ff-only', 'origin', 'stable');
    assert.equal((await checker.check()).local, revision, file + ' is loaded by the server');
  }
});
