/**
 * Resource safety guards and measurement utilities:
 * - Enforces disk-backed task directories (never /dev/shm).
 * - Checks Linux host MemAvailable AND cgroup v2 ancestor headroom (>= 16 GiB default).
 * - Checks filesystem free space via `df`.
 * - Enforces bounded compiler job count (<= 4).
 * - Samples process-tree peak RSS (VmHWM/VmRSS from /proc) and disk/artifact bytes.
 */

import { execFileSync } from 'node:child_process';
import { existsSync, lstatSync, mkdirSync, readdirSync, readFileSync, readlinkSync, realpathSync, statSync } from 'node:fs';
import { basename, dirname, join, resolve } from 'node:path';

export const DEFAULT_TASK_ROOT = join(
  process.env.XDG_CACHE_HOME || join(process.env.HOME || '/home/ubuntu', '.cache'),
  'lakeport/tasks'
);

export const HARD_MAX_JOBS = 4;
export const DEFAULT_MIN_MEM_GIB = 16;
export const DEFAULT_MIN_DISK_GIB = 5;

function canonicalDestination(path, seen = new Set()) {
  let current = path;
  const suffix = [];
  for (;;) {
    let stat;
    try { stat = lstatSync(current); }
    catch (error) {
      if (error.code !== 'ENOENT' || dirname(current) === current) throw error;
      suffix.unshift(basename(current));
      current = dirname(current);
      continue;
    }
    if (stat.isSymbolicLink()) {
      if (seen.has(current) || seen.size >= 64) throw new Error('symlink cycle/depth in artifact path');
      seen.add(current);
      return canonicalDestination(resolve(dirname(current), readlinkSync(current), ...suffix), seen);
    }
    return resolve(realpathSync(current), ...suffix);
  }
}

export function assertDiskBackedPath(targetPath, label = 'path') {
  if (!targetPath || typeof targetPath !== 'string') {
    throw new Error(`${label} must be a non-empty disk-backed path`);
  }
  const resolved = resolve(targetPath);
  const canonical = canonicalDestination(resolved);
  if ([resolved, canonical].some(p => p === '/dev/shm' || p.startsWith('/dev/shm/'))) {
    throw new Error(`Refusing ${label} under /dev/shm (${resolved}); must be disk-backed under ${DEFAULT_TASK_ROOT}`);
  }
  return resolved;
}

export function assertBoundedJobs(jobs) {
  const n = Number(jobs);
  if (!Number.isInteger(n) || n < 1 || n > HARD_MAX_JOBS) {
    throw new Error(`Invalid --max-jobs=${jobs}: must be an integer in 1..${HARD_MAX_JOBS}`);
  }
  return n;
}

export function probeHostMemAvailableMiB() {
  try {
    const raw = readFileSync('/proc/meminfo', 'utf8');
    const m = raw.match(/^MemAvailable:\s+(\d+)\s+kB$/m);
    if (!m) return null;
    return Math.floor(Number(m[1]) / 1024);
  } catch {
    return null;
  }
}

export function probeCgroupHeadroomMiB() {
  try {
    const cgRaw = readFileSync('/proc/self/cgroup', 'utf8');
    const v2Line = cgRaw.split('\n').find((l) => l.startsWith('0::'));
    if (!v2Line) return null;
    const rel = v2Line.slice(3).trim();
    const cgRoot = '/sys/fs/cgroup';
    const segs = rel.split('/').filter(Boolean);
    let minHeadroom = null;
    for (let depth = 0; depth <= segs.length; depth++) {
      const dir = depth === 0 ? cgRoot : join(cgRoot, ...segs.slice(0, depth));
      const maxPath = join(dir, 'memory.max');
      const curPath = join(dir, 'memory.current');
      if (!existsSync(maxPath) || !existsSync(curPath)) continue;
      const maxTxt = readFileSync(maxPath, 'utf8').trim();
      const curTxt = readFileSync(curPath, 'utf8').trim();
      if (maxTxt === 'max') continue;
      const maxBytes = Number(maxTxt);
      const curBytes = Number(curTxt);
      if (!Number.isFinite(maxBytes) || !Number.isFinite(curBytes)) continue;
      const headroomMiB = Math.max(0, Math.floor((maxBytes - curBytes) / (1024 * 1024)));
      minHeadroom = minHeadroom === null ? headroomMiB : Math.min(minHeadroom, headroomMiB);
    }
    return minHeadroom;
  } catch {
    return null;
  }
}

