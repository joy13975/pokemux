#!/usr/bin/env node
// A stand-in for screen-relay's `relay-engine` so UI tests can drive Remote Desktop through the real Pokemux server without acting on the
// Mac's real screen. The server starts it as `relay-engine --port P --token-file F ...`. It serves the same endpoints, sends test pictures
// as H.264 keyframes (PMX_FAKE_ENGINE_FRAMES, comma-separated Annex B files) and appends every input record it receives to
// PMX_FAKE_ENGINE_LOG as one JSON line, so a test can state what the Mac would have been told to do.
import { createServer } from 'node:http';
import { createHash } from 'node:crypto';
import { appendFileSync, readFileSync } from 'node:fs';

const arg = name => process.argv[process.argv.indexOf(name) + 1];
const token = readFileSync(arg('--token-file'), 'utf8').trim();
const frames = process.env.PMX_FAKE_ENGINE_FRAMES.split(',').map(path => readFileSync(path));
const log = event => appendFileSync(process.env.PMX_FAKE_ENGINE_LOG, JSON.stringify(event) + '\n');
const [WIDTH, HEIGHT, INTERVAL_MS] = [1280, 720, 100];

const frameMessage = (generation, sequence, picture) => {
  const payload = Buffer.alloc(12 + picture.length);
  payload.writeUInt16BE(WIDTH, 0); payload.writeUInt16BE(HEIGHT, 2); payload.writeBigUInt64BE(BigInt(sequence) * 100000n, 4);
  picture.copy(payload, 12);
  const header = Buffer.alloc(20);
  header.writeUInt32BE(0x4e534c31, 0); header.writeUInt8(1, 4); header.writeUInt8(1, 5); header.writeUInt16BE(1, 6);
  header.writeUInt32BE(generation, 8); header.writeUInt32BE(sequence, 12); header.writeUInt32BE(payload.length, 16);
  return Buffer.concat([header, payload]);
};

const webSocketFrame = (opcode, payload) => {
  const length = payload.length;
  const head = length < 126 ? Buffer.from([0x80 | opcode, length]) : length < 65536
    ? Buffer.from([0x80 | opcode, 126, length >> 8, length & 255])
    : Buffer.concat([Buffer.from([0x80 | opcode, 127]), (() => { const b = Buffer.alloc(8); b.writeBigUInt64BE(BigInt(length)); return b; })()]);
  return Buffer.concat([head, payload]);
};

// Reads masked client frames out of a byte stream and hands each complete message to `onMessage(opcode, payload)`.
const reader = onMessage => {
  let buffer = Buffer.alloc(0);
  return chunk => {
    buffer = Buffer.concat([buffer, chunk]);
    for (;;) {
      if (buffer.length < 2) return;
      let length = buffer[1] & 127, offset = 2;
      if (length === 126) { if (buffer.length < 4) return; length = buffer.readUInt16BE(2); offset = 4; }
      else if (length === 127) { if (buffer.length < 10) return; length = Number(buffer.readBigUInt64BE(2)); offset = 10; }
      const masked = (buffer[1] & 128) !== 0;
      if (buffer.length < offset + (masked ? 4 : 0) + length) return;
      const mask = masked ? buffer.subarray(offset, offset + 4) : null;
      const body = Buffer.from(buffer.subarray(offset + (masked ? 4 : 0), offset + (masked ? 4 : 0) + length));
      if (mask) for (let i = 0; i < body.length; i++) body[i] ^= mask[i & 3];
      const opcode = buffer[0] & 15;
      buffer = buffer.subarray(offset + (masked ? 4 : 0) + length);
      onMessage(opcode, body);
    }
  };
};

const INPUT_NAMES = { 1: 'keyDown', 2: 'keyUp', 3: 'pointerMove', 4: 'buttonDown', 5: 'buttonUp', 6: 'wheel', 7: 'releaseAll', 8: 'text' };
const decodeInput = record => {
  const type = INPUT_NAMES[record[0]], code = record.readUInt16BE(2), x = record.readUInt16BE(8) / 65535, y = record.readUInt16BE(10) / 65535;
  const round = value => Math.round(value * 1000) / 1000;
  if (type === 'keyDown' || type === 'keyUp') return { type, key: code };
  if (type === 'pointerMove') return { type, x: round(x), y: round(y) };
  if (type === 'buttonDown' || type === 'buttonUp') return { type, button: code, x: round(x), y: round(y) };
  if (type === 'wheel') return { type, axis: code === 1 ? 'horizontal' : 'vertical', delta: record.readInt32BE(4), x: round(x), y: round(y) };
  if (type === 'text') return { type, codepoint: record.readInt32BE(4) };
  return { type };
};

let viewer = null, generation = 0;
const server = createServer((req, res) => {
  const url = new URL(req.url, 'http://engine');
  if (req.headers.authorization !== `Bearer ${token}`) { res.writeHead(401); res.end('{}'); return; }
  if (req.method === 'GET' && url.pathname === '/capabilities') { res.writeHead(200, { 'Content-Type': 'application/json' }); res.end('{}'); return; }
  if (req.method === 'POST' && url.pathname === '/clipboard') {
    const chunks = [];
    req.on('data', chunk => chunks.push(chunk));
    req.on('end', () => { log({ type: 'clipboard', text: Buffer.concat(chunks).toString('utf8') }); res.writeHead(200, { 'Content-Type': 'application/json' }); res.end('{}'); });
    return;
  }
  res.writeHead(404); res.end('{}');
});

server.on('upgrade', (req, socket) => {
  const url = new URL(req.url, 'http://engine');
  const offered = String(req.headers['sec-websocket-protocol'] || '').split(',').map(value => value.trim());
  if (url.pathname !== '/stream' || !offered.includes('nsl1') || !offered.includes(`bearer.${token}`)) { socket.end('HTTP/1.1 401 Unauthorized\r\nConnection: close\r\n\r\n'); return; }
  if (viewer && url.searchParams.get('take') !== '1') { socket.end('HTTP/1.1 409 Conflict\r\nConnection: close\r\n\r\n'); return; }
  if (viewer) { viewer.write(webSocketFrame(8, Buffer.from([0x0f, 0xa1]))); viewer.end(); }
  const accept = createHash('sha1').update(req.headers['sec-websocket-key'] + '258EAFA5-E914-47DA-95CA-C5AB0DC85B11').digest('base64');
  socket.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${accept}\r\nSec-WebSocket-Protocol: nsl1\r\n\r\n`);
  viewer = socket; generation++;
  log({ type: 'connected', take: url.searchParams.get('take') === '1' });
  let sequence = 0;
  const timer = setInterval(() => { sequence++; socket.write(webSocketFrame(2, frameMessage(generation, sequence, frames[sequence % frames.length]))); }, INTERVAL_MS);
  const ended = () => { clearInterval(timer); if (viewer === socket) viewer = null; };
  socket.on('close', ended); socket.on('error', ended);
  socket.on('data', reader((opcode, body) => {
    if (opcode === 8) { socket.end(webSocketFrame(8, Buffer.alloc(0))); return; }
    if (opcode === 9) { socket.write(webSocketFrame(10, body)); return; }
    if (opcode !== 2 || body.length < 20) return;
    const type = body[5];
    if (type === 3) for (let at = 20; at + 16 <= body.length; at += 16) log(decodeInput(body.subarray(at, at + 16)));
    if (type === 2) log({ type: 'ack', sequence: body.readUInt32BE(12) });
  }));
});

server.listen(Number(arg('--port')), arg('--bind') ?? '127.0.0.1');
process.on('SIGTERM', () => process.exit(0));
