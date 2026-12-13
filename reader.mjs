import { open, constants } from 'node:fs/promises';
import { imageKind, RequestError } from './bridge.mjs';

const tools = new Map([
  ['CommandExecution','Command'], ['FileChange','Edit'], ['WebSearch','Search'],
  ['McpToolCall','Tool'], ['DynamicToolCall','Tool'], ['SubAgentActivity','Agent']
]);

function codexRecord(record, images) {
  const p = record.payload;
  if (record.type !== 'event_msg') return;
  if (p.type === 'user_message' || p.type === 'agent_message') {
    return { role: p.type === 'user_message' ? 'user' : 'assistant', text: p.message, images: p.images };
  }
  if (p.type !== 'item_completed') return;
  const item = p.item;
  if (tools.has(item.type)) return { role: 'tool', text: tools.get(item.type) };
  if (!['UserMessage','AgentMessage'].includes(item.type)) return;
  const user = item.type === 'UserMessage';
  const text = item.content.filter(c => c.type === (user ? 'text' : 'Text')).map(c => c.text).join('\n');
  return { role: user ? 'user' : 'assistant', text, images: item.content.flatMap(c => {
    if (c.type === 'local_image') return images.shift() ?? [];
    return c.type === 'image' ? c.image_url : [];
  }) };
}

function claudeRecord(record) {
  if (record.isMeta || record.isSidechain || record.isCompactSummary || record.isVisibleInTranscriptOnly) return;
  const { type: role, message } = record;
  if (!['user','assistant'].includes(role) || role !== message?.role) return;
  if (typeof message.content === 'string') return { role, text: message.content };
  const text = message.content.filter(c => c.type === 'text').map(c => c.text).join('\n');
  const images = message.content.filter(c => c.type === 'image' && c.source.type === 'base64')
    .map(c => 'data:' + c.source.media_type + ';base64,' + c.source.data);
  const calls = message.content.filter(c => c.type === 'tool_use').map(c => c.name);
  return { role, text, images, calls };
}

function validImage(url) {
  if (typeof url !== 'string') return false;
  const prefix = url.slice(0, url.indexOf(',') + 1);
  const kind = imageKind(Buffer.from(url.slice(prefix.length, prefix.length + 16), 'base64'));
  return kind && prefix === 'data:' + kind.type + ';base64,';
}

export async function readerPage({ session, agent, file }, before, previousRevision) {
  const handle = await open(file, constants.O_RDONLY | constants.O_NOFOLLOW);
  try {
    const { size, mtimeMs, ino } = await handle.stat();
    if (previousRevision !== undefined) {
      if (typeof previousRevision !== 'string') throw new RequestError(400, 'Invalid Reader revision');
      const [previousSession, previousInode, previousSize] = previousRevision.split(':');
      if (previousSession !== session || previousInode !== String(ino) || !(Number(previousSize) <= size)) {
        throw new RequestError(409, 'Conversation changed. Reopen Reader.');
      }
    }
    const revision = before === undefined ? [session, ino, size, mtimeMs].join(':') : undefined;
    if (revision && revision === previousRevision) return { session, agent, revision, messages: [], unchanged: true };
    const end = before === undefined ? size : Number(before);
    const invalid = new RequestError(400, 'Invalid Reader page');
    if (before !== undefined && (typeof before !== 'string' || !Number.isSafeInteger(end) || end <= 0 || end > size)) throw invalid;
    const start = Math.max(0, end - 8 * 1024 * 1024);
    const data = Buffer.allocUnsafe(end - start);
    const { bytesRead } = await handle.read(data, 0, data.length, start);
    if (bytesRead !== data.length) throw new RequestError(409, 'Conversation changed. Reopen Reader.');
    if (before !== undefined && data.at(-1) !== 10) throw invalid;
    let offset = start ? data.indexOf(10) + 1 : 0;
    if (start && !offset) throw new RequestError(413, 'A conversation record exceeds the Reader page size.');
    const messages = [];
    let images = [];
    for (let next; (next = data.indexOf(10, offset)) !== -1; offset = next + 1) {
      if (next === offset) continue;
      let record;
      try { record = JSON.parse(data.toString('utf8', offset, next)); }
      catch (error) {
        if (!(error instanceof SyntaxError)) throw error;
        throw new RequestError(422, 'Unreadable conversation record at byte ' + (start + offset));
      }
      // Codex stores local attachments in the preceding response item, never read the path in a prompt.
      if (agent === 'Codex' && record.type === 'response_item' && record.payload.type === 'message' && record.payload.role === 'user') {
        images = record.payload.content.filter(c => c.type === 'input_image').map(c => c.image_url);
      }
      const message = agent === 'Codex' ? codexRecord(record, images) : claudeRecord(record);
      if (!message) continue;
      images = [];
      const attached = message.images?.filter(validImage);
      if (!message.text && !attached?.length) {
        if (!message.calls?.length) continue;
        message.role = 'tool';
        message.text = message.calls.join(', ');
      }
      messages.push({ id: String(start + offset), role: message.role, text: message.text ?? '',
        ...(attached?.length ? { images: attached } : {}), ...(message.calls?.length ? { calls: message.calls } : {}) });
    }
    const page = messages.slice(-80);
    const cursor = messages.length > page.length ? page[0].id : start ? String(start + data.indexOf(10) + 1) : undefined;
    if (cursor === String(end)) throw new RequestError(413, 'A conversation record exceeds the Reader page size.');
    return { session, agent, revision, messages: page, before: cursor };
  } finally { await handle.close(); }
}
