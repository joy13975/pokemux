export const columnFormat = 'columns-v1';
const spanFields = ['row_spans', 'scrollback_spans'];

function packSpans(spans) {
  if (!spans.length) return spans;
  const keys = Object.keys(spans[0]);
  if (!keys.length || !spans.every(span => Object.keys(span).length === keys.length && keys.every(key => Object.hasOwn(span, key)))) return spans;
  return Object.fromEntries(keys.map(key => [key, spans.map(span => span[key])]));
}

export function serializeGrid(frame, compact) {
  const wire = { ...frame };
  if (compact) {
    for (const key of spanFields) {
      if (Array.isArray(frame[key])) wire[key] = packSpans(frame[key]);
    }
  }
  // cmux can change object key order on every replay, including for identical terminal styles.
  return JSON.stringify(wire, (_key, value) => {
    if (!value || typeof value !== 'object' || Array.isArray(value)) return value;
    return Object.fromEntries(Object.keys(value).sort().map(key => [key, value[key]]));
  });
}

export function unpackGrid(frame) {
  const grid = { ...frame };
  for (const field of spanFields) {
    const columns = frame[field];
    if (columns === undefined || Array.isArray(columns)) continue;
    const keys = Object.keys(columns);
    const count = columns[keys[0]]?.length;
    if (!keys.length || !keys.every(key => Array.isArray(columns[key]) && columns[key].length === count)) {
      throw new Error('Invalid terminal span columns');
    }
    grid[field] = Array.from({ length: count }, (_, i) => Object.fromEntries(keys.map(key => [key, columns[key][i]])));
  }
  return grid;
}
