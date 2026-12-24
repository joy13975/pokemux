import { homedir, tmpdir } from 'node:os';
import { basename, dirname, join } from 'node:path';
import { EventEmitter } from 'node:events';
import { createInterface } from 'node:readline';
import { createConnection } from 'node:net';
import { randomUUID } from 'node:crypto';
import { isDeepStrictEqual, promisify } from 'node:util';
import { execFile } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { glob, readFile, writeFile, mkdir, rename, mkdtemp, rm } from 'node:fs/promises';
import { completionCatalog } from './completions.mjs';
const shellCommand = /(?:^|\/)-?(?:zsh|bash|fish|sh|dash|ksh|tcsh|csh|nu)$/;
const isClaude = command => basename(command) === 'claude' || dirname(command).endsWith('/.local/share/claude/versions');
function foregroundCodex(processes, leader) {
  // A wrapped Codex TUI can run its transcript writer as a sibling app-server.
  if (isClaude(leader.command)) return [];
  return processes.filter(p => basename(p.command) === 'codex' &&
    (p === leader || (leader.group && p.group === leader.group && p.group === p.terminalGroup)));
}
import { readerPage } from './reader.mjs';
const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
export const maxImageBytes = 10 * 1024 * 1024;
export function imageKind(bytes) {
  if (bytes.subarray(0, 8).equals(Buffer.from([137,80,78,71,13,10,26,10]))) return { type: 'image/png', extension: 'png' };
  if (bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255) return { type: 'image/jpeg', extension: 'jpg' };
  if (['GIF87a', 'GIF89a'].includes(bytes.subarray(0, 6).toString('ascii'))) return { type: 'image/gif', extension: 'gif' };
  if (bytes.subarray(0, 4).toString('ascii') === 'RIFF' && bytes.subarray(8, 12).toString('ascii') === 'WEBP') return { type: 'image/webp', extension: 'webp' };
  return null;
}
export class RequestError extends Error {
  constructor(status, message) { super(message); this.status = status; }
}
export async function privateJSON(path, value) {
  await mkdir(new URL('.', path), { recursive: true, mode: 0o700 });
  const temporary = new URL(path.href + '.' + randomUUID());
  await writeFile(temporary, JSON.stringify(value), { mode: 0o600, flag: 'wx' });
  await rename(temporary, path);
}
export async function loadJSON(path, initial) {
  try { return JSON.parse(await readFile(path, 'utf8')); }
  catch (error) { if (error.code === 'ENOENT') return initial; throw error; }
}
/** cmux allows about ten reads of the whole tree per second on one connection (measured 2026-12-11). */
const cmuxReadInterval = 100;
class LocalSocket extends EventEmitter {
  pending = new Map();
  constructor(path) { super(); this.path = path; }
  async open() {
    if (this.socket && !this.socket.destroyed) return this.ready;
    const socket = this.socket = createConnection(this.path);
    this.ready = new Promise((resolve, reject) => {
      socket.once('connect', resolve);
      socket.on('error', () => reject(new RequestError(502, 'cmux local socket is unavailable')));
      socket.on('close', () => {
        reject(new RequestError(502, 'cmux local socket closed'));
        for (const [id, entry] of this.pending) { clearTimeout(entry.timer); entry.reject(new RequestError(502, 'cmux local socket closed')); this.pending.delete(id); }
        this.emit('disconnected');
      });
    });
    createInterface({ input: socket }).on('error', error => socket.destroy(error)).on('line', line => {
      let response;
      try { response = JSON.parse(line); }
      catch (error) { socket.destroy(error); return; }
      const entry = this.pending.get(response.id);
      if (!entry) { socket.destroy(new Error('Unexpected cmux reply')); return; }
      clearTimeout(entry.timer); this.pending.delete(response.id);
      if (response.ok) entry.resolve(response.result);
      else entry.reject(Object.assign(new RequestError(502, `cmux ${entry.method} rejected (${response.error?.code || 'unknown'})`), {cmuxCode:response.error?.code}));
    });
    return this.ready;
  }
  // A read cmux answers `rate_limited` waits one interval and asks again.
  async rpc(method, params, beforeSend) {
    const deadline = Date.now() + 15000;
    for (;;) {
      try { return await this.send(method, params, deadline, beforeSend); }
      catch (error) {
        if (error.cmuxCode !== 'rate_limited' || Date.now() + cmuxReadInterval >= deadline) throw error;
        await new Promise(resolve => setTimeout(resolve, cmuxReadInterval));
      }
    }
  }
  async send(method, params, deadline, beforeSend) {
    await this.open();
    const socket = this.socket;
    if (beforeSend) {
      await beforeSend();
      if (socket !== this.socket || socket.destroyed) throw new RequestError(502, 'cmux local socket closed');
    }
    const id = randomUUID();
    const timedOut = () => new RequestError(504, `cmux ${method} timed out`);
    if (Date.now() >= deadline) throw timedOut();
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => { reject(timedOut()); this.pending.delete(id); socket.destroy(); }, deadline - Date.now());
      this.pending.set(id, { resolve, reject, timer, method });
      socket.write(JSON.stringify({ id, method, params }) + '\n');
    });
  }
  close() { this.socket?.destroy(); }
}
export class CmuxBridge extends EventEmitter {
  queues = new Map();
  watches = new Set();
  phoneViewTimers = new Map();
  // Tabs closed through this server, newest last, per workspace: cmux keeps one global list that cannot be asked for a workspace's tab.
  closedTabs = new Map();
  terminalReadyTimeoutMs = 5000;
  phoneSettleMs = 2000;
  constructor({ socketPath = `${homedir()}/.local/state/cmux/cmux.sock` } = {}) {
    super(); this.socketPath = socketPath; this.local = new LocalSocket(socketPath);
    this.local.on('disconnected', () => { this.connected = false; this.emit('disconnected'); });
  }
  rpc(method, params, beforeSend) { return this.local.rpc(method, params, beforeSend); }
  async initialize() { await this.connect(); this.observeMetadata(); }
  async status() { await this.connect(); return { connected: true }; }
  async connect() { await this.rpc('system.ping', {}); this.connected = true; }
  observeMetadata() {
    if (this.metadata && !this.metadata.destroyed) return;
    const socket = this.metadata = createConnection(this.socketPath);
    let timer, running = false, pending = false;
    const publish = async () => {
      timer = null; running = true; pending = false;
      try {
        const tree = await this.tree();
        if (!socket.destroyed) this.emit('event', { topic: 'workspace.updated', payload: tree });
      } catch (error) { socket.destroy(error); }
      finally { running = false; if (pending && !socket.destroyed) schedule(); }
    };
    const schedule = () => { pending = true; if (!timer && !running) timer = setTimeout(publish, 75); };

    socket.on('connect', () => socket.write(JSON.stringify({ id: randomUUID(), method: 'events.stream', params: { categories: ['window', 'workspace', 'pane', 'surface', 'notification'] } }) + '\n'));
    createInterface({ input: socket }).on('error', error => socket.destroy(error)).on('line', line => {
      let event;
      try { event = JSON.parse(line); }
      catch (error) { socket.destroy(error); return; }
      if (event.type === 'event' && !['surface.input_sent', 'surface.key_sent'].includes(event.name)) schedule();
      else if (event.ok === false) socket.destroy(new Error('cmux metadata subscription rejected'));
    });
    socket.on('error', error => { console.error('cmux metadata subscription failed:', error.code || 'protocol error'); });
    socket.on('close', () => { clearTimeout(timer); this.emit('disconnected'); });
  }
  watch(target, onFrame, onError) {
    let stopped = false, timer, lastFrame, pending = false, running = false, lastChange = Date.now(), lastInput = -Infinity, incompleteSince = null, delay;
    const wake = changed => {
      if (changed.workspace_id !== target.workspace_id || changed.surface_id !== target.surface_id) return;
      lastChange = lastInput = Date.now();
      clearTimeout(timer);
      if (running) pending = true;
      else poll();
    };
    const stop = () => { stopped = true; clearTimeout(timer); this.off('input', wake); this.watches.delete(stop); };
    this.watches.add(stop);
    const poll = async () => {
      running = true;
      pending = false;
      delay = undefined;
      try {
        const replay = await this.rpc('terminal.replay', { ...target, anchor: 'screen' });
        if (stopped) return;
        if (replay.workspace_id !== target.workspace_id || replay.surface_id !== target.surface_id) throw new RequestError(502, 'cmux returned a mismatched terminal grid');
        if (!replay.render_grid?.full) {
          // A tab cmux has just created answers with a partial grid for a few tens of ms; ending the stream here makes the browser wait seconds to reconnect.
          incompleteSince ??= Date.now();
          if (Date.now() - incompleteSince > this.terminalReadyTimeoutMs) throw new RequestError(502, 'cmux terminal grid was not complete after ' + this.terminalReadyTimeoutMs + ' ms');
          delay = 10;
          return;
        }
        incompleteSince = null;
        const { render_revision, state_seq, terminal_theme_revision, ...visual } = replay.render_grid;
        if (!isDeepStrictEqual(visual, lastFrame)) { lastFrame = visual; lastChange = Date.now(); await onFrame(replay.render_grid); }
      } catch (error) { if (!stopped) { stop(); onError(error); } }
      finally {
        running = false;
        // A TUI redraws a few milliseconds after the input that the wake capture raced, so poll at display rate briefly.
        if (!stopped) timer = setTimeout(poll, pending ? 0 : delay ?? (Date.now() - lastInput < 500 ? 1000 / 60 : Date.now() - lastChange < 1500 ? 1000 / 15 : 200));
      }
    };
    this.on('input', wake);
    poll();
    return stop;
  }
  close() {
    for (const stop of this.watches) stop();
    for (const timer of this.phoneViewTimers.values()) clearTimeout(timer);
    this.phoneViewTimers.clear();
    this.metadata?.destroy(); this.local.close();
  }
  async tree() {
    const tree = await this.rpc('system.tree', { all_windows: true });
    tree.notifications = (await this.rpc('notification.list', {})).notifications;
    await Promise.all(tree.windows.map(async w => { w.groups = (await this.rpc('workspace.group.list', { window_id: w.id })).groups; }));
    return tree;
  }
  async manage(body) {
    const tree = await this.tree(), window = tree.windows.find(w => w.id === body.window_id);
    if (!window) throw new RequestError(404, 'cmux window no longer exists');
    if (body.action === 'recover-tab' && body.workspace_id !== undefined) {
      const workspace = window.workspaces.find(w => w.id === body.workspace_id);
      if (!workspace) throw new RequestError(404, 'Workspace no longer exists');
      const closed = this.closedTabs.get(workspace.id)?.at(-1);
      if (!closed) throw new RequestError(409, 'No closed tabs to recover in this workspace');
      const created = await this.rpc('surface.create', { workspace_id: workspace.id, type: 'terminal', focus: false, ...(closed.workingDirectory ? { working_directory: closed.workingDirectory } : {}), ...(closed.resume ? { initial_input: closed.resume + '\r' } : {}) });
      this.closedTabs.get(workspace.id).pop();
      await this.rpc('surface.action', { workspace_id: workspace.id, surface_id: created.surface_id, action: 'rename', title: closed.title });
      // cmux lists a new surface a moment after creating it; the client reloads the tree as soon as this answers.
      await this.waitForTree(tree => tree.windows.flatMap(w => w.workspaces).find(w => w.id === workspace.id)?.panes.some(p => p.surfaces.some(s => s.id === created.surface_id && s.title === closed.title)), 'cmux did not list the recovered tab.');
      return { window_id: window.id, workspace_id: workspace.id, pane_id: created.pane_id, surface_id: created.surface_id };
    }
    if (body.action === 'recover-tab') {
      const existing = new Set(tree.windows.flatMap(w => w.workspaces.flatMap(ws => ws.panes.flatMap(p => p.surfaces.map(s => s.id)))));
      await this.rpc('window.focus', { window_id: window.id });
      await this.reopenNativeTab();
      const { active } = await this.waitForTree(tree => tree.active?.surface_id && !existing.has(tree.active.surface_id), 'cmux did not report a recovered tab.');
      return Object.fromEntries(['window_id', 'workspace_id', 'pane_id', 'surface_id'].map(key => [key, active[key]]));
    }
    const workspace = window.workspaces.find(w => w.id === body.workspace_id), group = window.groups.find(g => g.id === body.group_id);
    if (body.action === 'read-tab') {
      // A tab on screen in Pokemux has been read: its notices and its workspace's go read in cmux, as focusing it there would (NAV-81).
      if (!workspace?.panes.some(p => p.surfaces.some(s => s.id === body.surface_id))) throw new RequestError(404, 'Tab no longer exists');
      const unread = tree.notifications.filter(n => !n.is_read && n.workspace_id === workspace.id && (n.surface_id === body.surface_id || n.surface_id == null));
      for (const notice of unread) await this.rpc('notification.mark_read', { id: notice.id });
      return { marked_read: unread.length };
    }
    if (body.action === 'new-group') {
      if (typeof body.name !== 'string' || !body.name.trim() || body.name.length > 120) throw new RequestError(400, 'Group name required');
      return this.rpc('workspace.group.create', { window_id: window.id, name: body.name });
    }
    if (['new-workspace', 'new-tab'].includes(body.action) && (typeof body.name !== 'string' || !body.name.trim() || body.name.length > 100)) throw new RequestError(400, 'Name required');
    if (body.action === 'new-workspace') {
      if (body.group_id && !group) throw new RequestError(404, 'Workspace group no longer exists');
      return this.rpc('workspace.create', { window_id: window.id, ...(group ? { group_id: group.id } : {}), title: body.name, focus: false });
    }
    if (body.action === 'rename-group') {
      if (!group) throw new RequestError(404, 'Workspace group no longer exists');
      if (typeof body.name !== 'string' || !body.name.trim() || body.name.length > 120) throw new RequestError(400, 'Group name required');
      return this.rpc('workspace.group.rename', { window_id: window.id, group_id: group.id, name: body.name });
    }
    if (!workspace) throw new RequestError(404, 'Workspace no longer exists');
    if (body.action === 'set-pinned') return this.setPinned(window, workspace, body.pinned);
    if (body.action === 'move-workspace') {
      if (body.pinned !== undefined && typeof body.pinned !== 'boolean') throw new RequestError(400, 'pinned must be true or false');
      if (body.group_id && !group) throw new RequestError(404, 'Workspace group no longer exists');
      if (body.before_workspace_id && !window.workspaces.some(w => w.id === body.before_workspace_id)) throw new RequestError(404, 'Destination workspace no longer exists');
      if (body.move_group === true && !window.groups.some(g => g.anchor_workspace_id === workspace.id)) throw new RequestError(400, 'Only a group anchor can move its group');
      if (body.move_group === true && body.group_id) throw new RequestError(400, 'A group cannot be moved into another group');
      const sourceGroup = window.groups.find(g => g.anchor_workspace_id === workspace.id || g.member_workspace_ids?.includes(workspace.id));
      let inventory = window;
      if (body.move_group !== true && sourceGroup?.id !== group?.id) {
        if (group) await this.rpc('workspace.group.add', { window_id: window.id, workspace_id: workspace.id, group_id: group.id, placement: 'end' });
        else await this.rpc('workspace.group.remove', { window_id: window.id, workspace_id: workspace.id });
        inventory = (await this.tree()).windows.find(w => w.id === window.id);
        if (!inventory) throw new RequestError(404, 'cmux window no longer exists');
      }
      if (body.pinned !== undefined) await this.setPinned(window, workspace, body.pinned, body.move_group === true);
      const target = { window_id: window.id, workspace_id: workspace.id };
      if (body.before_workspace_id) return this.rpc('workspace.reorder', { ...target, before_workspace_id: body.before_workspace_id });
      const destination = group && inventory.groups.find(g => g.id === group.id);
      const index = group ? inventory.workspaces.findLastIndex(w => destination?.anchor_workspace_id === w.id || destination?.member_workspace_ids?.includes(w.id)) : inventory.workspaces.length - 1;
      if (index < 0) throw new RequestError(404, 'Destination group no longer contains this workspace');
      return this.rpc('workspace.reorder', { ...target, index });
    }
    if (body.action === 'new-tab') {
      const result = await this.rpc('surface.create', { workspace_id: workspace.id, type: 'terminal', focus: false });
      await this.rpc('surface.action', { workspace_id: workspace.id, surface_id: result.surface_id, action: 'rename', title: body.name });
      if (!body.fit) return result;
      // cmux needs ~500 ms for a new surface's first resize; starting it now hides that behind the page selecting the tab and attaching its stream.
      try {
        const { viewport_generation } = await this.leasePhoneViewport({ workspace_id: workspace.id, surface_id: result.surface_id }, { client_id: body.fit.client_id, viewport_generation: body.fit.generation, viewport_columns: body.fit.columns, viewport_rows: body.fit.rows, claim: true });
        return { ...result, viewport_generation };
      } catch (error) {
        if (!(error instanceof RequestError)) throw error;
        console.error('Phone sizing for the new tab failed:', error.message);
        return result;
      }
    }
    if (body.action === 'rename-workspace') {
      if (typeof body.name !== 'string' || !body.name.trim() || body.name.length > 120) throw new RequestError(400, 'Workspace name required');
      return this.rpc('workspace.rename', { workspace_id: workspace.id, title: body.name });
    }
    if (body.action === 'close-workspace') return this.closeTarget('workspace.close', { workspace_id: workspace.id, force: body.confirmed === true });
    throw new RequestError(400, 'Unknown workspace action');
  }
  // cmux keeps pinned entries ahead of unpinned ones at every level, so a move across that line pins or unpins first. A group's pin is the group's, not its anchor's.
  setPinned(window, workspace, pinned, wholeGroup = false) {
    if (typeof pinned !== 'boolean') throw new RequestError(400, 'pinned must be true or false');
    if (!wholeGroup) return this.rpc('workspace.action', { workspace_id: workspace.id, action: pinned ? 'pin' : 'unpin' });
    const group = window.groups.find(g => g.anchor_workspace_id === workspace.id);
    return this.rpc(pinned ? 'workspace.group.pin' : 'workspace.group.unpin', { window_id: window.id, group_id: group.id });
  }
  async waitForTree(ready, message) {
    const deadline = Date.now() + 5000;
    do {
      const tree = await this.rpc('system.tree', { all_windows: true });
      if (ready(tree)) return tree;
      await new Promise(resolve => setTimeout(resolve, cmuxReadInterval));
    } while (Date.now() < deadline);
    throw new RequestError(504, message);
  }
  async closeTarget(method, params) {
    const result = await this.rpc(method, params);
    await this.waitForTree(tree => {
      const workspace = tree.windows.flatMap(w => w.workspaces).find(ws => ws.id === params.workspace_id);
      return !workspace || params.surface_id && !workspace.panes.some(p => p.surfaces.some(s => s.id === params.surface_id));
    }, 'cmux did not finish closing the tab or workspace.');
    return result;
  }
  /** What a recovered tab needs from the tab about to close: its name, the folder its shell is in, and cmux's command to resume the agent still running in it. */
  async closedTab({ workspace_id, surface_id }) {
    const { title, processes } = await this.tab({ workspace_id, surface_id });
    if (!processes.length) return { title };
    // cmux keeps an agent's record after the agent quits, so only an agent still running on the tab is resumed.
    const { restore_record: agent } = await this.rpc('surface.resume.get', { workspace_id, surface_id });
    const running = agent?.legacy_command && processes.some(p => p.command === agent.launch_command?.executable_path);
    return { title, workingDirectory: await this.workingDirectory(processes), ...(running ? { resume: agent.legacy_command.trim() } : {}) };
  }
  async tabFolder(target) { return this.workingDirectory((await this.tab(target)).processes); }
  async tab({ workspace_id, surface_id }) {
    const tree = await this.rpc('system.tree', { all_windows: true });
    const surface = tree.windows.flatMap(w => w.workspaces).find(w => w.id === workspace_id)?.panes.flatMap(p => p.surfaces).find(s => s.id === surface_id);
    if (!surface) throw new RequestError(404, 'Terminal is no longer in this workspace');
    return { title: surface.title, processes: surface.tty ? await this.ttyProcesses(surface.tty) : [] };
  }
  async ttyProcesses(tty) {
    const { stdout } = await promisify(execFile)('/bin/ps', ['-ww', '-t', tty, '-o', 'pid=,pgid=,tpgid=,lstart=,comm='], { env: { LC_ALL: 'C', TZ: 'UTC' } });
    return stdout.split('\n').map(line => line.trim().match(/^(\d+)\s+(\d+)\s+(-?\d+)\s+(.{24})\s+(.+)$/)).filter(Boolean)
      .map(([, pid, group, terminalGroup, started, command]) => ({ pid, group, terminalGroup, foreground: pid === terminalGroup, started, command }));
  }
  async boundAgent(target) {
    const unavailable = new RequestError(409, 'Reader needs a live local Claude Code or Codex session in this tab.');
    const { resume_binding: binding } = await this.rpc('surface.resume.get', target);
    const session = binding?.checkpoint_id;
    if (binding?.execution_location !== 'local' || !uuid.test(session) || !['codex','claude'].includes(binding.kind)) throw unavailable;
    const { processes } = await this.tab(target);
    const leader = processes.find(p => p.foreground);
    if (!leader) throw unavailable;
    if (binding.kind === 'codex') {
      if (basename(leader.command) !== 'codex') throw unavailable;
      const { stdout } = await promisify(execFile)('/usr/sbin/lsof', ['-nP', '-a', '-p', leader.pid, '-Fn']);
      const root = join(homedir(), '.codex', 'sessions') + '/';
      const file = stdout.split('\n').find(line => line.startsWith('n' + root) && line.endsWith('-' + session + '.jsonl'));
      if (!file) throw unavailable;
      return { session, agent: 'Codex', file: file.slice(1) };
    }
    const home = join(homedir(), '.claude');
    const live = await loadJSON(join(home, 'sessions', leader.pid + '.json'), null);
    if (live?.sessionId !== session || String(live.pid) !== leader.pid || live.procStart !== leader.started) throw unavailable;
    const projects = join(home, 'projects');
    const files = await Array.fromAsync(glob('*/' + session + '.jsonl', { cwd: projects }));
    if (files.length !== 1) throw unavailable;
    return { session, agent: 'Claude', file: join(projects, files[0]) };
  }
  async completionContext(target) {
    const { processes } = await this.tab(target);
    const leader = processes.find(p => p.foreground);
    if (!leader) return;
    const codex = foregroundCodex(processes, leader);
    const agent = codex.length ? 'Codex' : isClaude(leader.command) ? 'Claude' : shellCommand.test(leader.command) ? 'Shell' : null;
    if (!agent) return;
    const owner = codex.length && !codex.includes(leader) ? codex[0] : leader;
    return { agent, cwd: await this.processDirectory(owner) };
  }
  /** The folder of the first shell among a terminal's processes; undefined when no shell is running on it. */
  async workingDirectory(processes) {
    const shell = processes.find(p => shellCommand.test(p.command));
    if (shell) return this.processDirectory(shell);
  }
  async processDirectory(owner) {
    const { stdout } = await promisify(execFile)('/usr/sbin/lsof', ['-a', '-d', 'cwd', '-p', owner.pid, '-Fn']);
    return stdout.split('\n').find(line => line.startsWith('n'))?.slice(1);
  }
  async reopenNativeTab() {
    try { await promisify(execFile)('/usr/bin/swift', [fileURLToPath(new URL('recover-tab.swift', import.meta.url))], { timeout: 15000, maxBuffer: 65536 }); }
    catch (error) {
      if (error.code === 'ENOENT' || error.code === 72) throw new RequestError(503, 'Install the Xcode Command Line Tools on the Mac to enable tab recovery.');
      if (error.code === 2) { const failure = JSON.parse(error.stderr); throw new RequestError(failure.status, failure.message); }
      throw error;
    }
  }
  async target(params) {
    if (!uuid.test(params.workspace_id || '') || !uuid.test(params.surface_id || '')) throw new RequestError(400, 'Explicit workspace and terminal IDs required');
    const gone = new RequestError(404, 'Terminal is no longer in this workspace');
    const health = await this.rpc(params.action === 'reorder' ? 'surface.list' : 'surface.health', { workspace_id: params.workspace_id, ...(params.action === 'close' ? {} : { surface_id: params.surface_id }) })
      .catch(error => { throw error.cmuxCode === 'not_found' ? gone : error; });
    const surface = health.surfaces.find(s => s.id === params.surface_id);
    if (health.workspace_id !== params.workspace_id || !surface || params.action !== 'reorder' && surface.type !== 'terminal') throw gone;
    return health;
  }
  async phoneViewport(target, body, restoreCounting = true) {
    const { client_id, viewport_generation, viewport_columns, viewport_rows } = body;
    if (!uuid.test(client_id || '') || !Number.isSafeInteger(viewport_generation) || viewport_generation < 1) throw new RequestError(400, 'Invalid phone sizing lease');
    const lease = { ...target, client_id, viewport_generation };
    if (body.clear === true) { await this.rpc('terminal.viewport', { ...lease, clear: true }); return { released: true }; }
    if (![viewport_columns, viewport_rows].every(value => Number.isSafeInteger(value) && value > 0)) throw new RequestError(400, 'Invalid phone terminal dimensions');
    const claim = body.claim === true;
    if (claim) {
      const { size_state: state } = await this.rpc('terminal.size_state', target);
      if (!['latest', 'smallest', 'priority'].includes(state.policy.mode)) {
        throw new RequestError(409, 'Choose Last Active or Fit Everyone in the cmux terminal size menu first');
      }
    }
    const report = { ...lease, viewport_columns, viewport_rows, anchor: 'screen', max_scrollback_rows: 0, device_kind: 'iphone', device_name: 'Pokemux', device_id: 'pokemux-' + client_id };
    try {
      const replay = await this.rpc('terminal.replay', claim ? { ...report, counts_override: true } : report);
      const state = replay.size_state;
      const participant = state?.participants?.find(view => view.id === replay.self_participant_id);
      if (!participant?.priority_key) throw new RequestError(502, 'cmux did not confirm the phone sizing participant');
      const ownsSize = state.policy.mode === 'priority' && state.policy.priority[0] === participant.priority_key;
      if (claim && !ownsSize) {
        await this.rpc('terminal.size_policy.set', { ...target, mode: 'priority', priority: [participant.priority_key] });
        return { pending: true, claimed: true };
      }
      if (restoreCounting && !claim && ownsSize && !participant.counts && participant.counts_override === null) {
        await this.rpc('terminal.replay', { ...report, counts_override: true });
        return { pending: true };
      }
      if (!ownsSize || !participant.counts) return { released: true };
      // cmux publishes the new size before its grid has it; frames of the old size follow until then.
      const grid = replay.render_grid;
      if (!grid) throw new RequestError(502, 'cmux did not return the terminal grid');
      if (grid.columns !== state.cols || grid.rows !== state.rows) return { pending: true, awaitingGrid: true };
      return { columns: state.cols, rows: state.rows };
    } catch (error) {
      if (error.cmuxCode === 'viewport_transition') return { pending: true };
      throw error;
    }
  }
  async settlePhoneViewport(target, body) {
    const deadline = Date.now() + this.phoneSettleMs;
    let claim = body.claim, generation = body.viewport_generation;
    for (;;) {
      const result = { ...await this.phoneViewport(target, { ...body, claim, viewport_generation: generation }), viewport_generation: generation };
      // The phone polls for the grid itself; re-reporting the size here would hold this tab's request queue for the whole settle time.
      if (!result.pending || result.awaitingGrid || Date.now() >= deadline) return result;
      if (result.claimed) claim = false;
      generation++;
      await new Promise(resolve => setTimeout(resolve, 10));
    }
  }
  async leasePhoneViewport(target, body) {
    const key = target.surface_id + '/' + body.client_id;
    clearTimeout(this.phoneViewTimers.get(key));
    this.phoneViewTimers.delete(key);
    const result = await this.settlePhoneViewport(target, body);
    if (body.clear === true) return result;
    body = { ...body, viewport_generation: result.viewport_generation };
    const release = () => this.phoneViewport(target, { ...body, clear: true });
    if (result.released) return release();

    const renewInterval = 3000;
    const deadline = Date.now() + (result.pending ? renewInterval : 30_000);
    const schedule = () => {
      const timer = setTimeout(async () => {
        try {
          if (this.phoneViewTimers.get(key) !== timer) return;
          // Stock cmux can publish Mac ownership on TTL expiry without resizing its PTY.
          if (Date.now() >= deadline) {
            await release();
            return;
          }
          const refreshed = await this.phoneViewport(target, { ...body, claim: false }, false);
          if (this.phoneViewTimers.get(key) !== timer) return;
          if (refreshed.released) await release();
          else schedule();
        } catch (error) {
          if (this.phoneViewTimers.get(key) === timer) console.error('Phone sizing lease failed:', error.message);
        } finally {
          if (this.phoneViewTimers.get(key) === timer) this.phoneViewTimers.delete(key);
        }
      }, Math.min(renewInterval, Math.max(0, deadline - Date.now())));
      timer.unref();
      this.phoneViewTimers.set(key, timer);
    };
    schedule();
    return result;
  }
  async action(body) {
    const prior = this.queues.get(body.surface_id) || Promise.resolve();
    const operation = prior.then(async () => {
      const health = await this.target(body);
      const target = { workspace_id: body.workspace_id, surface_id: body.surface_id };
      if (body.action === 'completions') {
        const context = await this.completionContext(target);
        if (!context?.cwd) return {agent:null, commands:[], files:[]};
        return completionCatalog(context.agent, context.cwd);
      }
      const checkReader = async () => {
        const agent = await this.boundAgent(target);
        if ((body.reader_session !== undefined || body.before !== undefined || body.reader_revision !== undefined) && agent.session !== body.reader_session) throw new RequestError(409, 'The agent changed. Reopen Reader.');
        return agent;
      };
      if (body.action === 'reader') return readerPage(await checkReader(), body.before, body.reader_revision);
      const beforeSend = body.reader_session === undefined ? undefined : checkReader;
      const write = (method, params) => this.rpc(method, { ...target, ...params }, beforeSend);
      if (body.action === 'mouse') {
        const { col, row } = body;
        if (!Number.isInteger(col) || col < 0 || !Number.isInteger(row) || row < 0) throw new RequestError(400, 'Invalid mouse geometry');
        const result = await write('terminal.mouse', { col, row });
        this.emit('input', target);
        return result;
      }
      if (body.action === 'scroll') {
        const { delta_lines, col, row } = body;
        if (!Number.isFinite(delta_lines) || !delta_lines || Math.abs(delta_lines) > 100 || !Number.isInteger(col) || col < 0 || !Number.isInteger(row) || row < 0) throw new RequestError(400, 'Invalid scroll geometry');
        const result = await write('terminal.scroll', { delta_lines, col, row });
        this.emit('input', target);
        return result;
      }
      if (body.action === 'image') {
        const bytes = body.bytes;
        if (!Buffer.isBuffer(bytes) || !bytes.length || bytes.length > maxImageBytes) throw new RequestError(400, 'Image is empty or exceeds the upload limit');
        const kind = imageKind(bytes);
        if (!kind || kind.type !== body.type) throw new RequestError(400, 'Paste a PNG, JPEG, GIF or WebP image with a matching content type');
        if (beforeSend) await beforeSend();
        const directory = await mkdtemp(join(tmpdir(), 'pokemux-image-')), file = join(directory, 'image.' + kind.extension);
        try {
          await writeFile(file, bytes, { mode: 0o600, flag: 'wx' });
          const path = /[\r\n]/u.test(file) ? "'" + file.replaceAll("'", "'\\''") + "'" : file.replace(/[\\ ()[\]{}<>"'`!#$&;|*?~\t]/gu, '\\$&');
          // A space after the path keeps the next image path, or the words typed next, from running into it.
          const text = path + ' ';
          const result = await write('terminal.input', { text });
          this.emit('input', target);
          return result;
        } catch (error) { await rm(directory, { recursive: true }); throw error; }
      }
      if (body.action === 'input' || body.action === 'paste') {
        if (typeof body.text !== 'string' || Buffer.byteLength(body.text) > 65536) throw new RequestError(400, 'Input must be text of at most 64 KiB');
        const result = await write(body.action === 'paste' ? 'terminal.paste' : 'terminal.input', { text: body.text, ...(body.action === 'paste' ? { submit_key: 'none' } : {}) });
        this.emit('input', target);
        return result;
      }
      if (body.action === 'key') {
        if (typeof body.key !== 'string' || body.key.length > 40 || !/^(?:(?:Ctrl|Alt|Shift|Cmd)-)*(?:[\p{L}\p{N}\p{P}\p{S}]|Enter|Tab|Escape|Backspace|Space|Left|Right|Up|Down|Home|End|PageUp|PageDown|Insert|Delete|F(?:[1-9]|1[0-2]))$/u.test(body.key)) throw new RequestError(400, 'Unsupported key');
        const prefix=body.key.match(/^(?:(?:Ctrl|Alt|Shift|Cmd)-)+/)?.[0]||'',parts=prefix.split('-'),key=body.key.slice(prefix.length),modifier=1+(parts.includes('Shift')?1:0)+(parts.includes('Alt')?2:0)+(parts.includes('Ctrl')?4:0)+(parts.includes('Cmd')?8:0);
        if (/^F\d+$/.test(key)||key==='Insert'||(modifier>1&&['Home','End','PageUp','PageDown','Delete'].includes(key))) throw new RequestError(400, `cmux cannot send ${body.key} as a key; no terminal input was sent`);
        let sequence;
        if(modifier===1&&[...key].length===1)sequence=key;
        else if (!parts.includes('Cmd')&&parts.includes('Alt')&&([...key].length===1||key==='Space')) {
          // Native named Alt text follows the Mac's Option policy rather than terminal Meta semantics.
          let text=key==='Space'?' ':parts.includes('Shift')?key.toUpperCase():key;
          if(parts.includes('Ctrl')){const code=text.toUpperCase().charCodeAt(0);if(text===' '||code>=64&&code<=95)text=String.fromCharCode(code&31);else if(text==='?')text='\x7f';}
          sequence='\x1b'+text;
        }
        const result = await write(sequence?'terminal.input':'surface.send_key',sequence?{text:sequence}:{key:body.key});
        this.emit('input', target);
        return result;
      }
      if (beforeSend) await beforeSend();
      if (body.action === 'viewport') return this.leasePhoneViewport(target, body);
      if (body.action === 'reorder') {
        if (!uuid.test(body.reference_surface_id || '') || body.reference_surface_id === body.surface_id || typeof body.after !== 'boolean') throw new RequestError(400, 'A sibling tab and reorder direction are required');
        const source = health.surfaces.find(s => s.id === body.surface_id), sibling = health.surfaces.find(s => s.id === body.reference_surface_id);
        if (!sibling) throw new RequestError(404, 'Reference tab is no longer in this workspace');
        if (source.pane_id !== sibling.pane_id) throw new RequestError(400, 'Tabs must be in the same pane');
        return this.rpc('surface.reorder', { ...target, [body.after ? 'after_surface_id' : 'before_surface_id']: body.reference_surface_id, focus: false });
      }
      if (body.action === 'close') {
        if (health.surfaces.length === 1) return this.closeTarget('workspace.close', { workspace_id: target.workspace_id, force: true });
        const closed = await this.closedTab(target);
        const result = await this.closeTarget('surface.close', { ...target, force: true });
        this.closedTabs.set(target.workspace_id, [...(this.closedTabs.get(target.workspace_id) ?? []), closed].slice(-20));
        return result;
      }
      if (body.action === 'rename') {
        if (typeof body.name !== 'string' || !body.name.trim() || body.name.length > 120) throw new RequestError(400, 'A terminal name is required');
        return this.rpc('surface.action', { ...target, action: 'rename', title: body.name });
      }
      throw new RequestError(400, 'Unknown terminal action');
    });
    if (body.action === 'completions') return operation;
    const settled = operation.then(() => {}, () => {}); this.queues.set(body.surface_id, settled);
    try { return await operation; }
    finally { if (this.queues.get(body.surface_id) === settled) this.queues.delete(body.surface_id); }
  }
}
