import * as fs from 'fs';
import * as path from 'path';
import * as os from 'os';
import { exec, execSync } from 'child_process';
import { DiscoveredAgent } from '../../../shared/protocol.js';
import { setRuntimeSessionOptionCatalog } from './sessionOptionCatalog.js';
import { discoverSessionOptions } from './sessionOptionDiscovery.js';

interface AgentCandidateConfig {
  id: string;
  name: string;
  tag: string;
  binaryNames: string[];
  versionFlag: string;
  authProbePaths: string[];
  capabilities: {
    supportsAcp: boolean;
    supportsStreamJson: boolean;
    supportsPty: boolean;
    supportsMcpInjection: boolean;
  };
}

const CANDIDATE_AGENTS: AgentCandidateConfig[] = [
  {
    id: 'claude-code',
    name: 'Claude Code',
    tag: 'Anthropic',
    binaryNames: ['claude'],
    versionFlag: '--version',
    authProbePaths: ['.claude/settings.json', '.claude/history.jsonl'],
    capabilities: {
      supportsAcp: false,
      supportsStreamJson: true,
      supportsPty: true,
      supportsMcpInjection: true,
    },
  },
  {
    id: 'codex',
    name: 'Codex CLI',
    tag: 'OpenAI',
    binaryNames: ['codex'],
    versionFlag: '--version',
    authProbePaths: ['.codex/auth.json', '.codex/config.toml'],
    capabilities: {
      supportsAcp: true,
      supportsStreamJson: true,
      supportsPty: true,
      supportsMcpInjection: true,
    },
  },
  {
    id: 'opencode',
    name: 'OpenCode',
    tag: 'ACP Native',
    binaryNames: ['opencode'],
    versionFlag: '-v',
    authProbePaths: ['.config/opencode', '.local/share/opencode/auth.json', '.local/share/opencode/opencode.db'],
    capabilities: {
      supportsAcp: true,
      supportsStreamJson: true,
      supportsPty: true,
      supportsMcpInjection: true,
    },
  },
  {
    id: 'antigravity',
    name: 'Antigravity',
    tag: 'Google',
    binaryNames: ['agy', 'antigravity'],
    versionFlag: '--version',
    authProbePaths: [
      '.gemini/antigravity-cli/antigravity-oauth-token',
      '.gemini/antigravity-cli/settings.json',
      '.gemini/oauth_creds.json',
    ],
    capabilities: {
      supportsAcp: true,
      supportsStreamJson: false,
      supportsPty: true,
      supportsMcpInjection: true,
    },
  },
  {
    id: 'cursor',
    name: 'Cursor Agent',
    tag: 'Anysphere',
    binaryNames: ['cursor-agent', 'agent'],
    versionFlag: '--version',
    authProbePaths: ['.cursor', '.cursor/cli-config.json', '.cursor/auth.json'],
    capabilities: {
      supportsAcp: false,
      supportsStreamJson: false,
      supportsPty: true,
      supportsMcpInjection: true,
    },
  },
  {
    id: 'pi',
    name: 'Pi',
    tag: 'Coding Agent',
    binaryNames: ['pi'],
    versionFlag: '--version',
    authProbePaths: ['.pi/agent/auth.json', '.pi/agent/settings.json', '.pi/agent/models.json'],
    capabilities: {
      supportsAcp: true,
      supportsStreamJson: true,
      supportsPty: true,
      supportsMcpInjection: true,
    },
  },
];

export class AgentDiscoveryService {
  private userEnvPaths: string[] = [];
  private cachedAgents: DiscoveredAgent[] | null = null;
  private lastScanTime = 0;
  private readonly CACHE_TTL_MS = 30_000;
  private inFlightDiscovery: Promise<DiscoveredAgent[]> | null = null;

  constructor() {
    this.initSearchPaths();
  }

  private initSearchPaths() {
    const home = os.homedir();
    const standardPaths = [
      '/opt/homebrew/bin',
      '/usr/local/bin',
      '/usr/bin',
      '/bin',
      '/usr/sbin',
      '/sbin',
      path.join(home, 'homebrew/bin'),
      path.join(home, '.local/bin'),
      path.join(home, 'bin'),
      path.join(home, '.bun/bin'),
      path.join(home, '.cargo/bin'),
      path.join(home, '.opencode/bin'),
      path.join(home, '.gemini/antigravity-cli/bin'),
      path.join(home, '.antigravity/bin'),
      path.join(home, '.antigravity-ide/antigravity-ide/bin'),
      '/Applications/OpenCode.app/Contents/MacOS',
      '/Applications/Antigravity.app/Contents/Resources/app/bin',
      '/Applications/Antigravity.app/Contents/Resources/bin',
      '/Applications/Cursor.app/Contents/Resources/app/bin',
    ];

    // Find node versions in nvm
    const nvmDir = path.join(home, '.nvm/versions/node');
    if (fs.existsSync(nvmDir)) {
      try {
        const versions = fs.readdirSync(nvmDir);
        for (const v of versions) {
          standardPaths.push(path.join(nvmDir, v, 'bin'));
        }
      } catch {}
    }

    // Try reading user shell PATH
    try {
      const shell = process.env.SHELL || '/bin/zsh';
      const shellPathOutput = execSync(`${shell} -l -c 'echo "___PATH___$PATH"'`, {
        encoding: 'utf8',
        timeout: 2000,
      });
      const marker = '___PATH___';
      const idx = shellPathOutput.indexOf(marker);
      if (idx !== -1) {
        const extracted = shellPathOutput.slice(idx + marker.length).trim().split('\n')[0];
        const parts = extracted.split(':').map((p) => p.trim()).filter(Boolean);
        standardPaths.unshift(...parts);
      }
    } catch {}

    // Inherit process.env.PATH
    if (process.env.PATH) {
      standardPaths.unshift(...process.env.PATH.split(':').filter(Boolean));
    }

    // Deduplicate
    this.userEnvPaths = Array.from(new Set(standardPaths));
  }

