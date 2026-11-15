import { fileURLToPath } from 'node:url';
import { writeFile, readFile } from 'node:fs/promises';
const server = fileURLToPath(new URL('../src/server.mjs', import.meta.url));
const config = { mcpServers: { 'open-computer-use': { command: process.execPath, args: [server] } } };
const toml = `[mcp_servers.open-computer-use]\ncommand = ${JSON.stringify(process.execPath)}\nargs = [${JSON.stringify(server)}]\nstartup_timeout_sec = 20\ntool_timeout_sec = 60\n`;
await writeFile(new URL('../mcp-config.json', import.meta.url), JSON.stringify(config, null, 2) + '\n');
await writeFile(new URL('../codex-mcp.toml', import.meta.url), toml);
const projectPath = new URL('../.mcp.json', import.meta.url);
const existing = await readFile(projectPath, 'utf8').then(JSON.parse).catch(error => { if (error.code === 'ENOENT') return {}; throw error; });
await writeFile(projectPath, JSON.stringify({ ...existing, mcpServers: { ...existing.mcpServers,
  'open-computer-use': { ...existing.mcpServers?.['open-computer-use'], ...config.mcpServers['open-computer-use'] } } }, null, 2)+'\n');
console.log(JSON.stringify(config, null, 2));
console.log('\nCodex config fragment:\n' + toml);
