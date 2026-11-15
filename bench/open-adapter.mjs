import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';
import { root, app } from './fixture.mjs';

export async function openAdapter({ screenshots = true } = {}) {
  const client = new Client({ name: 'controlled-open-benchmark', version: '1' });
  await client.connect(new StdioClientTransport({ command: process.execPath, args: [`${root}/src/server.mjs`] }));
  let current;
  const call = async (name, args) => {
    const result = await client.callTool({ name, arguments: { app, ...args } });
    if (result.isError) throw new Error(result.content[0].text);
    return JSON.parse(result.content[0].text);
  };
  return {
    name: 'open-mcp',
    async state() { current = await call('get_app_state', { diff: false, screenshot: screenshots }); return current.tree; },
    index(id) { const line = current.tree.split('\n').find(l => l.includes(`id="${id}"`)); if (!line) throw new Error(`Missing ${id}`); return Number(line.match(/\[(\d+)\]/)[1]); },
    set: (id, text) => call('action', { action: 'set_value', element: id, snapshot: current.snapshot, text }),
    click: (x, y, right = false) => call('action', { action: 'click', x, y, raw: true, button: right ? 'right' : 'left' }),
    drag: (x, y, toX, toY) => call('action', { action: 'drag', x, y, toX, toY }),
    key: key => call('action', { action: 'press_key', key }),
    focus: id => call('action', { action: 'click', element: id, snapshot: current.snapshot }),
    type: text => call('action', { action: 'type_text', text }),
    scroll: (x, y) => call('action', { action: 'scroll', x, y, dy: 180 }),
    paste: text => call('action', { action: 'paste', text }),
    close: () => client.close()
  };
}