export function probeMemoryHeadroom() {
  const hostMemAvailableMiB = probeHostMemAvailableMiB();
  const cgroupHeadroomMiB = probeCgroupHeadroomMiB();
  let effectiveHeadroomMiB = null;
  if (hostMemAvailableMiB !== null && cgroupHeadroomMiB !== null) {
    effectiveHeadroomMiB = Math.min(hostMemAvailableMiB, cgroupHeadroomMiB);
  } else {
    effectiveHeadroomMiB = hostMemAvailableMiB ?? cgroupHeadroomMiB;
  }
  return {
    hostMemAvailableMiB,
    cgroupHeadroomMiB,
    effectiveHeadroomMiB,
  };
}

export function probeDiskAvailableMiB(dirPath) {
  const resolved = assertDiskBackedPath(dirPath, 'disk probe path');
  mkdirSync(resolved, { recursive: true });
  const out = execFileSync('df', ['-Pm', resolved], { encoding: 'utf8' });
  const lines = out.trim().split('\n');
  if (lines.length < 2) return null;
  const cols = lines[lines.length - 1].trim().split(/\s+/);
  const availMiB = Number(cols[3]);
  return Number.isFinite(availMiB) ? availMiB : null;
}

export function assertResourceBudgets({
  taskDir,
  minMemGiB = DEFAULT_MIN_MEM_GIB,
  minDiskGiB = DEFAULT_MIN_DISK_GIB,
  maxJobs = HARD_MAX_JOBS,
  memoryProbe = probeMemoryHeadroom,
  diskProbe = probeDiskAvailableMiB,
} = {}) {
  const resolvedTaskDir = assertDiskBackedPath(taskDir, 'taskDir');
  const boundedJobs = assertBoundedJobs(maxJobs);
  const mem = memoryProbe();
  const minMemMiB = Math.ceil(minMemGiB * 1024);
  if (mem.effectiveHeadroomMiB !== null && mem.effectiveHeadroomMiB < minMemMiB) {
    throw new Error(
      `Insufficient memory headroom: effective=${mem.effectiveHeadroomMiB} MiB ` +
      `(host=${mem.hostMemAvailableMiB} MiB, cgroup=${mem.cgroupHeadroomMiB} MiB) < required ${minMemMiB} MiB (${minMemGiB} GiB)`
    );
  }
  const diskAvailMiB = diskProbe(resolvedTaskDir);
  const minDiskMiB = Math.ceil(minDiskGiB * 1024);
  if (diskAvailMiB !== null && diskAvailMiB < minDiskMiB) {
    throw new Error(
      `Insufficient disk space on ${resolvedTaskDir}: available=${diskAvailMiB} MiB < required ${minDiskMiB} MiB (${minDiskGiB} GiB)`
    );
  }
  return {
    taskDir: resolvedTaskDir,
    maxJobs: boundedJobs,
    memory: mem,
    diskAvailMiB,
  };
}

export function readProcRssKiB(pid) {
  try {
    const raw = readFileSync(`/proc/${pid}/status`, 'utf8');
    const rssM = raw.match(/^VmRSS:\s+(\d+)\s+kB$/m);
    const hwmM = raw.match(/^VmHWM:\s+(\d+)\s+kB$/m);
    return {
      rssKiB: rssM ? Number(rssM[1]) : 0,
      hwmKiB: hwmM ? Number(hwmM[1]) : 0,
    };
  } catch {
    return null;
  }
}

export function listDescendantPids(rootPid) {
  const seen = new Set([rootPid]);
  const queue = [rootPid];
  while (queue.length > 0) {
    const pid = queue.shift();
    try {
      const taskDir = `/proc/${pid}/task`;
      if (!existsSync(taskDir)) continue;
      for (const tid of readdirSync(taskDir)) {
        const chPath = join(taskDir, tid, 'children');
        if (!existsSync(chPath)) continue;
        const txt = readFileSync(chPath, 'utf8').trim();
        if (!txt) continue;
        for (const tok of txt.split(/\s+/)) {
          const child = Number(tok);
          if (Number.isInteger(child) && child > 0 && !seen.has(child)) {
            seen.add(child);
            queue.push(child);
          }
        }
      }
    } catch {
      // Process may have exited between polls.
    }
  }
  return Array.from(seen);
}

