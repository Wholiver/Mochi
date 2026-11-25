import assert from 'assert';
import * as fs from 'fs';
import * as os from 'os';
import * as path from 'path';
import {
  getAgentExtensionCapabilities,
  getExtensionCatalog,
  installExtension,
  listInstalledExtensions,
  uninstallExtension,
  updateCodexTomlMcp,
} from '../src/discovery/extensionInstaller.js';

async function run() {
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'mochi-ext-test-'));
  const homeDir = path.join(tmpRoot, 'home');
  const cwdDir = path.join(tmpRoot, 'project');
  fs.mkdirSync(homeDir, { recursive: true });
  fs.mkdirSync(cwdDir, { recursive: true });

  let passed = 0;
  const check = (name: string, fn: () => void) => {
    fn();
    passed++;
    console.log(`  ✓ ${name}`);
  };

  console.log('Extension installer tests');

  // 1. Capabilities matrix
  check('capabilities match per-agent support', () => {
    const claude = getAgentExtensionCapabilities('claude-code');
    assert.strictEqual(claude.supportsSkill, true);
    assert.strictEqual(claude.supportsPlugin, true);
    assert.strictEqual(claude.supportsMcp, true);

    const codex = getAgentExtensionCapabilities('codex');
    assert.strictEqual(codex.supportsSkill, true);
    assert.strictEqual(codex.supportsPlugin, false);
    assert.strictEqual(codex.supportsMcp, true);

    const opencode = getAgentExtensionCapabilities('opencode');
    assert.strictEqual(opencode.supportsPlugin, true);
    assert.strictEqual(opencode.supportsMcp, true);
  });

  // 2. Codex plugin install rejected cleanly
  {
    const res = await installExtension(
      {
        agentId: 'codex',
        category: 'plugin',
        id: 'some-plugin',
        pluginSpec: 'some-plugin',
      },
      homeDir
    );
    assert.strictEqual(res.ok, false);
    passed++;
    console.log('  ✓ codex rejects unsupported plugin install');
  }

  // 3. Claude Code MCP (user + project)
  {
    const res = await installExtension(
      {
        agentId: 'claude-code',
        category: 'mcp',
        scope: 'user',
        id: 'context7',
        mcpSpec: {
          transport: 'stdio',
          command: 'npx',
          args: ['-y', '@upstash/context7-mcp@latest'],
        },
      },
      homeDir
    );
    assert.strictEqual(res.ok, true);
    const claudeJson = JSON.parse(fs.readFileSync(path.join(homeDir, '.claude.json'), 'utf8'));
    assert.deepStrictEqual(claudeJson.mcpServers.context7, {
      command: 'npx',
      args: ['-y', '@upstash/context7-mcp@latest'],
    });

    const projRes = await installExtension(
      {
        agentId: 'claude-code',
        category: 'mcp',
        scope: 'project',
        cwd: cwdDir,
        id: 'remote-mcp',
        mcpSpec: {
          transport: 'http',
          url: 'https://mcp.example.com/mcp',
          headers: { Authorization: 'Bearer token' },
        },
      },
      homeDir
    );
    assert.strictEqual(projRes.ok, true);
    const projMcp = JSON.parse(fs.readFileSync(path.join(cwdDir, '.mcp.json'), 'utf8'));
    assert.strictEqual(projMcp.mcpServers['remote-mcp'].type, 'http');
    assert.strictEqual(projMcp.mcpServers['remote-mcp'].url, 'https://mcp.example.com/mcp');
    passed++;
    console.log('  ✓ claude-code MCP writes ~/.claude.json and .mcp.json');
  }

  // 4. OpenCode MCP (local/remote) & Plugin
  {
    const resLocal = await installExtension(
      {
        agentId: 'opencode',
        category: 'mcp',
        scope: 'user',
        id: 'playwright',
        mcpSpec: {
          transport: 'stdio',
          command: 'npx',
          args: ['-y', '@playwright/mcp@latest'],
          env: { HEADLESS: '1' },
        },
      },
      homeDir
    );
    assert.strictEqual(resLocal.ok, true);

    const resRemote = await installExtension(
      {
        agentId: 'opencode',
        category: 'mcp',
        scope: 'user',
        id: 'ctx-remote',
        mcpSpec: {
          transport: 'http',
          url: 'https://mcp.context7.com/mcp',
        },
      },
      homeDir
    );
    assert.strictEqual(resRemote.ok, true);

    const resPlugin = await installExtension(
      {
        agentId: 'opencode',
        category: 'plugin',
        scope: 'user',
        id: 'opencode-browser',
        pluginSpec: 'opencode-browser',
      },
      homeDir
    );
    assert.strictEqual(resPlugin.ok, true);

    const oc = JSON.parse(
      fs.readFileSync(path.join(homeDir, '.config', 'opencode', 'opencode.json'), 'utf8')
    );
    assert.deepStrictEqual(oc.mcp.playwright, {
      type: 'local',
      command: ['npx', '-y', '@playwright/mcp@latest'],
      enabled: true,
      environment: { HEADLESS: '1' },
    });
    assert.deepStrictEqual(oc.mcp['ctx-remote'], {
      type: 'remote',
      url: 'https://mcp.context7.com/mcp',
      enabled: true,
    });
    assert.ok(oc.plugin.includes('opencode-browser'));
    passed++;
    console.log('  ✓ opencode MCP (local/remote) and plugin[] format');
  }

  // 5. Codex TOML MCP upsert & removal preserving existing config
  check('codex config.toml preserves existing settings and formats [mcp_servers]', () => {
    const initial = 'model = "gpt-5.4"\n\n[projects."/tmp"]\ntrust_level = "trusted"\n';
    const withMcp = updateCodexTomlMcp(initial, 'memory', {
      transport: 'stdio',
      command: 'npx',
      args: ['-y', '@modelcontextprotocol/server-memory'],
      env: { MEM_DIR: '/tmp/mem' },
    });
    assert.ok(withMcp.includes('model = "gpt-5.4"'));
    assert.ok(withMcp.includes('[mcp_servers.memory]'));
    assert.ok(withMcp.includes('command = "npx"'));
    assert.ok(withMcp.includes('[mcp_servers.memory.env]'));
    assert.ok(withMcp.includes('MEM_DIR = "/tmp/mem"'));

    const removed = updateCodexTomlMcp(withMcp, 'memory', null);
    assert.ok(removed.includes('model = "gpt-5.4"'));
    assert.ok(!removed.includes('[mcp_servers.memory]'));
  });

  // 6. Antigravity & Pi MCP format
  {
    const agyRes = await installExtension(
      {
        agentId: 'antigravity',
        category: 'mcp',
        id: 'remote-agy',
        mcpSpec: { transport: 'http', url: 'https://agy.example/mcp' },
      },
      homeDir
    );
    assert.strictEqual(agyRes.ok, true);
    const agyCfg = JSON.parse(
      fs.readFileSync(path.join(homeDir, '.gemini', 'antigravity', 'mcp_config.json'), 'utf8')
    );
    assert.strictEqual(agyCfg.mcpServers['remote-agy'].serverUrl, 'https://agy.example/mcp');

    const piRes = await installExtension(
      {
        agentId: 'pi',
        category: 'mcp',
        id: 'chrome-devtools',
        mcpSpec: { transport: 'stdio', command: 'npx', args: ['-y', 'chrome-devtools-mcp@latest'] },
      },
      homeDir
    );
    assert.strictEqual(piRes.ok, true);
    const piCfg = JSON.parse(
      fs.readFileSync(path.join(homeDir, '.pi', 'agent', 'mcp.json'), 'utf8')
    );
    assert.strictEqual(piCfg.mcpServers['chrome-devtools'].lifecycle, 'lazy');
    passed++;
    console.log('  ✓ antigravity serverUrl and pi lifecycle=lazy format');
  }

  // 7. Skill install + discovery + uninstall
  {
    const skillRes = await installExtension(
      {
        agentId: 'cursor',
        category: 'skill',
        scope: 'project',
        cwd: cwdDir,
        id: 'my-local-skill',
        description: 'Test local skill',
      },
      homeDir
    );
    assert.strictEqual(skillRes.ok, true);
    const skillMd = path.join(cwdDir, '.cursor', 'skills', 'my-local-skill', 'SKILL.md');
    assert.ok(fs.existsSync(skillMd));

    const installed = listInstalledExtensions('cursor', cwdDir, homeDir);
    assert.ok(installed.some((i) => i.category === 'skill' && i.id === 'my-local-skill'));

    const catalog = await getExtensionCatalog({
      agentId: 'cursor',
      cwd: cwdDir,
      homeDir,
    });
    assert.strictEqual(catalog.agentId, 'cursor');
    assert.ok(catalog.installed.some((i) => i.id === 'my-local-skill'));

    const uninst = await uninstallExtension(
      {
        agentId: 'cursor',
        category: 'skill',
        scope: 'project',
        cwd: cwdDir,
        id: 'my-local-skill',
      },
      homeDir
    );
    assert.strictEqual(uninst.ok, true);
    assert.ok(!fs.existsSync(skillMd));
    passed++;
    console.log('  ✓ skill install, discovery, and uninstall');
  }

  // 8. Project-scope MCP & Plugin discovery for codex, opencode, and pi
  {
    const codexMcpRes = await installExtension(
      {
        agentId: 'codex',
        category: 'mcp',
        scope: 'project',
        cwd: cwdDir,
        id: 'proj-codex-mcp',
        mcpSpec: { transport: 'stdio', command: 'node', args: ['server.js'] },
      },
      homeDir
    );
    assert.strictEqual(codexMcpRes.ok, true);
    assert.ok(
      listInstalledExtensions('codex', cwdDir, homeDir).some(
        (i) => i.category === 'mcp' && i.id === 'proj-codex-mcp'
      )
    );

    const ocMcpRes = await installExtension(
      {
        agentId: 'opencode',
        category: 'mcp',
        scope: 'project',
        cwd: cwdDir,
        id: 'proj-oc-mcp',
        mcpSpec: { transport: 'stdio', command: 'node', args: ['oc.js'] },
      },
      homeDir
    );
    assert.strictEqual(ocMcpRes.ok, true);
    const ocPluginRes = await installExtension(
      {
        agentId: 'opencode',
        category: 'plugin',
        scope: 'project',
        cwd: cwdDir,
        id: 'proj-oc-plugin',
        pluginSpec: 'proj-oc-plugin',
      },
      homeDir
    );
    assert.strictEqual(ocPluginRes.ok, true);
    const ocInstalled = listInstalledExtensions('opencode', cwdDir, homeDir);
    assert.ok(ocInstalled.some((i) => i.category === 'mcp' && i.id === 'proj-oc-mcp'));
    assert.ok(ocInstalled.some((i) => i.category === 'plugin' && i.id === 'proj-oc-plugin'));

    const piMcpRes = await installExtension(
      {
        agentId: 'pi',
        category: 'mcp',
        scope: 'project',
        cwd: cwdDir,
        id: 'proj-pi-mcp',
        mcpSpec: { transport: 'stdio', command: 'node', args: ['pi.js'] },
      },
      homeDir
    );
    assert.strictEqual(piMcpRes.ok, true);
    assert.ok(
      listInstalledExtensions('pi', cwdDir, homeDir).some(
        (i) => i.category === 'mcp' && i.id === 'proj-pi-mcp'
      )
    );

    passed++;
    console.log('  ✓ project-scope discovery for codex, opencode, and pi');
  }

  fs.rmSync(tmpRoot, { recursive: true, force: true });
  console.log(`\nResult: ${passed} passed, 0 failed`);
}

run().catch((err) => {
  console.error(err);
  process.exit(1);
});
