import { execFile } from 'child_process';
import { promisify } from 'util';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';

const execFileAsync = promisify(execFile);

export interface CheckpointSnapshot {
  id: string;
  cwd: string;
  treeHash: string;
  createdAt: number;
}

async function runGit(cwd: string, args: string[], envOverrides?: Record<string, string>): Promise<string> {
  const { stdout } = await execFileAsync('git', args, {
    cwd,
    env: { ...process.env, ...envOverrides },
    maxBuffer: 10 * 1024 * 1024,
  });
  return stdout.trim();
}

export async function isGitRepository(cwd: string): Promise<boolean> {
  try {
    const out = await runGit(cwd, ['rev-parse', '--is-inside-work-tree']);
    return out === 'true';
  } catch {
    return false;
  }
}

/**
 * Captures a non-invasive snapshot of the working tree using a temporary GIT_INDEX_FILE
 * so the user's real index, HEAD, and branch history remain completely untouched.
 */
export async function captureWorkingTreeSnapshot(cwd: string, id: string): Promise<CheckpointSnapshot | null> {
  if (!(await isGitRepository(cwd))) return null;
  const tmpIndex = path.join(os.tmpdir(), `notch-idx-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`);
  try {
    const env = { GIT_INDEX_FILE: tmpIndex };
    // Seed temporary index from HEAD if it exists, otherwise empty
    try {
      await runGit(cwd, ['read-tree', 'HEAD'], env);
    } catch {
      // Unborn repo (no commits yet)
    }
    await runGit(cwd, ['add', '-A'], env);
    const treeHash = await runGit(cwd, ['write-tree'], env);
    if (!treeHash) return null;
    return { id, cwd, treeHash, createdAt: Date.now() };
  } catch {
    return null;
  } finally {
    try {
      fs.unlinkSync(tmpIndex);
    } catch {}
  }
}

/**
 * Safely restores only the files that changed since `snapshot.treeHash`,
 * preserving any uncommitted edits that already existed when the snapshot was taken.
 */
export async function restoreWorkingTreeSnapshot(
  snapshot: CheckpointSnapshot
): Promise<{ success: boolean; revertedFiles: string[]; error?: string }> {
  const { cwd, treeHash } = snapshot;
  if (!(await isGitRepository(cwd))) {
    return { success: false, revertedFiles: [], error: 'Workspace is not a Git repository' };
  }

  const tmpIndexCurrent = path.join(os.tmpdir(), `notch-cur-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`);
  const tmpIndexSnap = path.join(os.tmpdir(), `notch-snap-${Date.now()}-${Math.random().toString(36).slice(2, 8)}`);

  try {
    // 1. Capture current working tree into tmpIndexCurrent to compute exact diff vs snapshot
    try {
      await runGit(cwd, ['read-tree', 'HEAD'], { GIT_INDEX_FILE: tmpIndexCurrent });
    } catch {}
    await runGit(cwd, ['add', '-A'], { GIT_INDEX_FILE: tmpIndexCurrent });
    const currentTree = await runGit(cwd, ['write-tree'], { GIT_INDEX_FILE: tmpIndexCurrent });

    if (currentTree === treeHash) {
      return { success: true, revertedFiles: [] };
    }

    // 2. Find changed files between snapshot tree and current tree
    const diffOut = await runGit(cwd, ['diff-tree', '-r', '--name-status', '--no-renames', treeHash, currentTree]);
    if (!diffOut) {
      return { success: true, revertedFiles: [] };
    }

    const lines = diffOut.split('\n').filter(Boolean);
    const toRestore: string[] = [];
    const toDelete: string[] = [];

    for (const line of lines) {
      const parts = line.split('\t');
      if (parts.length < 2) continue;
      const status = parts[0].trim();
      const filePath = parts.slice(1).join('\t');
      if (status === 'A') {
        // File was added after snapshot -> remove it
        toDelete.push(filePath);
      } else {
        // File was modified or deleted after snapshot -> restore from snapshot tree
        toRestore.push(filePath);
      }
    }

    // 3. Restore modified/deleted files from snapshot tree using tmpIndexSnap
    if (toRestore.length > 0) {
      await runGit(cwd, ['read-tree', treeHash], { GIT_INDEX_FILE: tmpIndexSnap });
      // Batch in chunks to avoid ARG_MAX limits
      const chunkSize = 50;
      for (let i = 0; i < toRestore.length; i += chunkSize) {
        const chunk = toRestore.slice(i, i + chunkSize);
        await runGit(cwd, ['checkout-index', '-f', '--', ...chunk], { GIT_INDEX_FILE: tmpIndexSnap });
      }
    }

    // 4. Delete files added during the reverted turn
    for (const rel of toDelete) {
      const abs = path.resolve(cwd, rel);
      try {
        if (fs.existsSync(abs)) {
          fs.unlinkSync(abs);
        }
      } catch {}
    }

    return {
      success: true,
      revertedFiles: [...toRestore, ...toDelete],
    };
  } catch (err: any) {
    return {
      success: false,
      revertedFiles: [],
      error: err?.message || 'Failed to restore working tree snapshot',
    };
  } finally {
    try { fs.unlinkSync(tmpIndexCurrent); } catch {}
    try { fs.unlinkSync(tmpIndexSnap); } catch {}
  }
}