  public getSearchPaths(): string[] {
    return this.userEnvPaths;
  }

  public getCachedAgents(): DiscoveredAgent[] | null {
    return this.cachedAgents;
  }

  public invalidateCache(): void {
    this.cachedAgents = null;
    this.lastScanTime = 0;
  }

  public findBinary(binaryName: string): string | null {
    for (const dir of this.userEnvPaths) {
      const fullPath = path.join(dir, binaryName);
      try {
        if (fs.existsSync(fullPath)) {
          const stat = fs.statSync(fullPath);
          if (stat.isFile() && (stat.mode & 0o111)) {
            return fullPath;
          }
        }
      } catch {}
    }
    return null;
  }

  public async discoverAgents(forceRefresh = false): Promise<DiscoveredAgent[]> {
    const now = Date.now();
    if (!forceRefresh && this.cachedAgents && (now - this.lastScanTime < this.CACHE_TTL_MS)) {
      return this.cachedAgents;
    }

    if (this.inFlightDiscovery) {
      return this.inFlightDiscovery;
    }

    this.inFlightDiscovery = this.runDiscovery().finally(() => {
      this.inFlightDiscovery = null;
    });
    return this.inFlightDiscovery;
  }

  private async runDiscovery(): Promise<DiscoveredAgent[]> {
    const now = Date.now();

    const home = os.homedir();
    const discovered = await Promise.all(
      CANDIDATE_AGENTS.map(async (candidate): Promise<DiscoveredAgent> => {
        let resolvedBinary: string | null = null;
        for (const bName of candidate.binaryNames) {
          resolvedBinary = this.findBinary(bName);
          if (resolvedBinary) break;
        }

        const isAvailable = resolvedBinary !== null;

        // Check auth probes
        let authStatus: 'authenticated' | 'unauthenticated' | 'unknown' = 'unknown';
        if (candidate.authProbePaths.length > 0) {
          let hasAuth = false;
          for (const p of candidate.authProbePaths) {
            const target = path.isAbsolute(p) ? p : path.join(home, p);
            if (fs.existsSync(target)) {
              hasAuth = true;
              break;
            }
          }
          authStatus = hasAuth ? 'authenticated' : (isAvailable ? 'unauthenticated' : 'unknown');
        }

        let version = 'unknown';
        let sessionOptions = undefined as DiscoveredAgent['sessionOptions'];
        let sessionOptionsSource: DiscoveredAgent['sessionOptionsSource'] = 'empty';

        if (isAvailable && resolvedBinary) {
          const [probedVersion, discoveredOpts] = await Promise.all([
            this.probeVersion(resolvedBinary, candidate.versionFlag),
            discoverSessionOptions(candidate.id, resolvedBinary).catch((err: any) => {
              console.warn(`[AgentDiscovery] session options for ${candidate.id}:`, err?.message || err);
              return null;
            }),
          ]);
          version = probedVersion;
          if (discoveredOpts) {
            sessionOptions = discoveredOpts.catalog;
            sessionOptionsSource = discoveredOpts.source;
            setRuntimeSessionOptionCatalog(candidate.id, discoveredOpts.catalog);
          }
        }

        return {
          id: candidate.id,
          name: candidate.name,
          tag: candidate.tag,
          binaryPath: resolvedBinary || '',
          version,
          isAvailable,
          capabilities: candidate.capabilities,
          authStatus,
          sessionOptions,
          sessionOptionsSource,
        };
      })
    );

    this.cachedAgents = discovered;
    this.lastScanTime = now;
    return discovered;
  }

  private probeVersion(binaryPath: string, versionFlag: string): Promise<string> {
    return new Promise((resolve) => {
      exec(`"${binaryPath}" ${versionFlag}`, { timeout: 1500 }, (error, stdout, stderr) => {
        if (error) {
          resolve('installed');
          return;
        }
        const out = (stdout || stderr || '').trim().split('\n')[0] || 'installed';
        resolve(out.slice(0, 40));
      });
    });
  }
}
