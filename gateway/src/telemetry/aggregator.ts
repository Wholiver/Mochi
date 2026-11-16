import * as fs from 'fs';
import * as path from 'path';
import * as os from 'os';
import * as readline from 'readline';
import { execFileSync } from 'child_process';
import { ActivityDay, ActivityStats, TelemetryHeatmapResponse } from '../../../shared/protocol.js';

export class LocalTelemetryAggregator {
  private cachedCounts: Map<string, number> | null = null;
  private cacheTimestamp = 0;
  private readonly CACHE_TTL_MS = 60_000;

  public clearCache(): void {
    this.cachedCounts = null;
    this.cacheTimestamp = 0;
  }

  public async getHeatmap(weeks = 22): Promise<TelemetryHeatmapResponse> {
    const validWeeks = typeof weeks === 'number' && weeks > 0 ? weeks : 22;
    const now = Date.now();

    let counts = this.cachedCounts;
    if (!counts || now - this.cacheTimestamp >= this.CACHE_TTL_MS) {
      counts = new Map<string, number>();
      await this.scanNotchAgentLogs(counts);
      this.cachedCounts = counts;
      this.cacheTimestamp = now;
    }

    return this.computeGridAndStats(counts, validWeeks);
  }

  /**
   * Scan NotchAgent's own sessions in ~/.config/notch-agent/sessions.json.
   * Counts only user-initiated prompts (role === 'user') in NotchAgent-owned sessions.
   */
  private async scanNotchAgentLogs(counts: Map<string, number>): Promise<void> {
    const home = os.homedir();
    const configDir = path.join(home, '.config', 'notch-agent');
    if (!fs.existsSync(configDir)) return;

    const sessionsPath = path.join(configDir, 'sessions.json');
    if (fs.existsSync(sessionsPath)) {
      try {
        const content = fs.readFileSync(sessionsPath, 'utf8');
        const sessions = JSON.parse(content);
        if (Array.isArray(sessions)) {
          for (const s of sessions) {
            if (s?.isExternalSynced) continue;
            if (Array.isArray(s?.messages)) {
              for (const msg of s.messages) {
                if (msg?.role !== 'user') continue;
                const ts = msg.timestamp || msg.created_at || msg.createdAt;
                if (ts) {
                  const d = new Date(ts);
                  if (!isNaN(d.getTime())) {
                    const dateStr = this.formatDate(d);
                    counts.set(dateStr, (counts.get(dateStr) || 0) + 1);
                  }
                }
              }
            }
          }
        }
      } catch {}
    }
  }

  /**
   * Scan ~/.claude/history.jsonl (parse entry.timestamp)
   * and all ~/.claude/projects/*\/*.jsonl (parse actual message timestamps, never stat.mtime).
   */
  private async scanClaudeLogs(counts: Map<string, number>): Promise<void> {
    const home = os.homedir();

    // 1. ~/.claude/history.jsonl
    const historyPath = path.join(home, '.claude', 'history.jsonl');
    if (fs.existsSync(historyPath)) {
      try {
        const fileStream = fs.createReadStream(historyPath, { encoding: 'utf8' });
        const rl = readline.createInterface({ input: fileStream, crlfDelay: Infinity });
        for await (const line of rl) {
          if (!line.trim()) continue;
          try {
            const entry = JSON.parse(line);
            if (entry.timestamp) {
              const d = new Date(entry.timestamp);
              if (!isNaN(d.getTime())) {
                const dateStr = this.formatDate(d);
                counts.set(dateStr, (counts.get(dateStr) || 0) + 1);
              }
            }
          } catch {}
        }
      } catch {}
    }

    // 2. ~/.claude/projects/*/*.jsonl
    const projectsDir = path.join(home, '.claude', 'projects');
    if (fs.existsSync(projectsDir)) {
      try {
        const jsonlFiles: string[] = [];
        this.findJsonlFiles(projectsDir, jsonlFiles);

        for (const filePath of jsonlFiles) {
          try {
            const fileStream = fs.createReadStream(filePath, { encoding: 'utf8' });
            const rl = readline.createInterface({ input: fileStream, crlfDelay: Infinity });
            for await (const line of rl) {
              if (!line.trim()) continue;
              try {
                const entry = JSON.parse(line);
                const ts =
                  entry.timestamp ||
                  entry.created_at ||
                  entry.createdAt ||
                  entry.message?.created_at ||
                  entry.message?.timestamp;
                if (ts) {
                  const d = new Date(ts);
                  if (!isNaN(d.getTime())) {
                    const dateStr = this.formatDate(d);
                    counts.set(dateStr, (counts.get(dateStr) || 0) + 1);
                  }
                }
              } catch {}
            }
          } catch {}
        }
      } catch {}
    }
  }

