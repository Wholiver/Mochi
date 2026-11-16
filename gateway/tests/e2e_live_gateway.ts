import assert from 'assert';
import { spawn, ChildProcess } from 'child_process';
import http from 'http';
import { WebSocket } from 'ws';

const TEST_PORT = 4199;
const HOST = '127.0.0.1';

async function wait(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function runE2E() {
  console.log('🚀 [E2E] Starting live NotchAgent Gateway E2E Verification...');

  // 1. Spawn gateway daemon
  const daemonProc: ChildProcess = spawn('node', ['dist/index.cjs'], {
    cwd: process.cwd(),
    env: { ...process.env, PORT: String(TEST_PORT) },
    stdio: ['pipe', 'pipe', 'pipe'],
  });

  daemonProc.stdout?.on('data', () => {});
  daemonProc.stderr?.on('data', () => {});

  // Wait for daemon to bind
  let healthy = false;
  for (let i = 0; i < 20; i++) {
    await wait(200);
    try {
      const res = await fetch(`http://${HOST}:${TEST_PORT}/health`);
      if (res.ok) {
        const body: any = await res.json();
        if (body.status === 'ok') {
          healthy = true;
          break;
        }
      }
    } catch {
      // retry
    }
  }

  assert(healthy, 'Daemon failed to start and respond to /health on port ' + TEST_PORT);
  console.log('✅ [E2E] Gateway daemon started and healthy on port ' + TEST_PORT);

  try {
    // 2. Test /health
    const healthRes = await fetch(`http://${HOST}:${TEST_PORT}/health`);
    assert.strictEqual(healthRes.status, 200);
    const healthData: any = await healthRes.json();
    assert.strictEqual(healthData.status, 'ok');
    assert.strictEqual(healthData.version, '2.0.0');
    assert(typeof healthData.detectedAgentsCount === 'number');
    console.log(`✅ [E2E] /health verified: status=${healthData.status}, version=${healthData.version}, detectedAgents=${healthData.detectedAgentsCount}`);

    // 3. Test /api/agents
    const agentsRes = await fetch(`http://${HOST}:${TEST_PORT}/api/agents`);
    assert.strictEqual(agentsRes.status, 200);
    const agentsData: any = await agentsRes.json();
    assert(Array.isArray(agentsData.agents) && agentsData.agents.length >= 4);
    const claude = agentsData.agents.find((a: any) => a.id === 'claude-code');
    assert(claude, 'claude-code candidate should be in discovered list');
    console.log(`✅ [E2E] /api/agents verified: ${agentsData.agents.length} agents detected. Active provider: ${agentsData.activeProviderId}`);

    // 4. Test /api/telemetry/heatmap
    const heatmapRes = await fetch(`http://${HOST}:${TEST_PORT}/api/telemetry/heatmap?weeks=19`);
    assert.strictEqual(heatmapRes.status, 200);
    const heatmapData: any = await heatmapRes.json();
    assert.strictEqual(heatmapData.weeks, 19);
    assert.strictEqual(heatmapData.days.length, 19 * 7);
    assert(typeof heatmapData.stats.total === 'number');
    assert(typeof heatmapData.stats.activeDays === 'number');
    assert(typeof heatmapData.stats.currentStreak === 'number');
    console.log(`✅ [E2E] /api/telemetry/heatmap verified: 133 days matrix, total=${heatmapData.stats.total}, activeDays=${heatmapData.stats.activeDays}`);

    // 5. Test /api/sessions
    const sessionsRes = await fetch(`http://${HOST}:${TEST_PORT}/api/sessions`);
    assert.strictEqual(sessionsRes.status, 200);
    const sessionsData: any = await sessionsRes.json();
    assert(Array.isArray(sessionsData.sessions));
    console.log(`✅ [E2E] /api/sessions verified: ${sessionsData.sessions.length} active sessions`);

    // 6. Test WebSocket PTY endpoint (/ws/pty/:sessionId)
    console.log('▶ [E2E] Testing WebSocket PTY connection...');
    const wsSessionId = 'e2e-ws-pty-test';
    const wsUrl = `ws://${HOST}:${TEST_PORT}/ws/pty/${wsSessionId}`;
    const ws = new WebSocket(wsUrl);

    await new Promise<void>((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('WebSocket connection timeout')), 4000);
      ws.on('open', () => {
        clearTimeout(timeout);
        resolve();
      });
      ws.on('error', (err) => {
        clearTimeout(timeout);
        reject(err);
      });
    });

    console.log('✅ [E2E] WebSocket PTY connected successfully');

    let ptyOutputReceived = '';
    ws.on('message', (raw) => {
      try {
        const msg = JSON.parse(raw.toString());
        if (msg.type === 'output' || msg.type === 'replay') {
          ptyOutputReceived += msg.data;
        }
      } catch {}
    });

    // Send input frame
    ws.send(JSON.stringify({ type: 'input', data: 'echo "__NOTCH_AGENT_E2E_OK__"\r' }));

    // Wait for output or prompt
    for (let i = 0; i < 20; i++) {
      await wait(150);
      if (ptyOutputReceived.includes('__NOTCH_AGENT_E2E_OK__')) {
        break;
      }
    }

    assert(ptyOutputReceived.includes('__NOTCH_AGENT_E2E_OK__'), 'PTY did not echo input frame');
    console.log('✅ [E2E] WebSocket PTY bidirectional echo verified');

    // Test resize frame
    ws.send(JSON.stringify({ type: 'resize', cols: 100, rows: 30 }));
    ws.close();

    // 7. Test /api/confirm
    const confirmRes = await fetch(`http://${HOST}:${TEST_PORT}/api/confirm`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ confirmationId: 'conf-e2e-test', approved: true }),
    });
    assert.strictEqual(confirmRes.status, 200);
    const confirmData: any = await confirmRes.json();
    assert.strictEqual(confirmData.confirmationId, 'conf-e2e-test');
    assert.strictEqual(confirmData.approved, true);
    console.log('✅ [E2E] /api/confirm security confirmation verified');

    // 8. Test /api/cancel
    const cancelRes = await fetch(`http://${HOST}:${TEST_PORT}/api/cancel`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ sessionId: wsSessionId }),
    });
    assert.strictEqual(cancelRes.status, 200);
    const cancelData: any = await cancelRes.json();
    assert.strictEqual(cancelData.sessionId, wsSessionId);
    console.log('✅ [E2E] /api/cancel session cancellation verified');

    // 9. Test /api/chat SSE endpoint
    console.log('▶ [E2E] Testing /api/chat SSE endpoint...');
    const sseEventsReceived: any[] = [];
    await new Promise<void>((resolve, reject) => {
      const timeout = setTimeout(() => {
        if (sseEventsReceived.length > 0) resolve();
        else reject(new Error('Timeout waiting for SSE events from /api/chat'));
      }, 5000);

      const postData = JSON.stringify({
        prompt: 'Say hello',
        sessionId: 'chat-e2e-test',
        providerId: 'claude-code',
        mode: 'chat',
      });

      const sseReq = http.request(
        {
          hostname: HOST,
          port: TEST_PORT,
          path: '/api/chat',
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'Content-Length': Buffer.byteLength(postData),
          },
        },
        (res) => {
          assert.strictEqual(res.statusCode, 200);
          assert(res.headers['content-type']?.includes('text/event-stream'));

          let buffer = '';
          res.on('data', (chunk: Buffer) => {
            buffer += chunk.toString('utf8');
            const lines = buffer.split('\n');
            buffer = lines.pop() || '';
            for (const line of lines) {
              if (line.startsWith('data:')) {
                try {
                  const ev = JSON.parse(line.replace('data:', '').trim());
                  sseEventsReceived.push(ev);
                  if (sseEventsReceived.length >= 1) {
                    clearTimeout(timeout);
                    sseReq.destroy();
                    resolve();
                    return;
                  }
                } catch {}
              }
            }
          });
        }
      );

      sseReq.on('error', (err) => {
        clearTimeout(timeout);
        // If aborted after receiving events, that's expected
        if (sseEventsReceived.length > 0) resolve();
        else reject(err);
      });

      sseReq.write(postData);
      sseReq.end();
    });

    assert(sseEventsReceived.length > 0, 'Should receive at least 1 SSE event from /api/chat');
    console.log(`✅ [E2E] /api/chat SSE stream received ${sseEventsReceived.length} events: type="${sseEventsReceived[0].type}"`);

    console.log('\n🎉 ALL LIVE END-TO-END GATEWAY INTEGRATION CHECKS PASSED!\n');
  } finally {
    daemonProc.kill('SIGTERM');
    await wait(300);
    if (!daemonProc.killed) {
      daemonProc.kill('SIGKILL');
    }
  }
}

runE2E().catch((err) => {
  console.error('\n❌ E2E Verification failed:', err);
  process.exit(1);
});
