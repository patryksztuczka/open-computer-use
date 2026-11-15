import { readFile } from 'node:fs/promises';
import { root, closeFixture } from './fixture.mjs';
import { stopOwnedProcess } from './owned-process.mjs';
const context = JSON.parse(await readFile(`${root}/evidence/native-trial-context.json`));
stopOwnedProcess(context.witnessPid,`${root}/build/DesktopWitness ${context.witnessPath}`);
await closeFixture();
