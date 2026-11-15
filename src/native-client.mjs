import { spawn } from 'node:child_process';
import { createInterface } from 'node:readline';
import { fileURLToPath } from 'node:url';

export const helperPath = fileURLToPath(new URL('../build/Open Computer Use.app/Contents/MacOS/open-computer-use-native', import.meta.url));

export class NativeClient {
  #child;
  #pending = new Map();
  #next = 0;
  #tail = Promise.resolve();
  #closed = false;
  constructor(executable = helperPath, { timeoutMs = 15_000 } = {}) {
    this.timeoutMs = timeoutMs;
    this.#child = spawn(executable, [], { stdio: ['pipe', 'pipe', 'pipe'] });
    this.#child.stderr.on('data', data => process.stderr.write(data));
    createInterface({ input: this.#child.stdout }).on('line', line => {
      try {
        const message = JSON.parse(line);
        const pending = this.#pending.get(message.id);
        if (!pending) return;
        this.#pending.delete(message.id);
        clearTimeout(pending.timer);
        if (message.error) pending.reject(new Error(message.error));
        else pending.resolve(message.result);
      } catch (error) { this.close(new Error(`Native protocol error: ${error.message}`)); }
    });
    this.#child.on('error', error => this.close(error));
    this.#child.on('exit', (code, signal) => this.close(new Error(`Native helper exited: ${signal ?? code}`)));
    this.#child.stdin.on('error', error => this.close(error));
  }
  call(method, params = {}) {
    const run = this.#tail.then(() => this.#request(method, params));
    this.#tail = run.catch(() => {});
    return run;
  }
  #request(method, params) {
    if (this.#closed) return Promise.reject(new Error('Native helper is closed. Restart the MCP server.'));
    const id = ++this.#next;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => this.close(new Error(`Native ${method} timed out; helper stopped to prevent late actions`)), this.timeoutMs);
      this.#pending.set(id, { resolve, reject, timer });
      this.#child.stdin.write(`${JSON.stringify({ id, method, params })}\n`);
    });
  }
  close(error = new Error('Native helper closed')) {
    if (this.#closed) return;
    this.#closed = true;
    this.#child.kill();
    for (const { reject, timer } of this.#pending.values()) { clearTimeout(timer); reject(error); }
    this.#pending.clear();
  }
}
