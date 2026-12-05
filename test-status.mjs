import { readFile } from 'node:fs/promises';

const STATES = ['running', 'passed', 'failed'];

/** The newest iOS UI test run that ios/scripts/regress.sh recorded, or null before the first run. A malformed file throws. */
export async function readTestStatus(file) {
  let text;
  try { text = await readFile(file, 'utf8'); }
  catch (error) { if (error.code === 'ENOENT') return null; throw error; }
  let status;
  try { status = JSON.parse(text); }
  catch (error) { throw new Error(`Test status file is not JSON: ${error.message}`); }
  const problem = !STATES.includes(status?.state) ? `unknown state ${JSON.stringify(status?.state)}`
    : typeof status.commit !== 'string' || !status.commit ? 'no commit'
    : !Array.isArray(status.failed) || !status.failed.every(name => typeof name === 'string') ? 'failed is not a list of names'
    : (status.state === 'failed') !== (status.failed.length > 0) ? `state ${status.state} disagrees with ${status.failed.length} failures`
    : null;
  if (problem) throw new Error(`Test status file is invalid: ${problem}`);
  return status;
}
