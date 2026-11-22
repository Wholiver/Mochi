/**
 * Session-option discovery parsers + launch mapping.
 * Live binary probes are skipped when the CLI is missing.
 */
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import {
  normalizeProviderId,
  setRuntimeSessionOptionCatalog,
  getAgentSessionOptionCatalog,
  resolveAgentSessionOptionLaunch,
  coerceLegacyThinkingEffort,
  buildMidSessionCommands,
} from '../src/discovery/sessionOptionCatalog.js';
import { discoverSessionOptions } from '../src/discovery/sessionOptionDiscovery.js';
import { AcpAdapter } from '../src/adapters/acpAdapter.js';
import { CodexAdapter } from '../src/adapters/codexAdapter.js';

let passed = 0;
let failed = 0;

function assert(cond: boolean, msg: string) {
  if (cond) {
    passed++;
    console.log(`  ✓ ${msg}`);
  } else {
    failed++;
    console.error(`  ✗ ${msg}`);
  }
}

function findBin(name: string): string | undefined {
  const home = os.homedir();
  const paths = [
    process.env.PATH || '',
    '/usr/local/bin',
    '/opt/homebrew/bin',
    path.join(home, 'homebrew/bin'),
    path.join(home, '.local/bin'),
    path.join(home, '.opencode/bin'),
  ]
    .join(':')
    .split(':')
    .filter(Boolean);
  for (const dir of paths) {
    const full = path.join(dir, name);
    try {
      if (fs.existsSync(full) && fs.statSync(full).isFile()) return full;
    } catch {}
  }
  return undefined;
}

