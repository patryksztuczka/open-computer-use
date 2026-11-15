import { execFileSync } from 'node:child_process';

// Bench contexts survive on disk. Never trust a stale PID without checking its command.
export function stopOwnedProcess(pid, requiredCommand) {
  if (!Number.isSafeInteger(pid) || pid <= 1) return false;
  try {
    const command = execFileSync('/bin/ps', ['-p', String(pid), '-o', 'command='], {encoding:'utf8'}).trim();
    if (command !== requiredCommand) return false;
    process.kill(pid, 'SIGTERM');
    return true;
  } catch { return false; }
}
