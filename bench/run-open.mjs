import { openAdapter } from './open-adapter.mjs';
import { runToolSuite } from './tool-suite.mjs';
const adapter = await openAdapter();
try {
  const result = await runToolSuite(adapter, { trials: Number(process.argv[2] ?? 5) });
  console.log(JSON.stringify({ implementation: result.implementation, successes: result.tasks.filter(t => t.success).length, total: result.tasks.length }));
} finally { await adapter.close(); }
