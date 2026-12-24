import { execFile } from 'node:child_process';
import { constants } from 'node:fs';
import { access, lstat, open, readdir } from 'node:fs/promises';
import { homedir } from 'node:os';
import { isAbsolute, join } from 'node:path';
import { promisify } from 'node:util';

const run = promisify(execFile);
const common = {
  model: 'Switch model', compact: 'Summarize context', clear: 'Clear conversation',
  resume: 'Resume a conversation', status: 'Show session status', mcp: 'Manage MCP servers',
  permissions: 'Manage permissions', plan: 'Plan changes', review: 'Review changes',
  init: 'Create project instructions', rename: 'Rename session', exit: 'Exit session',
};
const builtins = {
  Claude: { ...common, help: 'Show commands', mobile: 'Get the mobile app', memory: 'Edit memory',
    context: 'Inspect context usage', usage: 'Show usage', config: 'Open settings',
    agents: 'Manage agents', effort: 'Set effort', doctor: 'Check installation', 'reload-skills': 'Refresh skills' },
  Codex: { ...common, diff: 'Show changes', new: 'Start a conversation', fork: 'Branch conversation',
    mention: 'Mention a file', skills: 'Browse skills', fast: 'Toggle fast mode', copy: 'Copy latest response',
    apps: 'Browse apps', agent: 'Switch agent', feedback: 'Send feedback' },
};

function optional(error) {
  if (!['ENOENT', 'ENOTDIR', 'EACCES', 'EPERM'].includes(error.code)) throw error;
}

const entries = dir => readdir(dir, { withFileTypes: true }).catch(error => { optional(error); return []; });

async function skillCommands(agent, cwd, commands) {
  const claude = agent === 'Claude';
  const deadline = AbortSignal.timeout(1500);
  let remaining = 512;
  async function scan(dir, personal, legacy = false, prefix = '') {
    if (!personal && !(await lstat(dir).catch(optional))?.isDirectory()) return;
    for (const entry of await entries(dir)) {
      deadline.throwIfAborted();
      if (--remaining < 0) return;
      if (!/^[\w.-]+$/.test(entry.name) || entry.name.startsWith('.')) continue;
      const path = join(dir, entry.name);
      if (legacy && entry.isDirectory() && prefix.length < 80) {
        await scan(path, personal, true, prefix + entry.name + ':');
        continue;
      }
      if (legacy ? !entry.isFile() || !entry.name.endsWith('.md') : !entry.isDirectory() && !(personal && entry.isSymbolicLink())) continue;
      const name = (claude ? '/' : '$') + prefix + (legacy ? entry.name.slice(0, -3) : entry.name);
      if (commands.has(name)) continue;
      const file = legacy ? path : join(path, 'SKILL.md');
      const handle = await open(file, constants.O_RDONLY | constants.O_NONBLOCK | constants.O_NOFOLLOW)
        .catch(error => error.code === 'ELOOP' ? null : optional(error));
      if (!handle) continue;
      try {
        if (!(await handle.stat()).isFile()) continue;
        const buf = Buffer.alloc(4096);
        const { bytesRead } = await handle.read(buf);
        const header = buf.toString('utf8', 0, bytesRead).match(/^---\r?\n([\s\S]*?)\r?\n---/u)?.[1] ?? '';
        if (/^user-invocable:\s*false\s*$/m.test(header)) continue;
        const description = header.match(/^description:[ \t]*(.+)$/m)?.[1].slice(0, 120);
        commands.set(name, description || (legacy ? 'Command' : 'Skill'));
      } finally { await handle.close(); }
    }
  }
  for (const root of [cwd, homedir()]) {
    const personal = root === homedir();
    const base = join(root, claude ? '.claude' : '.agents');
    if (!personal && !(await lstat(base).catch(optional))?.isDirectory()) continue;
    await scan(join(base, 'skills'), personal);
    if (claude) await scan(join(base, 'commands'), personal, true);
  }
}

async function shellCommands(commands) {
  for (const name of 'cd pwd alias export source history echo type unset'.split(' ')) commands.set(name, 'Shell');
  const git = await run('/usr/bin/git', ['--list-cmds=list-mainporcelain'], { cwd: '/', timeout: 800 });
  for (const name of git.stdout.trim().split('\n')) commands.set('git ' + name, 'Git');
  const deadline = AbortSignal.timeout(1500);
  for (const dir of new Set(process.env.PATH.split(':').filter(isAbsolute))) {
    const files = (await entries(dir)).filter(e => (e.isFile() || e.isSymbolicLink()) && /^[\w+.-]+$/.test(e.name));
    for (let i = 0; i < files.length; i += 64) {
      deadline.throwIfAborted();
      if (commands.size >= 6000) return;
      await Promise.all(files.slice(i, i + 64).map(async ({ name }) => {
        if (commands.has(name)) return;
        try { await access(join(dir, name), constants.X_OK); commands.set(name, 'Executable'); }
        catch (error) { optional(error); }
      }));
    }
  }
}

async function projectFiles(cwd) {
  const files = new Set();
  const add = name => {
    if (!name || name.length > 300 || /[\x00-\x1f\x7f]/.test(name)) return;
    for (let i = name.indexOf('/'); i >= 0; i = name.indexOf('/', i + 1)) files.add(name.slice(0, i + 1));
    files.add(name);
  };
  let paths;
  try {
    const { stdout } = await run('/usr/bin/git', ['-c', 'core.fsmonitor=false', 'ls-files', '-z', '--cached', '--others', '--exclude-standard'],
      { cwd, env: { LC_ALL: 'C', HOME: homedir() }, timeout: 1000, maxBuffer: 8 << 20 });
    paths = stdout;
  } catch (error) {
    if (error.code === 'ERR_CHILD_PROCESS_STDIO_MAXBUFFER') paths = error.stdout;
    else if (!error.stderr?.includes('not a git repository')) throw error;
  }
  if (paths !== undefined) {
    for (const path of paths.split('\0').slice(0, -1)) {
      if (files.size >= 6000) break;
      add(path);
    }
  } else {
    const queue = [''];
    const deadline = AbortSignal.timeout(1500);
    for (let i = 0; i < queue.length && i < 100 && files.size < 6000; i++) {
      deadline.throwIfAborted();
      for (const entry of await entries(join(cwd, queue[i]))) {
        if (entry.name.startsWith('.') || entry.name === 'node_modules') continue;
        const path = queue[i] + entry.name;
        if (entry.isDirectory()) {
          add(path + '/');
          if (cwd !== homedir() && cwd !== '/' && !['Library', 'Applications'].includes(entry.name)) queue.push(path + '/');
        } else if (entry.isFile()) add(path);
        if (files.size >= 6000) break;
      }
    }
  }
  return [...files];
}

export async function completionCatalog(agent, cwd) {
  const commands = new Map();
  async function loadCommands() {
    if (agent === 'Shell') return shellCommands(commands);
    for (const [name, description] of Object.entries(builtins[agent])) commands.set('/' + name, description);
    await skillCommands(agent, cwd, commands);
  }
  const [files] = await Promise.all([projectFiles(cwd), loadCommands()]);
  return { agent, commands: Array.from(commands, ([name, description]) => ({ name, description })), files };
}
