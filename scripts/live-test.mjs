import { mkdir, writeFile } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { performance } from 'node:perf_hooks';
import assert from 'node:assert/strict';
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';

const root = fileURLToPath(new URL('..', import.meta.url));
const app = 'dev.opencomputeruse.fixture';
const bundle = `${root}/build/Open CUA Fixture.app`;
await mkdir(`${bundle}/Contents/MacOS`, { recursive: true });
await writeFile(`${bundle}/Contents/Info.plist`, `<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>${app}</string><key>CFBundleExecutable</key><string>Fixture</string><key>CFBundleName</key><string>Open CUA Fixture</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>`);
execFileSync('xcrun', ['swiftc', `${root}/test/Fixture.swift`, '-o', `${bundle}/Contents/MacOS/Fixture`]);
execFileSync('codesign', ['--force', '--sign', '-', bundle], { stdio: 'pipe' });
const client = new Client({ name: 'open-cua-live-test', version: '1' });
await client.connect(new StdioClientTransport({ command: process.execPath, args: [`${root}/src/server.mjs`] }));
let pid;
const results = [];
async function call(name, args = {}) {
  const start = performance.now();
  const response = await client.callTool({ name, arguments: args });
  results.push({ tool: name, ms: Math.round(performance.now() - start), isError: !!response.isError });
  return { response, data: JSON.parse(response.content[0].text) };
}
const findElement = (tree, identifier) => {
  const line = tree.split('\n').find(line => line.includes(`id="${identifier}"`));
  assert.ok(line, `Missing element ${identifier}: ${tree}`);
  return Number(line.match(/\[(\d+)\]/)[1]);
};
try {
  const { data: permissions } = await call('permissions');
  assert.equal(permissions.accessibility, true, 'Grant Accessibility first with npm run doctor -- --request');
  assert.equal(permissions.sessionLocked, false, 'Unlock the Mac before running live tests');
  const { data: existing } = await call('list_apps');
  assert.ok(!existing.apps.some(item => item.id === app), 'Close the test fixture before running live tests');
  const { data: opened } = await call('open_app', { app: bundle });
  pid = opened.pid;
  let state;
  for (let attempt = 0; attempt < 20; attempt++) {
    ({ data: state } = await call('get_app_state', { app, diff: false }));
    if (state.tree.includes('test-input')) break;
    await new Promise(resolve => setTimeout(resolve, 100));
  }
  await writeFile(`${root}/evidence/live-initial-state.json`, JSON.stringify(state, null, 2));
  const textIndex = findElement(state.tree, 'test-input');
  const { response: set } = await call('action', { app, action: 'set_value', element: textIndex, snapshot: state.snapshot, text: 'Independent MCP works' });
  assert.ok(!set.isError);
  const staleSnapshot = state.snapshot;
  ({ data: state } = await call('get_app_state', { app, diff: false }));
  assert.match(state.tree, /Independent MCP works/);
  const stale = await client.callTool({ name: 'action', arguments: { app, action: 'click', element: textIndex, snapshot: staleSnapshot } });
  assert.equal(stale.isError, true);
  const button = findElement(state.tree, 'test-increment');
  const { data: batch } = await call('batch', { app, actions: [{ action: 'click', element: button, snapshot: state.snapshot }] });
  assert.ok(!batch.error, batch.error);
  assert.equal(batch.completed[0].method, 'AXPress');
  assert.match(batch.state.tree, /Count: 1/);
  const { data: unchanged } = await call('get_app_state', { app });
  assert.equal(unchanged.isDiff, true);
  assert.equal(unchanged.tree, 'UI unchanged');
  const { data: coordinateState } = await call('get_app_state', { app, diff: false });
  const buttonLine = coordinateState.tree.split('\n').find(line => line.includes('id="test-increment"'));
  const [, bx, by, bw, bh] = buttonLine.match(/frame=(-?\d+),(-?\d+),(\d+),(\d+)/).map(Number);
  const coordinateClick = await call('batch', { app, actions: [{ action: 'click', x: bx + bw / 2, y: by + bh / 2 }] });
  const backgroundCoordinateClickWorked = coordinateClick.data.state.tree.includes('Count: 2');
  assert.equal(backgroundCoordinateClickWorked, true, 'Coordinate hit-test click failed');
  const rawClick = await call('batch', { app, actions: [{ action: 'click', x: bx + bw / 2, y: by + bh / 2, raw: true }] });
  const rawBackgroundClickWorked = rawClick.data.state.tree.includes('Count: 3');
  assert.equal(rawBackgroundClickWorked, true, 'Raw mouse click did not reach native button');
  const { data: canvasState } = await call('get_app_state', { app, diff: false });
  const canvasLine = canvasState.tree.split('\n').find(line => line.includes('id="test-canvas"'));
  const [, cx, cy, cw, ch] = canvasLine.match(/frame=(-?\d+),(-?\d+),(\d+),(\d+)/).map(Number);
  const pointer = await call('batch', { app, actions: [
    { action: 'click', x: cx + 40, y: cy + 40, raw: true },
    { action: 'drag', x: cx + 50, y: cy + 50, toX: cx + cw - 40, toY: cy + ch - 30 },
    { action: 'scroll', x: cx + 80, y: cy + 60, dy: 120 }
  ] });
  const canvasResult = pointer.data.state?.tree ?? '';
  const canvasMouseWorked = /Canvas clicks: [1-9]/.test(canvasResult);
  const canvasDragWorked = /drags: [1-9]/.test(canvasResult);
  const canvasWheelWorked = /wheels: [1-9]/.test(canvasResult);
  assert.ok(canvasMouseWorked && canvasDragWorked && canvasWheelWorked, 'Raw canvas input did not reach the view');
  await writeFile(`${root}/evidence/live-background-debug.json`, JSON.stringify({rawBackgroundClickWorked,canvasMouseWorked,canvasDragWorked,canvasWheelWorked,canvasResult,pointer:pointer.data},null,2));
  const outOfBounds = await client.callTool({ name: 'action', arguments: { app, action: 'click', x: -99999, y: -99999 } });
  assert.equal(outOfBounds.isError, true);
  const appsBefore = (await call('list_apps')).data.apps.filter(a => a.active).map(a => a.id);
  const { data: fresh } = await call('get_app_state', { app, diff: false });
  await call('action', { app, action: 'focus', element: findElement(fresh.tree, 'test-input'), snapshot: fresh.snapshot });
  const keyResult = await call('batch', { app, actions: [{ action: 'press_key', key: 'cmd+a' }, { action: 'type_text', text: 'Keyboard verified' }] });
  const backgroundKeyboardWorked = keyResult.data.state.tree.includes('Keyboard verified');
  assert.equal(backgroundKeyboardWorked, true, 'Process-targeted keyboard input failed in the native fixture');
  const backgroundSelectAllShortcutWorked = keyResult.data.state.tree.includes('value="Keyboard verified"');
  assert.equal(backgroundSelectAllShortcutWorked, true, 'Cmd+A did not replace the complete input value');
  const { data: selectionState } = await call('get_app_state', { app, diff: false });
  const inputLine = selectionState.tree.split('\n').find(line => line.includes('id="test-input"'));
  const inputValue = JSON.parse(inputLine.match(/value=("(?:\\.|[^"\\])*")/)[1]);
  const selected = await call('batch', { app, actions: [
    { action: 'select_text', element: findElement(selectionState.tree, 'test-input'), snapshot: selectionState.snapshot, text: inputValue },
    { action: 'type_text', text: 'Selected text replaced: zażółć 🦫' }
  ] });
  assert.ok(!selected.response.isError, selected.response.content[0].text);
  assert.match(selected.data.state.tree, /value="Selected text replaced: zażółć 🦫"/);
  const paste = await call('batch', { app, actions: [{ action: 'press_key', key: 'cmd+a' }, { action: 'paste', text: 'Clipboard paste verified: 🦫' }] });
  assert.ok(!paste.response.isError, paste.response.content[0].text);
  assert.match(paste.data.state.tree, /value="Clipboard paste verified: 🦫"/);
  assert.equal(paste.data.completed[1].clipboardRestored, true);
  const appsAfter = (await call('list_apps')).data.apps.filter(a => a.active).map(a => a.id);
  assert.deepEqual(appsAfter, appsBefore, 'Background actions changed the foreground app');
  const { data: beforeScroll } = await call('get_app_state', { app, diff: false });
  const scrollLine = beforeScroll.tree.split('\n').find(line => line.includes('AXScrollArea'));
  const scrollIndex = Number(scrollLine.match(/\[(\d+)\]/)[1]);
  const scrolled = await call('batch', { app, actions: [{ action: 'perform_action', element: scrollIndex, snapshot: beforeScroll.snapshot, name: 'AXScrollDownByPage' }] });
  const axScrollActionWorked = !scrolled.response.isError && scrolled.data.state.tree !== 'UI unchanged';
  const [, sx, sy, sw, sh] = scrollLine.match(/frame=(-?\d+),(-?\d+),(\d+),(\d+)/).map(Number);
  const wheelScroll = await call('batch', { app, actions: [{ action: 'scroll', x: sx + 40, y: sy + 40, dy: 180 }] });
  const documentScrollWorked = /AXScrollBar value="0\.[0-9]*[1-9]/.test(wheelScroll.data.state.tree);
  assert.equal(documentScrollWorked, true, 'Wheel did not scroll document');
  let screenshot = { tested: false };
  if (permissions.screenRecording) {
    const { response, data } = await call('screenshot', { app });
    assert.ok(!response.isError, response.content[0].text);
    const image = response.content.find(block => block.type === 'image');
    assert.ok(image);
    const bytes = Buffer.from(image.data, 'base64');
    assert.equal(bytes.subarray(0, 8).toString('hex'), '89504e470d0a1a0a');
    await writeFile(`${root}/evidence/live-fixture.png`, bytes);
    screenshot = { tested: true, bytes: bytes.length, ...data.screenshot };
  }
  const report = { date: new Date().toISOString(), permissions: { accessibility: permissions.accessibility, screenRecording: permissions.screenRecording },
    verified: ['MCP handshake and tools', 'background app launch', 'AX set_value readback', 'AXPress counter readback', 'stale snapshot rejection', 'tree diff', 'coordinate AX hit-test click', 'AX text selection and Unicode replacement', 'out-of-bounds click rejection', 'foreground unchanged'],
    backgroundKeyboardWorked, backgroundSelectAllShortcutWorked, backgroundCoordinateClickWorked, rawBackgroundClickWorked,
    canvasMouseWorked, canvasDragWorked, canvasWheelWorked, canvasResult, documentScrollWorked, clipboardRestored: true,
    coordinateClickMethod: coordinateClick.data.completed[0]?.method,
    axScrollAction: { worked: axScrollActionWorked, error: scrolled.data.error ?? null },
    rawBackgroundMouseDelivery: rawBackgroundClickWorked ? 'Window-tagged raw click verified' : 'Raw click did not increment fixture button',
    screenshot, timings: results };
  await writeFile(`${root}/evidence/live-test.json`, JSON.stringify(report, null, 2));
  console.log(JSON.stringify(report, null, 2));
} finally {
  await client.close();
  if (pid) process.kill(pid, 'SIGTERM');
}
