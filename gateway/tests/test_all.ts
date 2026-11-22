import assert from 'assert';
import fs from 'fs';
import os from 'os';
import path from 'path';
import { AgentDiscoveryService } from '../src/discovery/agents.js';
import { LocalTelemetryAggregator } from '../src/telemetry/aggregator.js';
import { StreamJsonTransformer } from '../src/multiplexer/streamJson.js';
import { PtyMultiplexer, PtyInstance, stripAnsi } from '../src/multiplexer/pty.js';
import { CodexAdapter } from '../src/adapters/codexAdapter.js';
import { AcpAdapter } from '../src/adapters/acpAdapter.js';
import { ClaudeAdapter } from '../src/adapters/claudeAdapter.js';
import { SseEvent } from '../../shared/protocol.js';

async function runTests() {
  console.log('🧪 Starting Mochi Gateway Test Suite...\n');

  // 1. Discovery
  console.log('▶ Discovery');
  const discovery = new AgentDiscoveryService();
  assert(discovery.getSearchPaths().length > 0, 'Search paths should not be empty');
  const agents = await discovery.discoverAgents();
  assert(Array.isArray(agents) && agents.length > 0, 'Should discover agent candidates');
  assert(agents.some((a) => a.id === 'claude-code'), 'Claude Code candidate should be registered');
  assert(agents.some((a) => a.id === 'opencode'), 'OpenCode candidate should be registered');
  console.log(`  ✓ ${agents.length} candidates`);

  // 2. Telemetry heatmap shape
  console.log('\n▶ Telemetry');
  const aggregator = new LocalTelemetryAggregator();
  const heatmap = await aggregator.getHeatmap(22);
  assert.strictEqual(heatmap.weeks, 22);
  assert.strictEqual(heatmap.days.length, 154);
  assert(heatmap.stats.bestStreak >= heatmap.stats.currentStreak);
  assert(heatmap.days[0].id.match(/^\d{4}-\d{2}-\d{2}$/));
  console.log(`  ✓ 22-week heatmap: total=${heatmap.stats.total}`);

  // 3. ANSI + stream-json
  console.log('\n▶ Stream transform');
  assert.strictEqual(
    stripAnsi('\u001b[31mError\u001b[0m: \u001b[1;32mok\u001b[0m\r\n'),
    'Error: ok\r\n'
  );
  const transformer = new StreamJsonTransformer();
  const events: SseEvent[] = [];
  const push = (obj: unknown) =>
    transformer.pushChunk(JSON.stringify(obj) + '\n', (e) => events.push(e));
  push({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: 'hi' } });
  push({
    type: 'content_block_start',
    index: 1,
    content_block: { type: 'tool_use', id: 'call_1', name: 'Bash', input: { command: 'swift test' } },
  });
  push({ type: 'tool_result', tool_use_id: 'call_1', content: 'ok', is_error: false });
  assert(events.some((e) => e.type === 'text_delta' && (e as any).content === 'hi'));
  assert(events.some((e) => e.type === 'tool_start' && (e as any).tool === 'Bash'));
  assert(events.some((e) => e.type === 'tool_result' && (e as any).callId === 'call_1'));
  console.log(`  ✓ ${events.length} SSE events`);

  // 4. PTY
  console.log('\n▶ PtyMultiplexer');
  const ptyMux = new PtyMultiplexer();
  await new Promise<void>((resolve, reject) => {
    try {
      const ptyInst = ptyMux.createSession('test-session-pty-01', '/bin/echo', ['Mochi PTY Alive'], process.cwd());
      let outputData = '';
      ptyInst.onDataListeners.add((data) => {
        outputData += data;
      });
      ptyInst.onExitListeners.add((code) => {
        try {
          assert(outputData.includes('Mochi PTY Alive'));
          assert.strictEqual(code, 0);
          resolve();
        } catch (err) {
          reject(err);
        }
      });
    } catch (err) {
      reject(err);
    }
  });
  console.log('  ✓ PTY echo ok');

  // 5. CodexAdapter cancel isolation (fake PTY)
  console.log('\n▶ CodexAdapter cancel isolation');
  {
    interface FakePty {
      instance: PtyInstance;
      emitData: (s: string) => void;
      emitExit: (code: number) => void;
    }
    const createdPtys: FakePty[] = [];
    const fakeMux = {
      createSession: (sessionId: string): PtyInstance => {
        const onDataListeners = new Set<(d: string) => void>();
        const onExitListeners = new Set<(code: number, sig?: number) => void>();
        const instance = {
          sessionId,
          ptyProcess: {
            kill: () => {
              setTimeout(() => {
                instance.isAlive = false;
                for (const l of onExitListeners) l(130);
              }, 25);
            },
            write: () => {},
          },
          wsClients: new Set(),
          scrollbackBuffer: [],
          onDataListeners,
          onExitListeners,
          isAlive: true,
        } as unknown as PtyInstance;
        const entry: FakePty = {
          instance,
          emitData: (s: string) => {
            for (const l of onDataListeners) l(s);
          },
          emitExit: (code: number) => {
            instance.isAlive = false;
            for (const l of onExitListeners) l(code);
          },
        };
        createdPtys.push(entry);
        return instance;
      },
    } as unknown as PtyMultiplexer;

    const adapter = new CodexAdapter({
      sessionId: 'sess-cancel-test',
      providerId: 'codex-pty-test',
      binaryPath: 'codex',
      cwd: process.cwd(),
      ptyMultiplexer: fakeMux,
      onEvent: () => {},
    });

    const t1 = adapter.sendPrompt({ prompt: 'turn 1' });
    createdPtys[0].emitData(
      JSON.stringify({ type: 'thread.started', thread_id: 'thread-123' }) +
        '\n' +
        JSON.stringify({ type: 'item.completed', item: { type: 'agent_message', text: 'hello' } }) +
        '\n'
    );
    createdPtys[0].emitExit(0);
    await t1;
    assert.strictEqual(adapter.getProviderSessionId(), 'thread-123');

    adapter.setEventHandler(() => {});
    const t2 = adapter.sendPrompt({ prompt: 'turn 2 cancelled' });
    await adapter.cancel();
    await t2;

    const t3Events: SseEvent[] = [];
    adapter.setEventHandler((ev) => t3Events.push(ev));
    const t3 = adapter.sendPrompt({ prompt: 'turn 3 follow-up' });
    await new Promise((r) => setTimeout(r, 45));
    assert.strictEqual(createdPtys.length, 3, 'no fallback respawn');
    assert.strictEqual(adapter.getProviderSessionId(), 'thread-123');
    assert.strictEqual(t3Events.some((e) => e.type === 'done' || e.type === 'error'), false);

    createdPtys[2].emitData(
      JSON.stringify({ type: 'item.completed', item: { type: 'agent_message', text: 'reply-3' } }) + '\n'
    );
    createdPtys[2].emitExit(0);
    await t3;
    assert(t3Events.some((e) => e.type === 'text_delta' && e.content === 'reply-3'));
    console.log('  ✓ cancel preserves session + isolates follow-up');
  }

  // 6. CodexAdapter app-server handshake / approval / interrupt
  console.log('\n▶ CodexAdapter app-server');
  {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'notch-codex-appserver-'));
    const mockBin = path.join(tmpDir, 'mock-codex');
    const rpcLogPath = path.join(tmpDir, 'rpc-log.json');
    const mockScript = `#!/usr/bin/env node
const fs = require('fs');
const readline = require('readline');
const logPath = ${JSON.stringify(rpcLogPath)};
const logs = [];
function saveLog(entry) {
  logs.push(entry);
  fs.writeFileSync(logPath, JSON.stringify(logs, null, 2));
}
function send(obj) {
  process.stdout.write(JSON.stringify(obj) + '\\n');
}
let turnCounter = 0;
const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on('line', (line) => {
  if (!line.trim()) return;
  const msg = JSON.parse(line);
  saveLog(msg);
  if (msg.method === 'initialize') {
    send({ jsonrpc: '2.0', id: msg.id, result: { userAgent: 'mock-codex/1.0' } });
  } else if (msg.method === 'thread/start') {
    send({ jsonrpc: '2.0', id: msg.id, result: { thread: { id: 'thread-app-1' }, model: 'gpt-5.4' } });
  } else if (msg.method === 'turn/start') {
    turnCounter += 1;
    const turnId = 'turn-' + turnCounter;
    send({ jsonrpc: '2.0', id: msg.id, result: { turn: { id: turnId, status: 'inProgress' } } });
    if (turnCounter === 1) {
      setTimeout(() => {
        send({
          jsonrpc: '2.0',
          id: 9001,
          method: 'item/commandExecution/requestApproval',
          params: { itemId: 'item-cmd-1', command: 'echo hi', reason: 'Run echo hi' },
        });
      }, 10);
    } else if (turnCounter === 3) {
      setTimeout(() => {
        send({
          jsonrpc: '2.0',
          method: 'item/agentMessage/delta',
          params: { itemId: 'msg-3', delta: 'reply-app-3' },
        });
        send({
          jsonrpc: '2.0',
          method: 'turn/completed',
          params: { turn: { id: turnId, status: 'completed' } },
        });
      }, 60);
    }
  } else if (msg.id === 9001 && msg.result) {
    send({
      jsonrpc: '2.0',
      method: 'item/agentMessage/delta',
      params: { itemId: 'msg-1', delta: msg.result.decision === 'accept' ? 'approved-ok' : 'denied' },
    });
    send({
      jsonrpc: '2.0',
      method: 'turn/completed',
      params: { turn: { id: 'turn-1', status: 'completed' } },
    });
  } else if (msg.method === 'turn/interrupt') {
    send({ jsonrpc: '2.0', id: msg.id, result: {} });
    const interruptedId = msg.params.turnId;
    setTimeout(() => {
      send({
        jsonrpc: '2.0',
        method: 'turn/completed',
        params: { turn: { id: interruptedId, status: 'interrupted' } },
      });
    }, 30);
  }
});
`;
    fs.writeFileSync(mockBin, mockScript, { mode: 0o755 });

    const events: SseEvent[] = [];
    const adapter = new CodexAdapter({
      sessionId: 'sess-codex-appserver-test',
      providerId: 'codex',
      binaryPath: mockBin,
      cwd: tmpDir,
      launchArgs: [
        '-m', 'gpt-5.4',
        '-c', 'collaboration_mode="plan"',
        '-c', 'approval_policy="on-request"',
        '-c', 'approvals_reviewer="user"',
        '-c', 'sandbox_mode="workspace-write"',
      ],
      onEvent: (ev) => {
        events.push(ev);
        if (ev.type === 'needs_confirm') {
          void adapter.handleConfirm(ev.confirmationId, true);
        }
      },
    });

    try {
      await adapter.sendPrompt({ prompt: 'plan step' });
      assert.strictEqual(adapter.getProviderSessionId(), 'thread-app-1');
      assert(events.some((e) => e.type === 'needs_confirm' && e.command === 'echo hi'));
      assert(events.some((e) => e.type === 'text_delta' && e.content === 'approved-ok'));

      adapter.setEventHandler(() => {});
      const t2 = adapter.sendPrompt({ prompt: 'turn 2 interrupted' });
      await new Promise((r) => setTimeout(r, 20));
      await adapter.cancel();
      await t2;

      const t3Events: SseEvent[] = [];
      adapter.setEventHandler((ev) => t3Events.push(ev));
      await adapter.sendPrompt({ prompt: 'turn 3 follow-up' });
      assert(t3Events.some((e) => e.type === 'text_delta' && e.content === 'reply-app-3'));

      const rpcLogs = JSON.parse(fs.readFileSync(rpcLogPath, 'utf8'));
      const firstTurnStart = rpcLogs.find((m: any) => m.method === 'turn/start');
      assert.strictEqual(firstTurnStart?.params?.collaborationMode?.mode, 'plan');
      assert.strictEqual(firstTurnStart?.params?.approvalPolicy, 'on-request');
      assert.strictEqual(firstTurnStart?.params?.sandboxPolicy?.type, 'workspaceWrite');
      console.log('  ✓ app-server plan/approval/interrupt ok');
    } finally {
      await adapter.stop();
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  }

  // 7. AcpAdapter cancel & hung-process recovery
  console.log('\n▶ AcpAdapter cancel & recovery');
  {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'notch-acp-test-'));
    const mockBin = path.join(tmpDir, 'mock-acp');
    const mockScript = `#!/usr/bin/env node
const readline = require('readline');
const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
function send(obj) { process.stdout.write(JSON.stringify(obj) + '\\n'); }
rl.on('line', (line) => {
  if (!line.trim()) return;
  const msg = JSON.parse(line);
  if (msg.method === 'initialize') {
    send({ jsonrpc: '2.0', id: msg.id, result: { protocolVersion: 1, agentCapabilities: { loadSession: true } } });
  } else if (msg.method === 'session/new') {
    send({ jsonrpc: '2.0', id: msg.id, result: { sessionId: 'acp-sess-1' } });
  } else if (msg.method === 'session/load') {
    send({ jsonrpc: '2.0', id: msg.id, result: {} });
  } else if (msg.method === 'session/prompt') {
    const promptText = msg.params?.prompt?.[0]?.text || '';
    if (promptText === 'hang-turn') {
      // Intentionally never respond to session/prompt or session/cancel
      return;
    }
    send({ jsonrpc: '2.0', method: 'session/update', params: { update: { sessionUpdate: 'agent_message_chunk', content: { text: 'acp-recovered-ok' } } } });
    send({ jsonrpc: '2.0', id: msg.id, result: { stopReason: 'end_turn' } });
  }
});
`;
    fs.writeFileSync(mockBin, mockScript, { mode: 0o755 });
    const events1: SseEvent[] = [];
    const adapter = new AcpAdapter({
      sessionId: 'sess-acp-recovery',
      providerId: 'opencode',
      binaryPath: mockBin,
      cwd: tmpDir,
      onEvent: (ev) => events1.push(ev),
    });

    try {
      const startMs = Date.now();
      const t1 = adapter.sendPrompt({ prompt: 'hang-turn' });
      await new Promise((r) => setTimeout(r, 80));
      await adapter.cancel();
      await t1;
      const cancelElapsed = Date.now() - startMs;
      assert(cancelElapsed < 5000, `cancel should unblock promptly, took ${cancelElapsed}ms`);

      const events2: SseEvent[] = [];
      adapter.setEventHandler((ev) => events2.push(ev));
      await adapter.sendPrompt({ prompt: 'normal-turn' });
      assert(events2.some((e) => e.type === 'text_delta' && e.content === 'acp-recovered-ok'));
      console.log('  ✓ ACP hung-turn cancel + process recycle recovery ok');
    } finally {
      await adapter.stop();
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  }

  // 8. CodexAdapter init failure recovery
  console.log('\n▶ CodexAdapter init failure recovery');
  {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'notch-codex-err-'));
    const countFile = path.join(tmpDir, 'count.txt');
    const mockBin = path.join(tmpDir, 'mock-codex-err');
    const mockScript = `#!/usr/bin/env node
const fs = require('fs');
const readline = require('readline');
let n = 0;
try { n = parseInt(fs.readFileSync(${JSON.stringify(countFile)}, 'utf8'), 10) || 0; } catch {}
n += 1;
fs.writeFileSync(${JSON.stringify(countFile)}, String(n), 'utf8');
const rl = readline.createInterface({ input: process.stdin, crlfDelay: Infinity });
function send(obj) { process.stdout.write(JSON.stringify(obj) + '\\n'); }
rl.on('line', (line) => {
  if (!line.trim()) return;
  const msg = JSON.parse(line);
  if (msg.method === 'initialize') {
    if (n === 1) {
      send({ jsonrpc: '2.0', id: msg.id, error: { code: -32000, message: 'boot failed' } });
      return;
    }
    send({ jsonrpc: '2.0', id: msg.id, result: {} });
  } else if (msg.method === 'thread/start') {
    send({ jsonrpc: '2.0', id: msg.id, result: { thread: { id: 'thread-recovered' }, model: 'gpt-5.4' } });
  } else if (msg.method === 'turn/start') {
    send({ jsonrpc: '2.0', id: msg.id, result: { turn: { id: 'turn-ok' } } });
    send({ jsonrpc: '2.0', method: 'item/agentMessage/delta', params: { itemId: 'm1', delta: 'codex-recovered' } });
    send({ jsonrpc: '2.0', method: 'turn/completed', params: { turn: { id: 'turn-ok', status: 'completed' } } });
  }
});
`;
    fs.writeFileSync(mockBin, mockScript, { mode: 0o755 });
    const events1: SseEvent[] = [];
    const adapter = new CodexAdapter({
      sessionId: 'sess-codex-err',
      providerId: 'codex',
      binaryPath: mockBin,
      cwd: tmpDir,
      onEvent: (ev) => events1.push(ev),
    });

    try {
      await adapter.sendPrompt({ prompt: 'turn 1 fails init' });
      assert(events1.some((e) => e.type === 'error' && e.message.includes('boot failed')));

      const events2: SseEvent[] = [];
      adapter.setEventHandler((ev) => events2.push(ev));
      await adapter.sendPrompt({ prompt: 'turn 2 recovers' });
      assert(
        events2.some((e) => e.type === 'text_delta' && e.content === 'codex-recovered'),
        `Expected codex-recovered in events2, got: ${JSON.stringify(events2)}`
      );
      console.log('  ✓ Codex app-server init failure recycles & recovers ok');
    } finally {
      await adapter.stop();
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  }

  // 9. ClaudeAdapter stale --resume auto-recovery
  console.log('\n▶ ClaudeAdapter stale resume recovery');
  {
    const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'notch-claude-err-'));
    const mockBin = path.join(tmpDir, 'mock-claude');
    const mockScript = `#!/usr/bin/env node
const args = process.argv.slice(2);
if (args.includes('--resume')) {
  process.stderr.write('No conversation found with session ID\\n');
  process.exit(1);
}
process.stdout.write(JSON.stringify({ type: 'system', subtype: 'init', session_id: 'claude-fresh-1' }) + '\\n');
process.stdout.write(JSON.stringify({ type: 'content_block_delta', index: 0, delta: { type: 'text_delta', text: 'claude-recovered' } }) + '\\n');
process.stdout.write(JSON.stringify({ type: 'result', subtype: 'success' }) + '\\n');
process.exit(0);
`;
    fs.writeFileSync(mockBin, mockScript, { mode: 0o755 });
    const events: SseEvent[] = [];
    const adapter = new ClaudeAdapter({
      sessionId: 'sess-claude-resume',
      providerId: 'claude-code',
      binaryPath: mockBin,
      cwd: tmpDir,
      onEvent: (ev) => events.push(ev),
    });
    adapter.setProviderSessionId('stale-claude-session');

    try {
      await adapter.sendPrompt({ prompt: 'hello' });
      assert(events.some((e) => e.type === 'text_delta' && e.content === 'claude-recovered'));
      assert.strictEqual(adapter.getProviderSessionId(), 'claude-fresh-1');
      console.log('  ✓ Claude stale --resume auto-recovery ok');
    } finally {
      await adapter.stop();
      fs.rmSync(tmpDir, { recursive: true, force: true });
    }
  }

  console.log('\n🎉 Gateway core suites passed.\n');
}

runTests().catch((err) => {
  console.error('\n❌ Test failure:', err);
  process.exit(1);
});
