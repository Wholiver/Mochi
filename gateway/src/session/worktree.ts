import * as fs from 'fs';
import * as path from 'path';
import * as os from 'os';
import { exec } from 'child_process';
import { WorktreeSession, WorktreeDiff, WorktreeDiffFile } from '../../../shared/protocol.js';

export class GitWorktreeManager {
  private baseDir: string;

  constructor() {
    this.baseDir = path.join(os.homedir(), '.cache', 'notch-agent', 'worktrees');
    try {
      fs.mkdirSync(this.baseDir, { recursive: true });
    } catch {}
  }

  public async isGitRepo(dir: string): Promise<boolean> {
    return new Promise((resolve) => {
      exec('git rev-parse --is-inside-work-tree', { cwd: dir }, (error) => {
        resolve(!error);
      });
    });
  }

  public async createWorktree(sessionId: string, repoRoot: string): Promise<WorktreeSession> {
    const isRepo = await this.isGitRepo(repoRoot);
    if (!isRepo) {
      // Fallback: use repoRoot directly if not git
      return {
        sessionId,
        worktreePath: repoRoot,
        branchName: 'main',
        baseBranch: 'main',
        createdAt: Date.now(),
      };
    }

    const branchName = `agent/${sessionId}`;
    const worktreePath = path.join(this.baseDir, sessionId);

    // Clean existing if any
    if (fs.existsSync(worktreePath)) {
      await this.cleanupWorktree(sessionId, repoRoot);
    }

    return new Promise((resolve, reject) => {
      exec(`git worktree add -b "${branchName}" "${worktreePath}" HEAD`, { cwd: repoRoot }, (err) => {
        if (err) {
          console.warn(`[GitWorktreeManager] Failed to create worktree, falling back to cwd: ${err.message}`);
          resolve({
            sessionId,
            worktreePath: repoRoot,
            branchName: 'main',
            baseBranch: 'main',
            createdAt: Date.now(),
          });
          return;
        }

        resolve({
          sessionId,
          worktreePath,
          branchName,
          baseBranch: 'HEAD',
          createdAt: Date.now(),
        });
      });
    });
  }

  public async getWorktreeDiff(sessionId: string, repoRoot: string): Promise<WorktreeDiff> {
    const worktreePath = path.join(this.baseDir, sessionId);
    const targetPath = fs.existsSync(worktreePath) ? worktreePath : repoRoot;

    return new Promise((resolve) => {
      exec('git diff HEAD', { cwd: targetPath }, (err, stdout) => {
        const unifiedDiff = stdout || '';
        exec('git status --porcelain', { cwd: targetPath }, (_statusErr, statusOut) => {
          const files: WorktreeDiffFile[] = [];
          const lines = (statusOut || '').split('\n').filter(Boolean);
          for (const line of lines) {
            const statusChar = line.slice(0, 2).trim();
            const filePath = line.slice(3).trim();
            let status: 'added' | 'modified' | 'deleted' = 'modified';
            if (statusChar === '??' || statusChar === 'A') status = 'added';
            else if (statusChar === 'D') status = 'deleted';

            files.push({
              path: filePath,
              status,
              additions: 0,
              deletions: 0,
            });
          }

          resolve({
            sessionId,
            files,
            unifiedDiff,
          });
        });
      });
    });
  }

  public async cleanupWorktree(sessionId: string, repoRoot: string): Promise<void> {
    const worktreePath = path.join(this.baseDir, sessionId);
    const branchName = `agent/${sessionId}`;

    return new Promise((resolve) => {
      exec(`git worktree remove --force "${worktreePath}"`, { cwd: repoRoot }, () => {
        exec(`git branch -D "${branchName}"`, { cwd: repoRoot }, () => {
          try {
            if (fs.existsSync(worktreePath)) {
              fs.rmSync(worktreePath, { recursive: true, force: true });
            }
          } catch {}
          resolve();
        });
      });
    });
  }
}
