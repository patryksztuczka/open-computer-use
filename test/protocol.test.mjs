import test from 'node:test';
import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';

test('MCP initializes, lists tools, checks permissions and rejects invalid actions', async () => {
  const client = new Client({ name: 'open-cua-test', version: '1' });
  const transport = new StdioClientTransport({ command: process.execPath, args: ['src/server.mjs'] });
  await client.connect(transport);
  try {
    const { tools } = await client.listTools();
    assert.deepEqual(tools.map(t => t.name).sort(), ['action', 'batch', 'get_app_state', 'list_apps', 'open_app', 'permissions', 'screenshot']);
    const permissions = await client.callTool({ name: 'permissions', arguments: {} });
    assert.equal(typeof JSON.parse(permissions.content[0].text).accessibility, 'boolean');
    const bad = await client.callTool({ name: 'action', arguments: { app: 'nonexistent.test.app', action: 'set_value' } });
    assert.equal(bad.isError, true);
    assert.match(bad.content[0].text, /requires element/);
    const apps = await client.callTool({ name: 'list_apps', arguments: {} });
    assert.ok(Array.isArray(JSON.parse(apps.content[0].text).apps));
  } finally { await client.close(); }
});

test('app allowlist rejects reads and actions outside its scope', async () => {
  const client = new Client({ name: 'allowlist-test', version: '1' });
  await client.connect(new StdioClientTransport({ command: process.execPath, args: ['src/server.mjs'], env: { ...process.env, OPEN_CUA_ALLOWED_APPS: 'dev.opencomputeruse.fixture' } }));
  try {
    const result = await client.callTool({ name: 'get_app_state', arguments: { app: 'com.apple.finder' } });
    assert.equal(result.isError, true);
    assert.match(result.content[0].text, /outside OPEN_CUA_ALLOWED_APPS/);
  } finally { await client.close(); }
});
