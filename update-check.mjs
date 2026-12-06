import { execFile } from 'node:child_process';
import { stat } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { promisify } from 'node:util';

const run = promisify(execFile);
const checkInterval = 5 * 60 * 1000;
const observedOrigin = 'refs/pokemux/observed-origin';
const subjectLimit = 8;
// The iOS app, documentation, tests and tooling live in this repository but the server never loads them, so a commit touching only those is
// no update for the server. A file listed nowhere here counts, because a notice nobody needed is visible and a missed restart is not.
const serverPaths = ['--', '.', ':(exclude)ios', ':(exclude)docs', ':(exclude)tests', ':(exclude)scripts', ':(exclude)tools', ':(exclude,glob)*.md', ':(exclude)LICENSE'];

// npm sits next to the node that runs this server; a LaunchAgent's PATH may not hold either.
async function npmCi(cwd) {
  const bin = dirname(process.execPath);
  await run(join(bin, 'npm'), ['ci'], { cwd, timeout: 10 * 60_000, killSignal: 'SIGKILL', env: { ...process.env, PATH: `${bin}:${process.env.PATH}` } });
}

// A process whose parent is launchd is a LaunchAgent that comes back when it exits; any other has nothing to restart it.
export async function startUpdateChecker(cwd, { supervised = process.ppid === 1, install = npmCi } = {}) {
  const git = async (...args) => {
    const { stdout } = await run('git', args, {
      cwd, timeout: 10_000, killSignal: 'SIGKILL',
      env: { ...process.env, GIT_TERMINAL_PROMPT: '0', GCM_INTERACTIVE: 'never' }
    });
    return stdout.trim();
  };
  try {
    await stat(join(cwd, '.git'));
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
  const revision = async (ref = 'HEAD') => {
    const value = await git('rev-parse', '--verify', ref + '^{commit}');
    if (!/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(value)) throw new Error('Invalid Pokemux Git revision');
    return value;
  };

  // The newest commit at or before `ref` that changed something the server runs.
  const serverRevision = async (ref = 'HEAD') => {
    const value = await git('rev-list', '-1', ref, ...serverPaths);
    if (!/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(value)) throw new Error('Invalid Pokemux Git revision');
    return value;
  };

  const running = await serverRevision();
  let remote, checkedAt = -Infinity;

  async function readOrigin() {
    const remotes = await git('remote');
    if (!remotes.split('\n').includes('origin')) return { state: 'unconfigured' };
    const branch = await git('rev-parse', '--symbolic-full-name', 'HEAD');
    const tracking = branch.startsWith('refs/heads/')
      ? await git('for-each-ref', '--format=%(upstream:remotename) %(upstream:remoteref)', branch)
      : '';
    const [name, upstream] = tracking.split(' ');
    const ref = name === 'origin' && upstream?.startsWith('refs/heads/') ? upstream : 'HEAD';
    try {
      await git('fetch', '--quiet', '--no-tags', '--no-write-fetch-head', '--no-auto-maintenance',
        '--no-recurse-submodules', '--refmap=', 'origin', '+' + ref + ':' + observedOrigin);
    } catch (error) {
      if (typeof error.code !== 'number' && !error.killed) throw error;
      return { state: 'unreachable', ref };
    }
    return { ref, revision: await revision(observedOrigin) };
  }

  async function check(refresh = false) {
    if (refresh || Date.now() - checkedAt >= checkInterval) {
      checkedAt = Date.now();
      remote = readOrigin().catch(error => {
        checkedAt = -Infinity;
        throw error;
      });
    }
    const [local, observed] = await Promise.all([serverRevision(), remote]);
    let origin = observed;
    if (observed.revision) {
      const [left, right] = (await git('rev-list', '--left-right', '--count',
        'HEAD...' + observed.revision, ...serverPaths)).split(/\s+/).map(Number);
      origin = { ...observed, commits: right, state: right ? (left ? 'diverged' : 'ahead') : 'current' };
      if (origin.state === 'ahead') origin.subjects = (await git('log', '--format=%s', '-n', String(subjectLimit), 'HEAD..' + observed.revision, ...serverPaths)).split('\n');
    }
    return { running, local, origin, canRestart: supervised };
  }

  const listeners = new Set();
  let timer;
  async function publish() {
    try {
      const status = await check(true);
      for (const listener of listeners) listener(status);
    } catch (error) {
      console.error('Pokemux update check failed:', error.message);
    }
  }

  let applying = false;
  // Brings the checkout to the origin commit the status showed and installs what changed since the running build; the caller restarts.
  async function apply() {
    if (!supervised) throw new Error('Pokemux cannot restart itself here; update it on the Mac.');
    if (applying) throw new Error('Pokemux is already updating.');
    applying = true;
    try {
      const { local, origin } = await check(true);
      if (origin.state === 'diverged') throw new Error('Your Mac and origin both have commits the other is missing. Review the branches on your Mac.');
      if (origin.state === 'ahead') await git('merge', '--ff-only', origin.revision);
      else if (local === running) throw new Error('Pokemux is already running the latest commit.');
      if (await git('diff', '--name-only', running, 'HEAD', '--', 'package.json', 'package-lock.json')) await install(cwd);
    } catch (error) {
      throw new Error(error.stderr?.trim() || error.message, { cause: error });
    } finally {
      applying = false;
    }
  }

  return {
    running,
    apply,
    check: () => check(),
    // One fetch of origin every five minutes serves every open stream, and none runs while nobody listens.
    subscribe(listener) {
      listeners.add(listener);
      timer ??= setInterval(publish, checkInterval).unref();
      return () => {
        listeners.delete(listener);
        if (!listeners.size) { clearInterval(timer); timer = undefined; }
      };
    }
  };
}