  /**
   * Scan ~/.codex/history.jsonl (parse entry.timestamp),
   * ~/.codex/session_index.jsonl (parse timestamp),
   * rollout logs in ~/.codex/sessions/**\/*.jsonl (parse actual event timestamps, 1 count per event),
   * and sqlite database (thread_turns in ~/.codex/thread_history_1.sqlite).
   */
  private async scanCodexLogs(counts: Map<string, number>): Promise<void> {
    const home = os.homedir();
    const codexDir = path.join(home, '.codex');
    if (!fs.existsSync(codexDir)) return;

    // 1. ~/.codex/history.jsonl
    const histPath = path.join(codexDir, 'history.jsonl');
    if (fs.existsSync(histPath)) {
      try {
        const fileStream = fs.createReadStream(histPath, { encoding: 'utf8' });
        const rl = readline.createInterface({ input: fileStream, crlfDelay: Infinity });
        for await (const line of rl) {
          if (!line.trim()) continue;
          try {
            const entry = JSON.parse(line);
            if (entry.timestamp) {
              const d = typeof entry.timestamp === 'number' ? new Date(entry.timestamp) : new Date(entry.timestamp);
              if (!isNaN(d.getTime())) {
                const dateStr = this.formatDate(d);
                counts.set(dateStr, (counts.get(dateStr) || 0) + 1);
              }
            }
          } catch {}
        }
      } catch {}
    }

    // 2. ~/.codex/session_index.jsonl
    const indexPath = path.join(codexDir, 'session_index.jsonl');
    if (fs.existsSync(indexPath)) {
      try {
        const fileStream = fs.createReadStream(indexPath, { encoding: 'utf8' });
        const rl = readline.createInterface({ input: fileStream, crlfDelay: Infinity });
        for await (const line of rl) {
          if (!line.trim()) continue;
          try {
            const entry = JSON.parse(line);
            const ts = entry.timestamp || entry.updated_at || entry.created_at;
            if (ts) {
              const d = new Date(ts);
              if (!isNaN(d.getTime())) {
                const dateStr = this.formatDate(d);
                counts.set(dateStr, (counts.get(dateStr) || 0) + 1);
              }
            }
          } catch {}
        }
      } catch {}
    }

    // 3. ~/.codex/sessions/**/rollout-*.jsonl
    const sessionsDir = path.join(codexDir, 'sessions');
    if (fs.existsSync(sessionsDir)) {
      try {
        const rolloutFiles: string[] = [];
        this.findJsonlFiles(sessionsDir, rolloutFiles);

        for (const filePath of rolloutFiles) {
          try {
            const fileStream = fs.createReadStream(filePath, { encoding: 'utf8' });
            const rl = readline.createInterface({ input: fileStream, crlfDelay: Infinity });
            for await (const line of rl) {
              if (!line.trim()) continue;
              try {
                const entry = JSON.parse(line);
                const ts =
                  entry.timestamp ||
                  entry.created_at ||
                  entry.payload?.timestamp ||
                  entry.payload?.started_at;
                if (ts) {
                  const d = typeof ts === 'number'
                    ? (ts > 1e11 ? new Date(ts) : new Date(ts * 1000))
                    : new Date(ts);
                  if (!isNaN(d.getTime())) {
                    const dateStr = this.formatDate(d);
                    counts.set(dateStr, (counts.get(dateStr) || 0) + 1);
                  }
                }
              } catch {}
            }
          } catch {}
        }
      } catch {}
    }

    // 4. ~/.codex/thread_history_1.sqlite (query actual thread turns timestamps)
    const sqlitePath = path.join(codexDir, 'thread_history_1.sqlite');
    if (fs.existsSync(sqlitePath)) {
      try {
        const stdout = execFileSync(
          'sqlite3',
          [
            sqlitePath,
            '-json',
            "SELECT strftime('%Y-%m-%d', started_at, 'unixepoch') as day, count(*) as count FROM thread_turns WHERE started_at IS NOT NULL GROUP BY day",
          ],
          { encoding: 'utf8', timeout: 3000 }
        );
        const rows = JSON.parse(stdout);
        if (Array.isArray(rows)) {
          for (const r of rows) {
            if (r.day && r.count) {
              counts.set(r.day, (counts.get(r.day) || 0) + Number(r.count));
            }
          }
        }
      } catch {}
    }
  }

