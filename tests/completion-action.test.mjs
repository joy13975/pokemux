import test from 'node:test';
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { mkdtemp, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { CmuxBridge } from '../bridge.mjs';

test('Scratchpad gets files from the foreground app, never the launch shell or an inactive agent', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'completion-tab-'));
  const bridge = new CmuxBridge();
  t.after(async () => { bridge.close(); await rm(dir, {recursive:true}); });
  await writeFile(join(dir,'foreground.swift'), '');
  const request = {action:'completions', workspace_id:randomUUID(), surface_id:randomUUID()};
  const shell = {pid:'1',command:'-zsh',group:'1'};
  const leader = {pid:'2',command:'/Users/test/.local/share/claude/versions/2.1.357',foreground:true,group:'2',terminalGroup:'2'};
  const codex = {pid:'3',command:'/bin/codex',group:'3',terminalGroup:'2'};
  bridge.rpc = async method => {
    assert.equal(method, 'surface.health');
    return {workspace_id:request.workspace_id, surfaces:[{id:request.surface_id,type:'terminal'}]};
  };
  bridge.tab = async () => ({processes:[shell,leader,codex]});
  bridge.processDirectory = async owner => owner === shell ? undefined : dir;
  await assert.rejects(bridge.action({...request,surface_id:randomUUID()}), {status:404});
  const catalog = await bridge.action(request);
  assert.equal(catalog.agent,'Claude');
  assert.ok(catalog.files.includes('foreground.swift'));
  leader.command = 'ssh';
  assert.equal((await bridge.action(request)).agent, null);
  leader.command = '-zsh';
  assert.equal((await bridge.action(request)).agent, 'Shell');
  leader.command = 'node';
  codex.group = leader.group;
  assert.equal((await bridge.action(request)).agent, 'Codex');
});
