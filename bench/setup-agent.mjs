import { spawn } from 'node:child_process';
import { writeFile, unlink, readFile } from 'node:fs/promises';
import { root, startFixture } from './fixture.mjs';
const arm = process.argv[2];
if (!['codex-native','claude-open'].includes(arm)) throw new Error('Expected codex-native or claude-open');
const seed = await startFixture();
const awake = spawn('/usr/bin/caffeinate', ['-di', '-t', '300'], {stdio:'ignore',detached:true});
awake.unref();
const witnessPath = `${root}/evidence/${arm}-agent-witness.json`;
const witness = spawn(`${root}/build/DesktopWitness`, [witnessPath], { stdio: 'ignore', detached: true });
witness.unref();
const auditPath = `${root}/evidence/${arm === 'codex-native' ? 'codex' : 'claude'}-agent-audit.jsonl`;
let previousMcp;
if (arm === 'claude-open') {
  previousMcp = await readFile(`${root}/.mcp.json`, 'utf8').catch(()=>null);
  const config = previousMcp ? JSON.parse(previousMcp) : {};
  config.mcpServers ??= {};
  config.mcpServers['open-computer-use'] = {command:process.execPath,args:[`${root}/src/server.mjs`],env:{OPEN_CUA_ALLOWED_APPS:'dev.opencomputeruse.fixture',OPEN_CUA_AUDIT_PATH:auditPath}};
  await writeFile(`${root}/.mcp.json`,JSON.stringify(config,null,2)+'\n');
}
await unlink(auditPath).catch(()=>{});
const context = { arm, seed, witnessPath, witnessPid: witness.pid, awakePid: awake.pid, previousMcp, setupAt: new Date().toISOString(), auditPath };
await writeFile(`${root}/evidence/agent-context.json`,JSON.stringify(context,null,2));
console.log(JSON.stringify({arm,fixturePid:seed.pid,witnessPid:witness.pid}));
