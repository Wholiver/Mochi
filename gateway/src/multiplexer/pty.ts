import * as pty from 'node-pty';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { WebSocket } from 'ws';
import { PtyClientFrame, PtyServerFrame } from '../../../shared/protocol.js';

export type PtyActivityState = 'idle' | 'busy';

export interface PtyInstance {
  sessionId: string;
  shellName: string;
  ptyProcess: pty.IPty;
  wsClients: Set<WebSocket>;
  scrollbackBuffer: string[];
  onDataListeners: Set<(data: string) => void>;
  onExitListeners: Set<(exitCode: number, signal?: number) => void>;
  isAlive: boolean;
  activityState: PtyActivityState;
  foregroundProcess?: string;
  statusTimer?: NodeJS.Timeout;
}

const KNOWN_SHELL_NAMES = new Set([
  'zsh', 'bash', 'sh', 'fish', 'dash', 'ksh', 'tcsh', 'csh', 'nu', 'elvish', 'pwsh',
]);

function normalizeProcessName(rawName: string | undefined): string {
  if (!rawName) return '';
  return path.basename(rawName.trim()).replace(/^-+/, '');
}

export function stripAnsi(text: string): string {
  return text.replace(
    /[\u001b\u009b][[()#;?]*(?:[0-9]{1,4}(?:;[0-9]{0,4})*)?[0-9A-ORZcf-nqry=><]/g,
    ''
  );
}

function ensureSpawnHelperExecutable() {
  try {
    const ptyRoot = path.dirname(require.resolve('node-pty/package.json'));
    const prebuildsDir = path.join(ptyRoot, 'prebuilds');
    if (fs.existsSync(prebuildsDir)) {
      const archs = fs.readdirSync(prebuildsDir);
      for (const a of archs) {
        const helper = path.join(prebuildsDir, a, 'spawn-helper');
        if (fs.existsSync(helper)) {
          fs.chmodSync(helper, 0o755);
        }
      }
    }
  } catch {}
}

export class PtyMultiplexer {
  private sessions = new Map<string, PtyInstance>();
  private readonly MAX_SCROLLBACK = 5000;

  constructor() {
    ensureSpawnHelperExecutable();
  }

  public createSession(
    sessionId: string,
    command: string,
    args: string[],
    cwd: string,
    env?: Record<string, string>
  ): PtyInstance {
    // If existing session is alive, kill or reuse
    const existing = this.sessions.get(sessionId);
    if (existing && existing.isAlive) {
      existing.ptyProcess.kill();
    }

    const mergedEnv: Record<string, string> = {
      ...process.env as Record<string, string>,
      TERM: 'xterm-256color',
      COLORTERM: 'truecolor',
      FORCE_COLOR: '3',
      ...env,
    };

    let ptyProcess: pty.IPty;
    try {
      ptyProcess = pty.spawn(command, args, {
        name: 'xterm-256color',
        cols: 120,
        rows: 30,
        cwd,
        env: mergedEnv,
      });
    } catch (err) {
      console.error(`[PtyMultiplexer] Failed to spawn pty with node-pty for ${command}:`, err);
      throw err;
    }

    const shellName = normalizeProcessName(command) || 'zsh';
    const instance: PtyInstance = {
      sessionId,
      shellName,
      ptyProcess,
      wsClients: new Set(),
      scrollbackBuffer: [],
      onDataListeners: new Set(),
      onExitListeners: new Set(),
      isAlive: true,
      activityState: 'idle',
    };

    ptyProcess.onData((data: string) => {
      // Retain scrollback
      instance.scrollbackBuffer.push(data);
      if (instance.scrollbackBuffer.length > this.MAX_SCROLLBACK) {
        instance.scrollbackBuffer.shift();
      }

      // Broadcast to WebSocket clients
      const frame: PtyServerFrame = { type: 'output', data };
      const serialized = JSON.stringify(frame);
      for (const client of instance.wsClients) {
        if (client.readyState === WebSocket.OPEN) {
          try {
            client.send(serialized);
          } catch {}
        }
      }

      // Trigger listeners
      for (const listener of instance.onDataListeners) {
        try {
          listener(data);
        } catch {}
      }
    });

    ptyProcess.onExit(({ exitCode, signal }) => {
      instance.isAlive = false;
      this.stopStatusPolling(instance);
      if (instance.activityState !== 'idle' || instance.foregroundProcess) {
        instance.activityState = 'idle';
        instance.foregroundProcess = undefined;
        this.broadcastStatus(instance);
      }
      const frame: PtyServerFrame = {
        type: 'exit',
        exitCode,
        signal: signal ? String(signal) : undefined,
      };
      const serialized = JSON.stringify(frame);
      for (const client of instance.wsClients) {
        if (client.readyState === WebSocket.OPEN) {
          try {
            client.send(serialized);
          } catch {}
        }
      }

      for (const listener of instance.onExitListeners) {
        try {
          listener(exitCode, signal);
        } catch {}
      }
    });

    this.sessions.set(sessionId, instance);
    return instance;
  }

  public getSession(sessionId: string): PtyInstance | undefined {
    return this.sessions.get(sessionId);
  }

  public attachWebSocket(sessionId: string, ws: WebSocket) {
    let session = this.sessions.get(sessionId);
    if (!session || !session.isAlive) {
      try {
        const defaultShell = process.env.SHELL || '/bin/zsh';
        const homeDir = os.homedir() || process.env.HOME || process.cwd();
        session = this.createSession(sessionId, defaultShell, ['-l'], homeDir);
      } catch (err) {
        // Send error frame and close
        const errFrame: PtyServerFrame = {
          type: 'output',
          data: `\r\n\x1b[31m[Mochi] Failed to spawn terminal shell for ${sessionId}: ${err}\x1b[0m\r\n`,
        };
        if (ws.readyState === WebSocket.OPEN) {
          try { ws.send(JSON.stringify(errFrame)); } catch {}
        }
        return;
      }
    }

    session.wsClients.add(ws);
    this.syncSessionStatus(session, true);
    this.startStatusPolling(session);

    // Replay scrollback buffer on connect
    if (session.scrollbackBuffer.length > 0) {
      const replayFrame: PtyServerFrame = {
        type: 'replay',
        data: session.scrollbackBuffer.join(''),
      };
      if (ws.readyState === WebSocket.OPEN) {
        try { ws.send(JSON.stringify(replayFrame)); } catch {}
      }
    }

    ws.on('message', (raw: string | Buffer) => {
      try {
        const text = typeof raw === 'string' ? raw : raw.toString('utf8');
        const frame = JSON.parse(text) as PtyClientFrame;

        if (frame.type === 'input') {
          if (session.isAlive) {
            session.ptyProcess.write(frame.data);
            if (frame.data.includes('\r') || frame.data.includes('\n')) {
              setTimeout(() => this.syncSessionStatus(session), 80);
            }
          }
        } else if (frame.type === 'resize') {
          if (session.isAlive && frame.cols > 0 && frame.rows > 0) {
            session.ptyProcess.resize(frame.cols, frame.rows);
          }
        } else if (frame.type === 'signal') {
          if (session.isAlive) {
            if (frame.signal === 'SIGINT') session.ptyProcess.kill('SIGINT');
            else if (frame.signal === 'SIGTERM') session.ptyProcess.kill('SIGTERM');
            else if (frame.signal === 'SIGKILL') session.ptyProcess.kill('SIGKILL');
            setTimeout(() => this.syncSessionStatus(session), 60);
          }
        }
      } catch (err) {
        console.error('[PtyMultiplexer] Error processing ws message:', err);
      }
    });

    ws.on('close', () => {
      session.wsClients.delete(ws);
      if (session.wsClients.size === 0) {
        this.stopStatusPolling(session);
      }
    });

    ws.on('error', () => {
      session.wsClients.delete(ws);
      if (session.wsClients.size === 0) {
        this.stopStatusPolling(session);
      }
    });
  }

  private detectActivity(session: PtyInstance): { state: PtyActivityState; processName?: string } {
    if (!session.isAlive) {
      return { state: 'idle' };
    }
    let rawProc = '';
    try {
      rawProc = session.ptyProcess.process;
    } catch {
      return { state: 'idle' };
    }
    const procName = normalizeProcessName(rawProc);
    if (!procName || procName === session.shellName || KNOWN_SHELL_NAMES.has(procName)) {
      return { state: 'idle' };
    }
    return { state: 'busy', processName: procName };
  }

  private broadcastStatus(session: PtyInstance) {
    const frame: PtyServerFrame = {
      type: 'status',
      state: session.activityState,
      ...(session.foregroundProcess ? { processName: session.foregroundProcess } : {}),
    };
    const serialized = JSON.stringify(frame);
    for (const client of session.wsClients) {
      if (client.readyState === WebSocket.OPEN) {
        try {
          client.send(serialized);
        } catch {}
      }
    }
  }

  private syncSessionStatus(session: PtyInstance, forceBroadcast = false) {
    const next = this.detectActivity(session);
    const changed =
      next.state !== session.activityState ||
      next.processName !== session.foregroundProcess;
    session.activityState = next.state;
    session.foregroundProcess = next.processName;
    if (changed || forceBroadcast) {
      this.broadcastStatus(session);
    }
  }

  private startStatusPolling(session: PtyInstance) {
    if (session.statusTimer || !session.isAlive || session.wsClients.size === 0) return;
    session.statusTimer = setInterval(() => {
      if (!session.isAlive || session.wsClients.size === 0) {
        this.stopStatusPolling(session);
        return;
      }
      this.syncSessionStatus(session);
    }, 400);
  }

  private stopStatusPolling(session: PtyInstance) {
    if (session.statusTimer) {
      clearInterval(session.statusTimer);
      session.statusTimer = undefined;
    }
  }

  public writeInput(sessionId: string, input: string) {
    const session = this.sessions.get(sessionId);
    if (session && session.isAlive) {
      session.ptyProcess.write(input);
    }
  }

  public killSession(sessionId: string, signal: 'SIGINT' | 'SIGTERM' | 'SIGKILL' = 'SIGTERM') {
    const session = this.sessions.get(sessionId);
    if (session) {
      this.stopStatusPolling(session);
      if (session.isAlive) {
        try {
          session.ptyProcess.kill(signal);
        } catch {}
        session.isAlive = false;
      }
    }
    this.sessions.delete(sessionId);
  }

  public killAllSessions(signal: 'SIGINT' | 'SIGTERM' | 'SIGKILL' = 'SIGTERM') {
    for (const sessionId of Array.from(this.sessions.keys())) {
      this.killSession(sessionId, signal);
    }
  }
}
