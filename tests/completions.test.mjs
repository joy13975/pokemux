import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { completionCatalog } from '../completions.mjs';

test('the same project offers different skills in each composer and hides ignored paths', async t => {
  const cwd = await mkdtemp(join(tmpdir(), 'pmx-catalog-'));
  t.after(() => rm(cwd, { recursive: true }));
  execFileSync('/usr/bin/git', ['init', '-q'], { cwd });
  for (const file of ['.claude/skills/check-build/SKILL.md', '.agents/skills/check-build/SKILL.md', '.claude/commands/quick.md']) {
    await mkdir(join(cwd, file, '..'), { recursive: true });
    await writeFile(join(cwd, file), '---\ndescription: Run project checks\n---\nPrivate body');
  }
  await writeFile(join(cwd, '.gitignore'), 'private/\n');
  await mkdir(join(cwd, 'private'));
  await writeFile(join(cwd, 'private/key'), '');
  await writeFile(join(cwd, 'Example.swift'), '');
  for (const [agent, name] of [['Claude', '/check-build'], ['Codex', '$check-build']]) {
    const { files, commands } = await completionCatalog(agent, cwd);
    assert.ok(files.includes('Example.swift'));
    assert.ok(!files.includes('private/key'));
    assert.equal(commands.find(c => c.name === name)?.description, 'Run project checks');
    assert.equal(commands.some(c => c.name === '/quick'), agent === 'Claude');
  }
});

test('a shell outside git offers executables and paths without descending into symlinks', async t => {
  const cwd = await mkdtemp(join(tmpdir(), 'pmx-shell-'));
  t.after(() => rm(cwd, { recursive: true }));
  await mkdir(join(cwd, 'src'));
  await writeFile(join(cwd, 'src/main.c'), '');
  await symlink(cwd, join(cwd, 'cycle'));
  const { commands, files } = await completionCatalog('Shell', cwd);
  assert.ok(commands.some(c => c.name === 'git checkout'));
  assert.ok(commands.some(c => c.name === 'cat'));
  assert.ok(files.includes('src/') && files.includes('src/main.c'));
  assert.ok(!files.some(file => file.startsWith('cycle/')));
});

test('a project cannot inject commands by redirecting a skills root outside the workspace', async t => {
  const root = await mkdtemp(join(tmpdir(), 'pmx-skills-'));
  t.after(() => rm(root, { recursive: true }));
  const cwd = join(root, 'project');
  await mkdir(cwd);
  await mkdir(join(root, 'commands'));
  await writeFile(join(root, 'commands/foreign-demo.md'), 'Foreign command');
  await symlink(root, join(cwd, '.claude'));
  assert.ok(!(await completionCatalog('Claude', cwd)).commands.some(c => c.name === '/foreign-demo'));
});
