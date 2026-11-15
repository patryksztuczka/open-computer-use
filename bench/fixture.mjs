import { mkdir, writeFile, readFile, unlink } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { NativeClient } from '../src/native-client.mjs';

export const root = fileURLToPath(new URL('..', import.meta.url));
export const app = 'dev.opencomputeruse.fixture';
export const oraclePath = `${root}/evidence/benchmark-fixture-state.json`;
export const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
export async function oracle() { return JSON.parse(await readFile(oraclePath, 'utf8')); }

export async function startFixture() {
  const n = new NativeClient();
  try {
    const running = (await n.call('list_apps')).apps.find(a => a.id === app);
    if (running) process.kill(running.pid, 'SIGTERM');
  } finally { n.close(); }
  await sleep(150);
  await unlink(oraclePath).catch(() => {});
  const bundle = `${root}/build/Open CUA Fixture.app`;
  await mkdir(`${bundle}/Contents/MacOS`, { recursive: true });
  await writeFile(`${bundle}/Contents/Info.plist`, `<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>${app}</string><key>CFBundleExecutable</key><string>Fixture</string><key>CFBundleName</key><string>Open CUA Fixture</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>`);
  execFileSync('xcrun', ['swiftc', `${root}/test/Fixture.swift`, '-o', `${bundle}/Contents/MacOS/Fixture`]);
  execFileSync('codesign', ['--force', '--sign', '-', bundle], { stdio: 'pipe' });
  execFileSync('open', ['-g', bundle, '--args', '--oracle', oraclePath]);
  for (let i = 0; i < 50; i++) {
    try { const data = await oracle(); if (data.pid) return data; } catch {}
    await sleep(100);
  }
  throw new Error('Fixture did not create its independent oracle');
}

export async function closeFixture() {
  try {
    const n = new NativeClient();
    try {
      const running = (await n.call('list_apps')).apps.find(a=>a.id===app);
      if(running && running.pid===(await oracle()).pid) process.kill(running.pid,'SIGTERM');
    } finally { n.close(); }
  } catch {}
}

if (typeof process !== 'undefined' && process.argv[1] === fileURLToPath(import.meta.url)) console.log(JSON.stringify(await startFixture(), null, 2));
