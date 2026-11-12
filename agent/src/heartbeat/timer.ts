import { listRoutines } from "../routines/store.js";

export type HeartbeatHandler = (prompt: string, routineId: string) => Promise<void>;

/**
 * Lightweight heartbeat: polls enabled routines every intervalMs.
 * Schedule matching is intentionally simple (V1):
 * - "every Nm" / "every N m" / "every Nmin"
 * - otherwise fires at most once per hour while enabled (best-effort)
 */
export function startHeartbeat(opts: {
  enabled: boolean;
  intervalMs?: number;
  onFire: HeartbeatHandler;
}): { stop: () => void } {
  if (!opts.enabled) {
    return { stop() {} };
  }

  const intervalMs = opts.intervalMs ?? 60_000;
  const lastFired = new Map<string, number>();

  const timer = setInterval(() => {
    void (async () => {
      const routines = await listRoutines();
      const now = Date.now();
      for (const r of routines) {
        if (!r.enabled) continue;
        const everyMin = parseEveryMinutes(r.schedule);
        const minGap = (everyMin ?? 60) * 60_000;
        const prev = lastFired.get(r.id) ?? 0;
        if (now - prev < minGap) continue;
        lastFired.set(r.id, now);
        try {
          await opts.onFire(r.prompt, r.id);
        } catch (err) {
          console.error("[heartbeat]", r.id, err);
        }
      }
    })();
  }, intervalMs);

  timer.unref?.();

  return {
    stop() {
      clearInterval(timer);
    },
  };
}

function parseEveryMinutes(schedule: string): number | null {
  const m = schedule.trim().match(/^every\s+(\d+)\s*(m|min|minutes)?$/i);
  if (!m) return null;
  return Math.max(1, Number(m[1]));
}