  /**
   * Scan ~/.local/share/opencode/opencode.db using sqlite3 JSON query
   * for actual message timestamps time_created.
   */
  private async scanOpenCodeLogs(counts: Map<string, number>): Promise<void> {
    const home = os.homedir();
    const opencodeDir = path.join(home, '.local', 'share', 'opencode');
    if (!fs.existsSync(opencodeDir)) return;

    const opencodeDb = path.join(opencodeDir, 'opencode.db');
    if (fs.existsSync(opencodeDb)) {
      try {
        const stdout = execFileSync(
          'sqlite3',
          [
            opencodeDb,
            '-json',
            "SELECT strftime('%Y-%m-%d', time_created / 1000, 'unixepoch') as day, count(*) as count FROM message WHERE time_created IS NOT NULL GROUP BY day",
          ],
          { encoding: 'utf8', timeout: 3000 }
        );
        const rows = JSON.parse(stdout);
        if (Array.isArray(rows)) {
          for (const r of rows) {
            if (r.day && r.count) {
              counts.set(r.day, (counts.get(r.day) || 0) + Number(r.count));
            }
          }
        }
      } catch {}
    }
  }

  /**
   * Scan ~/.gemini/antigravity/brain/*\/transcript.jsonl
   * (parse actual step ISO timestamps created_at, never stat.mtime).
   */
  private async scanGeminiLogs(counts: Map<string, number>): Promise<void> {
    const home = os.homedir();
    const brainDir = path.join(home, '.gemini', 'antigravity', 'brain');
    if (!fs.existsSync(brainDir)) return;

    try {
      const convs = fs.readdirSync(brainDir);
      for (const c of convs) {
        let tFile = path.join(brainDir, c, '.system_generated', 'logs', 'transcript.jsonl');
        if (!fs.existsSync(tFile)) {
          tFile = path.join(brainDir, c, 'transcript.jsonl');
          if (!fs.existsSync(tFile)) continue;
        }

        try {
          const content = fs.readFileSync(tFile, 'utf8');
          const lines = content.split('\n');
          for (const line of lines) {
            if (!line.trim()) continue;
            try {
              const entry = JSON.parse(line);
              const ts = entry.created_at || entry.timestamp;
              if (ts) {
                const dStr = typeof ts === 'string'
                  ? ts.slice(0, 10)
                  : new Date(ts).toISOString().slice(0, 10);
                if (/^\d{4}-\d{2}-\d{2}$/.test(dStr)) {
                  counts.set(dStr, (counts.get(dStr) || 0) + 1);
                }
              }
            } catch {}
          }
        } catch {}
      }
    } catch {}
  }