/**
 * Terminates a process and all of its descendants (bottom-up), escalating from
 * SIGTERM to SIGKILL if processes remain alive after graceMs.
 */
export async function killProcessTree(rootPid, { graceMs = 2000, detachedGroup = false } = {}) {
  if (!Number.isInteger(rootPid) || rootPid <= 0) return;

  const tryKill = (pid, sig) => {
    try {
      process.kill(pid, sig);
      return true;
    } catch {
      return false;
    }
  };

  const isAlive = (pid) => {
    try {
      process.kill(pid, 0);
      return true;
    } catch {
      return false;
    }
  };

  const initialPids = listDescendantPids(rootPid).reverse();
  if (detachedGroup) {
    tryKill(-rootPid, 'SIGTERM');
  }
  for (const pid of initialPids) {
    tryKill(pid, 'SIGTERM');
  }

  const deadline = Date.now() + Math.max(50, graceMs);
  while (Date.now() < deadline) {
    const alive = listDescendantPids(rootPid).filter(isAlive);
    if (alive.length === 0) return;
    await new Promise((r) => setTimeout(r, 40));
  }

  const remaining = listDescendantPids(rootPid).reverse();
  if (detachedGroup) {
    tryKill(-rootPid, 'SIGKILL');
  }
  for (const pid of remaining) {
    tryKill(pid, 'SIGKILL');
  }
}

/**
 * Periodically samples RSS across a root PID and its descendants.
 */
export function createProcessTreeRssTracker(rootPid, intervalMs = 50) {
  let peakTreeRssKiB = 0;
  let peakSingleHwmKiB = 0;
  let samples = 0;

  const sampleOnce = () => {
    if (!rootPid) return;
    const pids = listDescendantPids(rootPid);
    let treeRss = 0;
    for (const pid of pids) {
      const info = readProcRssKiB(pid);
      if (!info) continue;
      treeRss += info.rssKiB;
      if (info.hwmKiB > peakSingleHwmKiB) peakSingleHwmKiB = info.hwmKiB;
    }
    if (treeRss > peakTreeRssKiB) peakTreeRssKiB = treeRss;
    samples++;
  };

  sampleOnce();
  const timer = setInterval(sampleOnce, intervalMs);
  timer.unref?.();

  return {
    sampleOnce,
    stop() {
      clearInterval(timer);
      sampleOnce();
      return {
        peakTreeRssBytes: peakTreeRssKiB * 1024,
        peakSingleProcessHwmBytes: peakSingleHwmKiB * 1024,
        peakRssBytes: Math.max(peakTreeRssKiB, peakSingleHwmKiB) * 1024,
        samples,
      };
    },
  };
}

export function measureDirBytes(dirPath) {
  if (!dirPath || !existsSync(dirPath)) return 0;
  let total = 0;
  const stack = [dirPath];
  while (stack.length > 0) {
    const cur = stack.pop();
    let entries;
    try {
      entries = readdirSync(cur, { withFileTypes: true });
    } catch {
      continue;
    }
    for (const ent of entries) {
      const full = join(cur, ent.name);
      if (ent.isSymbolicLink()) continue;
      if (ent.isDirectory()) {
        stack.push(full);
      } else if (ent.isFile()) {
        try {
          total += statSync(full).size;
        } catch {
          // File may have been rotated.
        }
      }
    }
  }
  return total;
}

export function measureArtifactBytes(distDir) {
  const keys = [
    ['wasmBytes', 'wasm/app_lp2.wasm'],
    ['wasmGzipBytes', 'wasm/app_lp2.wasm.gz'],
    ['wasmBrotliBytes', 'wasm/app_lp2.wasm.br'],
    ['jsBytes', 'wasm/app_lp2.js'],
    ['cssBytes', 'bundle.css'],
    ['lpcssBytes', 'bundle.lpcss'],
    ['htmlBytes', 'index.html'],
  ];
  const out = { distTotalBytes: measureDirBytes(distDir) };
  for (const [k, rel] of keys) {
    const p = join(distDir, rel);
    out[k] = existsSync(p) ? statSync(p).size : 0;
  }
  return out;
}
