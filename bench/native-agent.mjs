import { appendFile } from 'node:fs/promises';
export function instrument(sky, logPath) {
  return new Proxy(sky, { get(target, property) {
    const fn = Reflect.get(target, property);
    if (typeof fn !== 'function') return fn;
    return async args => {
      if (args?.app && args.app !== 'dev.opencomputeruse.fixture') throw new Error('Benchmark is scoped to its fixture');
      const started = Date.now();
      try {
        const result = await fn.call(target, args);
        await appendFile(logPath,JSON.stringify({started,finished:Date.now(),tool:property,args,text:result?.text??null,screenshot:result?.screenshot??null})+'\n');
        return result;
      } catch(error) {
        await appendFile(logPath,JSON.stringify({started,finished:Date.now(),tool:property,args,error:error.message})+'\n');throw error;
      }
    };
  }});
}