async function main() {
  console.log('Session option catalog');

  assert(normalizeProviderId('claude') === 'claude-code', 'alias claude');
  assert(normalizeProviderId('gemini') === 'antigravity', 'alias gemini');
  assert(normalizeProviderId('gemini-cli') === 'antigravity', 'alias gemini-cli');
  assert(normalizeProviderId('agy') === 'antigravity', 'alias agy');

  const codexBin = findBin('codex');
  if (codexBin) {
    const codex = await discoverSessionOptions('codex', codexBin);
    setRuntimeSessionOptionCatalog('codex', codex.catalog);
    assert(codex.catalog.models.length > 0, `codex models (${codex.source})`);
    assert(resolveAgentSessionOptionLaunch('codex', undefined).args.length === 0, 'no options → no args');

    const first = codex.catalog.models[0];
    const effort = first?.options.find((o) => o.id === 'effort');
    if (first && effort) {
      const launch = resolveAgentSessionOptionLaunch('codex', {
        model: first.id,
        options: { effort: effort.choices[effort.choices.length - 1].value },
      });
      assert(launch.args.includes('-m') && launch.args.includes(first.id), 'codex -m model');
      assert(launch.args.includes('-c'), 'codex -c effort');
    }

    const modeIds = (getAgentSessionOptionCatalog('codex')?.modes || []).map((m) => m.id);
    assert(modeIds.includes('default') && modeIds.includes('plan'), `codex modes (${modeIds.join(',')})`);
    const planLaunch = resolveAgentSessionOptionLaunch('codex', { mode: 'plan', approvalMode: 'workspace-write' });
    assert(
      planLaunch.args.includes('collaboration_mode="plan"') &&
        planLaunch.args.includes('approval_policy="on-request"') &&
        planLaunch.args.includes('sandbox_mode="workspace-write"'),
      'codex plan + sandbox'
    );
    const cliDefault = resolveAgentSessionOptionLaunch('codex', { mode: 'default', approvalMode: '__cli_default__' });
    assert(
      !cliDefault.args.some((a) => a.includes('approval_policy=') || a.includes('sandbox_mode=')),
      'codex __cli_default__'
    );
    const autoLaunch = resolveAgentSessionOptionLaunch('codex', { mode: 'default', approvalMode: 'auto' });
    assert(
      autoLaunch.args.includes('approval_policy="on-request"') &&
        autoLaunch.args.includes('approvals_reviewer="auto_review"'),
      'codex auto'
    );

    const coerced = coerceLegacyThinkingEffort('codex', 'med', {
      mode: 'plan',
      approvalMode: 'danger-full-access',
    });
    assert(
      coerced?.mode === 'plan' &&
        coerced?.approvalMode === 'danger-full-access' &&
        typeof coerced?.options?.effort === 'string',
      'legacy med preserves mode/approval'
    );
  } else {
    console.log('  · skip codex (binary missing)');
  }

  const claudeBin = findBin('claude');
  if (claudeBin) {
    const claude = await discoverSessionOptions('claude-code', claudeBin);
    setRuntimeSessionOptionCatalog('claude-code', claude.catalog);
    if (claude.catalog.modes?.length) {
      const modeIds = claude.catalog.modes.map((m) => m.id);
      assert(modeIds.includes('default') && modeIds.includes('plan') && !modeIds.includes('acceptEdits'), 'claude modes');
      const planLaunch = resolveAgentSessionOptionLaunch('claude-code', {
        mode: 'plan',
        approvalMode: 'bypassPermissions',
      });
      assert(
        planLaunch.args.includes('--permission-mode') &&
          planLaunch.args.includes('plan') &&
          !planLaunch.args.includes('--dangerously-skip-permissions'),
        'claude plan stays permission-mode'
      );
      const accept = resolveAgentSessionOptionLaunch('claude-code', {
        mode: 'default',
        approvalMode: 'acceptEdits',
      });
      assert(accept.args.includes('--permission-mode') && accept.args.includes('acceptEdits'), 'claude acceptEdits');
    }
    assert(
      buildMidSessionCommands('claude-code', { options: { effort: 'low' } }).some((c) => c.includes('/effort')),
      'claude /effort'
    );
  } else {
    console.log('  · skip claude (binary missing)');
  }

  const ocBin = findBin('opencode');
  if (ocBin) {
    const oc = await discoverSessionOptions('opencode', ocBin);
    setRuntimeSessionOptionCatalog('opencode', oc.catalog);
    assert(oc.catalog.models.length > 0, 'opencode models');
    const approvalIds = (oc.catalog.approvalModes || []).map((m) => m.id);
    assert(
      approvalIds.includes('__cli_default__') && approvalIds.includes('autoApprove'),
      `opencode approvals (${approvalIds.join(',')})`
    );
    if (oc.catalog.modes?.[0]) {
      const launch = resolveAgentSessionOptionLaunch('opencode', {
        mode: oc.catalog.modes[0].id,
        approvalMode: 'autoApprove',
      });
      assert(
        launch.args.includes('--agent') &&
          launch.args.includes(oc.catalog.modes[0].id) &&
          launch.args.includes('--approval-mode') &&
          launch.args.includes('autoApprove'),
        'opencode agent + approval'
      );
    }
  } else {
    console.log('  · skip opencode (binary missing)');
  }

  // Generic launch mapping (synthetic catalogs)
  setRuntimeSessionOptionCatalog('antigravity', {
    agentId: 'antigravity',
    supportsExecutionMode: true,
    supportsWorktree: true,
    modes: [
      { id: 'default', label: 'Default', isDefault: true },
      { id: 'plan', label: 'Plan', isDefault: false },
    ],
    approvalModes: [
      { id: 'default', label: 'Manual', isDefault: true },
      { id: 'accept-edits', label: 'Accept Edits', isDefault: false },
      { id: 'auto', label: 'Auto', isDefault: false },
      { id: 'yolo', label: 'Full Access', isDefault: false },
    ],
    modeLaunchFlag: '--mode',
    modelLaunchFlag: '--model',
    models: [],
  });
  const agyPlan = resolveAgentSessionOptionLaunch('antigravity', { mode: 'plan', approvalMode: 'default' });
  assert(
    agyPlan.args.includes('--mode') && agyPlan.args.includes('plan'),
    'antigravity plan'
  );
  const agyYolo = resolveAgentSessionOptionLaunch('antigravity', { mode: 'default', approvalMode: 'yolo' });
  assert(
    agyYolo.args.includes('--approval-mode') && agyYolo.args.includes('yolo'),
    'antigravity yolo'
  );

  setRuntimeSessionOptionCatalog('cursor', {
    agentId: 'cursor',
    supportsExecutionMode: true,
    supportsWorktree: true,
    modes: [
      { id: 'agent', label: 'agent', isDefault: true },
      { id: 'plan', label: 'plan', isDefault: false },
    ],
    approvalModes: [
      { id: 'default', label: 'Manual', isDefault: true },
      { id: 'force', label: 'force', isDefault: false },
    ],
    modeLaunchFlag: '--mode',
    modelLaunchFlag: '--model',
    models: [],
  });
  const cursorLaunch = resolveAgentSessionOptionLaunch('cursor', { mode: 'plan', approvalMode: 'force' });
  assert(cursorLaunch.args.includes('--mode') && cursorLaunch.args.includes('--force'), 'cursor plan+force');

  const missing = await discoverSessionOptions('cursor', undefined);
  assert(missing.catalog.models.length === 0, 'missing binary → empty models');

  // Adapter permission helpers
  const mkAcp = (launchArgs: string[]) =>
    new AcpAdapter({
      sessionId: 'test-acp',
      providerId: 'opencode',
      binaryPath: 'opencode',
      cwd: process.cwd(),
      onEvent: () => {},
      launchArgs,
    }) as any;
  assert(mkAcp([]).buildOpenCodePermissionEnv() === undefined, 'opencode unset omits env');
  const manualPerm = JSON.parse(mkAcp(['--approval-mode', 'manual']).buildOpenCodePermissionEnv());
  assert(manualPerm.edit === 'ask' && manualPerm.bash === 'ask', 'opencode manual asks');
  const planFull = JSON.parse(mkAcp(['--agent', 'plan', '--approval-mode', 'autoApprove']).buildOpenCodePermissionEnv());
  assert(planFull.edit === 'deny', 'opencode plan keeps edit=deny');

  const codexAdapter = new CodexAdapter({
    sessionId: 'test-codex',
    providerId: 'codex',
    binaryPath: 'codex',
    cwd: '/tmp/ws',
    onEvent: () => {},
  }) as any;
  const wsSandbox = codexAdapter.toCodexSandboxPolicy('workspace-write');
  assert(wsSandbox?.type === 'workspaceWrite' && wsSandbox?.networkAccess === false, 'codex sandbox network off');

  console.log(`\nResult: ${passed} passed, ${failed} failed`);
  process.exit(failed > 0 ? 1 : 0);
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
