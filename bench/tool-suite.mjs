import { writeFile, readFile } from 'node:fs/promises';
import { spawn, execFileSync } from 'node:child_process';
import { performance } from 'node:perf_hooks';
import { root, app, startFixture, closeFixture, oracle, sleep } from './fixture.mjs';

export async function runTrial(adapter, seed, trial) {
  const rows = [];
  const run = async (task, perform, verify) => {
    const before = await oracle(), start = performance.now();
    let error, observation;
    try { await perform(); observation = await adapter.state(); } catch (e) { error = e.message; }
    const ms = performance.now() - start;
    await sleep(70);
    const after = await oracle();
    rows.push({trial, task, ms:Math.round(ms), success:!error && verify(before,after), error:error??null, observationChars:observation?.length??0});
  };
  await adapter.state();
  await run('observe', async()=>{},()=>true);
  await run('set text',()=>adapter.set(adapter.index('test-input'),'Tool benchmark 🦫'),(_,a)=>a.text==='Tool benchmark 🦫');
  await run('raw canvas click',()=>adapter.click(seed.canvas.x+40,seed.canvas.y+40),(b,a)=>a.canvasClicks===b.canvasClicks+1);
  await run('raw canvas drag',()=>adapter.drag(seed.canvas.x+50,seed.canvas.y+50,seed.canvas.x+390,seed.canvas.y+85),(b,a)=>a.canvasDrags===b.canvasDrags+1);
  await run('raw right click',()=>adapter.click(seed.canvas.x+80,seed.canvas.y+50,true),(b,a)=>a.canvasRights===b.canvasRights+1);
  await run('select-all shortcut and type',async()=>{await adapter.focus(adapter.index('test-input'));await adapter.key('super+a');await adapter.type('Shortcut replacement');},(_,a)=>a.text==='Shortcut replacement');
  await run('document scroll',()=>adapter.scroll(seed.scroll.x+60,seed.scroll.y+50),(b,a)=>a.scrollY>b.scrollY);
  if(adapter.paste) await run('clipboard paste',async()=>{await adapter.focus(adapter.index('test-input'));await adapter.key('super+a');await adapter.paste('Paste benchmark 🦫');},(_,a)=>a.text==='Paste benchmark 🦫');
  return rows;
}

export async function runToolSuite(adapter, { trials = 5 } = {}) {
  execFileSync('xcrun', ['swiftc', `${root}/bench/Witness.swift`, '-o', `${root}/build/DesktopWitness`]);
  const rows = [];
  for (let trial = 0; trial < trials; trial++) {
    const seed = await startFixture();
    const witnessPath = `${root}/evidence/${adapter.name}-witness-${trial}.json`;
    const witness = spawn(`${root}/build/DesktopWitness`, [witnessPath]);
    try {
      rows.push(...await runTrial(adapter, seed, trial));
      await sleep(100);
      const desktop = JSON.parse(await readFile(witnessPath, 'utf8'));
      for (const row of rows.filter(r => r.trial === trial)) row.desktop = desktop;
    } finally { witness.kill(); await closeFixture(); }
  }
  const report = { implementation: adapter.name, trials, tasks: rows,
    measurement: 'Each task measures action delivery plus a fresh observation including a screenshot. App launch, initial warmup and oracle delay are excluded.',
    limitations: ['Small custom AppKit fixture, not arbitrary apps', 'Native JPEG and open PNG capture settings differ', 'Foreground/cursor samples are 20ms; human activity can affect them'] };
  await writeFile(`${root}/evidence/${adapter.name}-tool-benchmark.json`, JSON.stringify(report, null, 2));
  return report;
}
