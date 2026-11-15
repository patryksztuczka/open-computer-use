import { readFile, writeFile } from 'node:fs/promises';
import { root, oracle, closeFixture } from './fixture.mjs';
import { stopOwnedProcess } from './owned-process.mjs';
const context=JSON.parse(await readFile(`${root}/evidence/agent-context.json`));
const actual=await oracle();
const desktop=JSON.parse(await readFile(context.witnessPath));
const checks={input:actual.text==='Agent benchmark ready',counter:actual.count===3,canvasClicks:actual.canvasClicks===2,drag:actual.canvasDrags===1,rightClick:actual.canvasRights===1,scroll:actual.scrollY>=14};
const audit=(await readFile(context.auditPath,'utf8').catch(()=>'')).trim().split('\n').filter(Boolean).map(line=>JSON.parse(line));
const report={arm:context.arm,checks,success:Object.values(checks).every(Boolean),actual,desktop,calls:audit.length,
  toolSpanMs:audit.length?audit.at(-1).finished-audit[0].started:null,setupAt:context.setupAt,scoredAt:new Date().toISOString()};
await writeFile(`${root}/evidence/${context.arm}-agent-result.json`,JSON.stringify(report,null,2));
stopOwnedProcess(context.witnessPid,`${root}/build/DesktopWitness ${context.witnessPath}`);
if (context.awakePid) stopOwnedProcess(context.awakePid,'/usr/bin/caffeinate -di -t 300');
if (context.previousMcp) await writeFile(`${root}/.mcp.json`,context.previousMcp);
await closeFixture();
console.log(JSON.stringify(report,null,2));
