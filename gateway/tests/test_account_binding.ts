import assert from 'assert';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import { collectAccountBindings } from '../src/discovery/accountBinding.js';
import {
  buildConnectProviders,
  getEditableConfig,
  updateAccountConfig,
} from '../src/discovery/accountConfig.js';
import type { DiscoveredAgent } from '../../shared/protocol.js';

function stubAgent(id: string, name: string): DiscoveredAgent {
  return {
    id,
    name,
    tag: 'test',
    binaryPath: '/usr/bin/true',
    version: 'test',
    isAvailable: true,
    capabilities: {
      supportsAcp: false,
      supportsStreamJson: true,
      supportsPty: true,
      supportsMcpInjection: false,
    },
    authStatus: 'authenticated',
  };
}

async function main() {
  const bindings = await collectAccountBindings([
    stubAgent('claude-code', 'Claude Code'),
    stubAgent('codex', 'Codex CLI'),
    stubAgent('opencode', 'OpenCode'),
    stubAgent('antigravity', 'Antigravity'),
    stubAgent('cursor', 'Cursor Agent'),
    stubAgent('pi', 'Pi'),
  ]);

  assert.equal(bindings.length, 6, 'should return all 6 supported agent bindings');
  for (const b of bindings) {
    assert.ok(b.agentId, 'agentId required');
    assert.ok(b.kind, 'kind required');
    assert.ok(b.lastCheckedAt, 'lastCheckedAt required');
    // Never leak secrets in details
    const blob = JSON.stringify(b);
    assert.ok(!/sk-[a-zA-Z0-9]{10,}/.test(blob), 'must not leak api keys');
    assert.ok(!/"eyJ/.test(blob), 'must not leak jwt tokens');
  }

  console.log('test_account_binding: ok');
  console.log(
    bindings.map((b) => `${b.agentId}:${b.kind}:${b.planName || '-'}:${b.localApi?.statusLabel || '-'}`).join(' | ')
  );

  // OpenCode / Pi expose a /connect-style provider catalog built from live CLI data + local auth.json.
  const ocConnect = buildConnectProviders('opencode', {
    agentrouter: { type: 'api', key: 'sk-test' },
    anthropic: { type: 'oauth', access: 'x', refresh: 'y' },
  });
  assert.equal(ocConnect.connectProviders.length, 3, 'opencode local-only connect catalog includes saved + other');
  assert.equal(
    ocConnect.connectProviders.find((p) => p.id === 'agentrouter')?.status,
    'connected',
    'saved custom credential surfaces in catalog'
  );
  assert.equal(
    ocConnect.connectProviders.find((p) => p.id === 'anthropic')?.status,
    'connected',
    'oauth provider marked connected'
  );
  assert.ok(
    ocConnect.connectProviders.some((p) => p.isCustom && p.id === 'other'),
    'other/custom row present'
  );
  const piConnect = buildConnectProviders(
    'pi',
    {},
    {
      ok: true,
      fetchedAt: Date.now(),
      providers: [
        { id: 'anthropic', name: 'Anthropic', methods: ['oauth', 'api_key'] },
        { id: 'openai', name: 'OpenAI', methods: ['api_key'] },
      ],
      connectedIds: new Set(),
      models: [],
    }
  );
  assert.ok(piConnect.connectProviders.some((p) => p.id === 'anthropic'), 'pi live catalog has anthropic');
  assert.ok(piConnect.connectHint.toLowerCase().includes('pi'), 'pi connect hint');

  const ocEditable = getEditableConfig('opencode', stubAgent('opencode', 'OpenCode'));
  assert.ok((ocEditable?.connectProviders?.length || 0) > 0, 'opencode editable has connectProviders');
  const piEditable = getEditableConfig('pi', stubAgent('pi', 'Pi'));
  assert.ok((piEditable?.connectProviders?.length || 0) > 0, 'pi editable has connectProviders');

  // Test isolated temp-dir read/write for Claude Code and Codex settings
  const tmpHome = fs.mkdtempSync(path.join(os.tmpdir(), 'notch-account-config-'));
  try {
    // 1. Claude Code
    const claudeRes = updateAccountConfig(
      {
        agentId: 'claude-code',
        model: 'sonnet',
        effort: 'high',
        apiKey: 'tok-secret-123',
        settings: {
          'env.authVar': 'ANTHROPIC_AUTH_TOKEN',
          'permissions.defaultMode': 'acceptEdits',
          alwaysThinkingEnabled: 'true',
          autoCompactEnabled: 'false',
          language: 'chinese',
          'env.ANTHROPIC_DEFAULT_HAIKU_MODEL': 'claude-haiku-4-5',
          'env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC': 'true',
        },
      },
      tmpHome
    );
    assert.equal(claudeRes.ok, true);
    const claudeJson = JSON.parse(
      fs.readFileSync(path.join(tmpHome, '.claude', 'settings.json'), 'utf8')
    );
    assert.equal(claudeJson.model, 'sonnet');
    assert.equal(claudeJson.effortLevel, 'high');
    assert.equal(claudeJson.env.ANTHROPIC_AUTH_TOKEN, 'tok-secret-123');
    assert.equal(claudeJson.env.ANTHROPIC_API_KEY, undefined);
    assert.equal(claudeJson.env.ANTHROPIC_DEFAULT_HAIKU_MODEL, 'claude-haiku-4-5');
    assert.equal(claudeJson.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC, '1');
    assert.equal(claudeJson.permissions.defaultMode, 'acceptEdits');
    assert.equal(claudeJson.alwaysThinkingEnabled, true);
    assert.equal(claudeJson.autoCompactEnabled, false);
    assert.equal(claudeJson.language, 'chinese');

    const claudeEditable = getEditableConfig('claude-code', undefined, tmpHome);
    assert.equal(claudeEditable.hasApiKey, true);
    const claudeMap = Object.fromEntries((claudeEditable.settings || []).map((s) => [s.key, s.value]));
    assert.equal(claudeMap['env.authVar'], 'ANTHROPIC_AUTH_TOKEN');
    assert.equal(claudeMap['permissions.defaultMode'], 'acceptEdits');
    assert.equal(claudeMap.alwaysThinkingEnabled, 'true');
    assert.equal(claudeMap.autoCompactEnabled, 'false');
    assert.equal(claudeMap.language, 'chinese');
    assert.equal(claudeMap['env.ANTHROPIC_DEFAULT_HAIKU_MODEL'], 'claude-haiku-4-5');
    assert.equal(claudeMap['env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'], 'true');

    // Switching authVar migrates existing key & clearApiKey wipes both
    updateAccountConfig(
      {
        agentId: 'claude-code',
        settings: { 'env.authVar': 'ANTHROPIC_API_KEY' },
      },
      tmpHome
    );
    const claudeMigrated = JSON.parse(
      fs.readFileSync(path.join(tmpHome, '.claude', 'settings.json'), 'utf8')
    );
    assert.equal(claudeMigrated.env.ANTHROPIC_API_KEY, 'tok-secret-123');
    assert.equal(claudeMigrated.env.ANTHROPIC_AUTH_TOKEN, undefined);

    updateAccountConfig(
      {
        agentId: 'claude-code',
        clearApiKey: true,
        settings: {
          'permissions.defaultMode': '',
          language: '',
          'env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC': 'false',
        },
      },
      tmpHome
    );
    const claudeAfterClear = JSON.parse(
      fs.readFileSync(path.join(tmpHome, '.claude', 'settings.json'), 'utf8')
    );
    assert.equal(claudeAfterClear.env.ANTHROPIC_API_KEY, undefined);
    assert.equal(claudeAfterClear.env.ANTHROPIC_AUTH_TOKEN, undefined);
    assert.equal(claudeAfterClear.env.CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC, undefined);
    assert.equal(claudeAfterClear.permissions.defaultMode, undefined);
    assert.equal(claudeAfterClear.language, undefined);

    // 2. Codex: empty config.toml still allows editing Base URL (auto-creates [model_providers.custom])
    const codexEmptyEditable = getEditableConfig('codex', undefined, tmpHome);
    assert.equal(codexEmptyEditable.canEditBaseUrl, true);

    const codexDir = path.join(tmpHome, '.codex');
    fs.mkdirSync(codexDir, { recursive: true });
    fs.writeFileSync(
      path.join(codexDir, 'auth.json'),
      JSON.stringify({ auth_mode: 'chatgpt', tokens: { access_token: 'keep-me' }, OPENAI_API_KEY: 'sk-old' }),
      'utf8'
    );

    const codexRes = updateAccountConfig(
      {
        agentId: 'codex',
        effort: 'xhigh',
        baseUrl: 'http://127.0.0.1:11435/v1/',
        settings: {
          preferred_auth_method: 'apikey',
          wire_api: 'chat',
          approval_policy: 'on-request',
          sandbox_mode: 'workspace-write',
          approvals_reviewer: 'auto_review',
          web_search: 'live',
          personality: 'pragmatic',
          model_auto_compact_token_limit: '200000',
        },
      },
      tmpHome
    );
    assert.equal(codexRes.ok, true);
    const codexEditable = getEditableConfig('codex', undefined, tmpHome);
    assert.equal(codexEditable.effort, 'xhigh');
    assert.equal(codexEditable.baseUrl, 'http://127.0.0.1:11435/v1');
    const codexMap = Object.fromEntries((codexEditable.settings || []).map((s) => [s.key, s.value]));
    assert.equal(codexMap.preferred_auth_method, 'apikey');
    assert.equal(codexMap.wire_api, 'chat');
    assert.equal(codexMap.approval_policy, 'on-request');
    assert.equal(codexMap.sandbox_mode, 'workspace-write');
    assert.equal(codexMap.approvals_reviewer, 'auto_review');
    assert.equal(codexMap.web_search, 'live');
    assert.equal(codexMap.personality, 'pragmatic');
    assert.equal(codexMap.model_auto_compact_token_limit, '200000');

    const codexTomlAfterSet = fs.readFileSync(path.join(codexDir, 'config.toml'), 'utf8');
    assert.ok(/^model_auto_compact_token_limit = 200000$/m.test(codexTomlAfterSet));
    assert.ok(codexTomlAfterSet.includes('[model_providers.custom]'));

    // Clearing baseUrl & API key resets back to official while preserving ChatGPT tokens
    updateAccountConfig(
      {
        agentId: 'codex',
        baseUrl: '',
        clearApiKey: true,
        settings: { web_search: '', personality: '' },
      },
      tmpHome
    );
    const codexToml = fs.readFileSync(path.join(codexDir, 'config.toml'), 'utf8');
    assert.ok(!/^model_provider\s*=/m.test(codexToml), 'model_provider should be removed when clearing baseUrl');
    assert.ok(!/^web_search\s*=/m.test(codexToml), 'web_search should be removed');
    assert.ok(!/^personality\s*=/m.test(codexToml), 'personality should be removed');
    assert.ok(codexToml.includes('[model_providers.custom]'), 'section must be preserved');

    const codexAuthAfterClear = JSON.parse(
      fs.readFileSync(path.join(codexDir, 'auth.json'), 'utf8')
    );
    assert.equal(codexAuthAfterClear.OPENAI_API_KEY, undefined);
    assert.equal(codexAuthAfterClear.tokens.access_token, 'keep-me');

    // 3. OpenCode (including .jsonc support)
    const opencodeDir = path.join(tmpHome, '.config', 'opencode');
    fs.mkdirSync(opencodeDir, { recursive: true });
    fs.writeFileSync(
      path.join(opencodeDir, 'opencode.jsonc'),
      '{\n  // JSONC comment\n  "$schema": "https://opencode.ai/config.json",\n  "disabled_providers": [],\n}\n'
    );
    const openCodeRes = updateAccountConfig(
      {
        agentId: 'opencode',
        model: 'ollama/qwen3-coder',
        baseUrl: 'http://127.0.0.1:11434/v1',
        apiKey: 'sk-opencode-secret-xyz',
        settings: {
          provider_id: 'ollama',
          custom_models: 'qwen3-coder, deepseek-r1',
          small_model: 'anthropic/claude-haiku-4-5',
        },
      },
      tmpHome
    );
    assert.equal(openCodeRes.ok, true);
    assert.equal(openCodeRes.editable.model, 'ollama/qwen3-coder');
    assert.equal(openCodeRes.editable.baseUrl, 'http://127.0.0.1:11434/v1');
    assert.equal(openCodeRes.editable.hasApiKey, true);
    assert.equal(openCodeRes.editable.canLogin, true);
    assert.ok(openCodeRes.editable.modelChoices?.includes('ollama/deepseek-r1'));
    const openCodeJson = JSON.parse(
      fs.readFileSync(path.join(opencodeDir, 'opencode.jsonc'), 'utf8')
    );
    assert.equal(openCodeJson.provider.ollama.options.baseURL, 'http://127.0.0.1:11434/v1');
    assert.equal(openCodeJson.provider.ollama.options.apiKey, 'sk-opencode-secret-xyz');
    assert.ok(openCodeJson.provider.ollama.models['deepseek-r1']);

    // 4. Antigravity (reads merged ~/.gemini/settings.json + ~/.gemini/antigravity-cli/settings.json)
    const geminiDir = path.join(tmpHome, '.gemini');
    fs.mkdirSync(geminiDir, { recursive: true });
    fs.writeFileSync(
      path.join(geminiDir, 'settings.json'),
      JSON.stringify({ security: { auth: { selectedType: 'oauth-personal' } }, ui: { theme: 'GitHub' } })
    );
    fs.writeFileSync(
      path.join(geminiDir, 'google_accounts.json'),
      JSON.stringify({ active: 'alice@example.com' })
    );
    const agyRes = updateAccountConfig(
      {
        agentId: 'antigravity',
        model: 'gemini-2.5-pro',
        apiKey: 'AIza-secret-test',
      },
      tmpHome
    );
    assert.equal(agyRes.ok, true);
    assert.equal(agyRes.editable.model, 'gemini-2.5-pro');
    assert.equal(agyRes.editable.hasApiKey, false);
    assert.equal(agyRes.editable.canEditApiKey, false);
    assert.equal(agyRes.editable.canLogin, true);

    // 5. Cursor Agent (object model + authInfo + approvalMode + sandbox.mode)
    const cursorDir = path.join(tmpHome, '.cursor');
    fs.mkdirSync(cursorDir, { recursive: true });
    fs.writeFileSync(
      path.join(cursorDir, 'cli-config.json'),
      JSON.stringify({
        version: 1,
        model: { modelId: 'gpt-5', displayModelId: 'gpt-5', displayName: 'GPT-5' },
        authInfo: { email: 'bob@cursor.sh', userId: 'user_1234567890' },
      })
    );
    const cursorRes = updateAccountConfig(
      {
        agentId: 'cursor',
        model: 'claude-4-sonnet',
        settings: {
          approvalMode: 'ask',
          'sandbox.mode': 'enabled',
          'editor.vimMode': 'true',
          notifications: 'false',
          hints: 'true',
        },
      },
      tmpHome
    );
    assert.equal(cursorRes.ok, true);
    assert.equal(cursorRes.editable.model, 'claude-4-sonnet');
    assert.equal(cursorRes.editable.canEditBaseUrl, false);
    assert.equal(cursorRes.editable.canLogin, true);
    const cursorConfig = JSON.parse(fs.readFileSync(path.join(cursorDir, 'cli-config.json'), 'utf8'));
    assert.equal(cursorConfig.model.modelId, 'claude-4-sonnet');
    assert.equal(cursorConfig.approvalMode, 'ask');
    assert.equal(cursorConfig.sandbox.mode, 'enabled');

    // 6. Pi Coding Agent
    const piDir = path.join(tmpHome, '.pi', 'agent');
    fs.mkdirSync(piDir, { recursive: true });
    fs.writeFileSync(
      path.join(piDir, 'auth.json'),
      JSON.stringify({ anthropic: { type: 'oauth', email: 'pi@example.com', expires: Date.now() + 86400_000 } })
    );
    const piRes = updateAccountConfig(
      {
        agentId: 'pi',
        model: 'claude-sonnet-4-5',
        effort: 'high',
        baseUrl: 'http://127.0.0.1:11434/v1',
        apiKey: 'sk-pi-secret-123',
        settings: {
          provider_id: 'ollama',
          custom_models: 'qwen3-coder, deepseek-r1',
          api_type: 'openai-completions',
          defaultProvider: 'ollama',
          'compaction.enabled': 'false',
        },
      },
      tmpHome
    );
    assert.equal(piRes.ok, true);
    assert.equal(piRes.editable.model, 'claude-sonnet-4-5');
    assert.equal(piRes.editable.effort, 'high');
    assert.equal(piRes.editable.baseUrl, 'http://127.0.0.1:11434/v1');
    assert.equal(piRes.editable.hasApiKey, true);
    assert.equal(piRes.editable.canLogin, true);
    assert.ok(piRes.editable.modelChoices?.includes('qwen3-coder'));

    // Verify collectAccountBindings with isolated tmpHome never leaks secrets and extracts masked info
    const isolatedBindings = await collectAccountBindings(
      [
        stubAgent('opencode', 'OpenCode'),
        stubAgent('antigravity', 'Antigravity'),
        stubAgent('cursor', 'Cursor Agent'),
        stubAgent('pi', 'Pi'),
      ],
      tmpHome
    );
    const cursorIsolated = isolatedBindings.find((b) => b.agentId === 'cursor');
    assert.equal(cursorIsolated?.kind, 'subscription');
    assert.equal(cursorIsolated?.emailMasked, 'bo***@cursor.sh');
    const agyIsolated = isolatedBindings.find((b) => b.agentId === 'antigravity');
    assert.equal(agyIsolated?.emailMasked, 'al***@example.com');
    const piIsolated = isolatedBindings.find((b) => b.agentId === 'pi');
    assert.equal(piIsolated?.emailMasked, '*@example.com');
    const isolatedBlob = JSON.stringify(isolatedBindings);
    assert.ok(!isolatedBlob.includes('sk-opencode-secret-xyz'), 'must not leak opencode key');
    assert.ok(!isolatedBlob.includes('AIza-secret-test'), 'must not leak gemini key');
    assert.ok(!isolatedBlob.includes('sk-pi-secret-123'), 'must not leak pi key');

    console.log('test_account_config: ok');
  } finally {
    fs.rmSync(tmpHome, { recursive: true, force: true });
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