  private computeGridAndStats(counts: Map<string, number>, weeks: number): TelemetryHeatmapResponse {
    const now = new Date();
    const today = new Date(now.getFullYear(), now.getMonth(), now.getDate());

    // Monday-aligned grid projection: Mon=0, Tue=1 ... Sun=6
    const dayOfWeek = today.getDay(); // 0=Sun, 1=Mon ... 6=Sat
    const mondayOffset = (dayOfWeek + 6) % 7; // Mon=0 ... Sun=6
    const endOfWeek = new Date(today);
    endOfWeek.setDate(today.getDate() + (6 - mondayOffset));

    const totalDays = weeks * 7;
    const startDate = new Date(endOfWeek);
    startDate.setDate(endOfWeek.getDate() - (totalDays - 1));

    const days: ActivityDay[] = [];
    let total = 0;
    let todayCount = 0;
    let weekCount = 0;

    const oneWeekAgo = new Date(today);
    oneWeekAgo.setDate(today.getDate() - 6);

    const todayStr = this.formatDate(today);

    for (let i = 0; i < totalDays; i++) {
      const d = new Date(startDate);
      d.setDate(startDate.getDate() + i);
      const isFuture = d > today;
      const dateId = this.formatDate(d);
      const count = isFuture ? 0 : (counts.get(dateId) || 0);

      total += count;
      if (dateId === todayStr) {
        todayCount = count;
      }
      if (d >= oneWeekAgo && d <= today) {
        weekCount += count;
      }

      let level: 0 | 1 | 2 | 3 = 0;
      if (count >= 6) level = 3;
      else if (count >= 3) level = 2;
      else if (count >= 1) level = 1;

      days.push({
        id: dateId,
        date: dateId,
        level,
        count,
      });
    }

    // Active days in the requested grid window up to today
    const activeDays = days.filter((d) => d.count > 0 && d.date <= todayStr).length;

    // Best streak across all recorded history
    const sortedDates = Array.from(counts.keys())
      .filter((k) => k <= todayStr && (counts.get(k) || 0) > 0)
      .sort();

    let bestStreak = 0;
    let currentStreakCount = 0;

    if (sortedDates.length > 0) {
      let run = 1;
      bestStreak = 1;
      for (let i = 1; i < sortedDates.length; i++) {
        const prev = new Date(sortedDates[i - 1] + 'T00:00:00Z');
        const curr = new Date(sortedDates[i] + 'T00:00:00Z');
        const diffDays = Math.round((curr.getTime() - prev.getTime()) / (1000 * 60 * 60 * 24));
        if (diffDays === 1) {
          run++;
          if (run > bestStreak) bestStreak = run;
        } else if (diffDays > 1) {
          run = 1;
        }
      }
    }

    // Current streak (walking backward from today, with morning grace period)
    let checkDate = new Date(today);
    const todayActive = (counts.get(todayStr) || 0) > 0;

    if (!todayActive) {
      // Grace period: check if yesterday was active
      const yesterday = new Date(today);
      yesterday.setDate(today.getDate() - 1);
      const yStr = this.formatDate(yesterday);
      if ((counts.get(yStr) || 0) > 0) {
        checkDate = yesterday;
      }
    }

    while (true) {
      const cStr = this.formatDate(checkDate);
      const cCount = counts.get(cStr) || 0;
      if (cCount > 0) {
        currentStreakCount++;
        checkDate.setDate(checkDate.getDate() - 1);
      } else {
        break;
      }
    }

    if (currentStreakCount > bestStreak) {
      bestStreak = currentStreakCount;
    }

    const stats: ActivityStats = {
      total,
      activeDays,
      currentStreak: currentStreakCount,
      bestStreak,
      todayCount,
      weekCount,
    };

    return {
      weeks,
      days,
      stats,
    };
  }

  private findJsonlFiles(dir: string, out: string[]): void {
    try {
      const entries = fs.readdirSync(dir, { withFileTypes: true });
      for (const ent of entries) {
        const full = path.join(dir, ent.name);
        if (ent.isDirectory()) {
          this.findJsonlFiles(full, out);
        } else if (ent.isFile() && ent.name.endsWith('.jsonl')) {
          out.push(full);
        }
      }
    } catch {}
  }

  private formatDate(d: Date): string {
    const y = d.getFullYear();
    const m = String(d.getMonth() + 1).padStart(2, '0');
    const day = String(d.getDate()).padStart(2, '0');
    return `${y}-${m}-${day}`;
  }
}
