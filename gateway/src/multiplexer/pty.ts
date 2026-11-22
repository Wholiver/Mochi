import * as pty from 'node-pty';
import * as fs from 'fs';
import * as path from 'path';
import { WebSocket } from 'ws';
import { PtyClientFrame, PtyServerFrame } from '../../../shared/protocol.js';

export interface PtyInstance {
  sessionId: string;
  ptyProcess: pty.IPty;
  wsClients: Set<WebSocket>;
  scrollbackBuffer: string[];
  onDataListeners: Set<(data: string) => void>;
  onExitListeners: Set<(exitCode: number, signal?: number) => void>;
  isAlive: boolean;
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

    const instance: PtyInstance = {
      sessionId,
      ptyProcess,
      wsClients: new Set(),
      scrollbackBuffer: [],
      onDataListeners: new Set(),
      onExitListeners: new Set(),
      isAlive: true,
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
        session = this.createSession(sessionId, defaultShell, ['-l'], process.cwd());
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
          }
        }
      } catch (err) {
        console.error('[PtyMultiplexer] Error processing ws message:', err);
      }
    });

    ws.on('close', () => {
      session.wsClients.delete(ws);
    });

    ws.on('error', () => {
      session.wsClients.delete(ws);
    });
  }

  public writeInput(sessionId: string, input: string) {
    const session = this.sessions.get(sessionId);
    if (session && session.isAlive) {
      session.ptyProcess.write(input);
    }
  }

  public killSession(sessionId: string, signal: 'SIGINT' | 'SIGTERM' | 'SIGKILL' = 'SIGTERM') {
    const session = this.sessions.get(sessionId);
    if (session && session.isAlive) {
      try {
        session.ptyProcess.kill(signal);
      } catch {}
      session.isAlive = false;
    }
    this.sessions.delete(sessionId);
  }

  public killAllSessions(signal: 'SIGINT' | 'SIGTERM' | 'SIGKILL' = 'SIGTERM') {
    for (const sessionId of Array.from(this.sessions.keys())) {
      this.killSession(sessionId, signal);
    }
  }
}
