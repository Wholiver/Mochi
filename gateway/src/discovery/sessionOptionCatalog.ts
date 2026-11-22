import type {
  AgentSessionOptionCatalog,
  CatalogModel,
  CatalogOption,
  ExplicitSessionOptions,
  SessionOptionValue,
} from '../../../shared/protocol.js';

/** Sentinel model id meaning "do not inject --model / -m". */
export function isCliDefaultModelId(modelId: string | undefined): boolean {
  return !modelId || modelId === '__cli_default__';
}

/** Legacy UI / config ids → canonical discovery ids. */
export const PROVIDER_ID_ALIASES: Record<string, string> = {
  claude: 'claude-code',
  gemini: 'antigravity',
  'gemini-cli': 'antigravity',
  agy: 'antigravity',
  antigravity: 'antigravity',
  'claude-code': 'claude-code',
  codex: 'codex',
  cursor: 'cursor',
  opencode: 'opencode',
  aider: 'aider',
  copilot: 'copilot',
  pi: 'pi',
};

export function normalizeProviderId(id: string): string {
  const trimmed = (id || '').trim().toLowerCase();
  if (!trimmed) return trimmed;
  return PROVIDER_ID_ALIASES[trimmed] || trimmed;
}

/** Runtime catalogs filled by live discovery (keyed by canonical agent id). */
const runtimeCatalogs = new Map<string, AgentSessionOptionCatalog>();

export function setRuntimeSessionOptionCatalog(
  agentId: string,
  catalog: AgentSessionOptionCatalog
): void {
  runtimeCatalogs.set(normalizeProviderId(agentId), catalog);
}

export function getAgentSessionOptionCatalog(agentId: string): AgentSessionOptionCatalog | null {
  const canonical = normalizeProviderId(agentId);
  return runtimeCatalogs.get(canonical) ?? null;
}

export function findCatalogModel(
  catalog: AgentSessionOptionCatalog,
  modelId: string | undefined
): CatalogModel | undefined {
  if (!modelId || isCliDefaultModelId(modelId)) {
    return catalog.models.find((m) => m.isDefault) || catalog.models[0];
  }
  return catalog.models.find((m) => m.id === modelId);
}

export function resolveActiveOptions(
  catalog: AgentSessionOptionCatalog,
  explicit: ExplicitSessionOptions | undefined
): CatalogOption[] {
  const model = findCatalogModel(catalog, explicit?.model);
  return model?.options ?? [];
}

export interface LaunchArgPlan {
  args: string[];
  applied: ExplicitSessionOptions;
}

/**
 * Build launch argv from *explicit* session options only.
 * Unset model/options → empty args (preserve CLI defaults).
 */
export function resolveAgentSessionOptionLaunch(
  agentId: string,
  explicit: ExplicitSessionOptions | undefined
): LaunchArgPlan {
  const catalog = getAgentSessionOptionCatalog(agentId);
  const applied: ExplicitSessionOptions = { options: {} };
  const args: string[] = [];

  if (!catalog || !explicit) {
    return { args, applied };
  }

  if (explicit.model && !isCliDefaultModelId(explicit.model) && catalog.modelLaunchFlag) {
    args.push(catalog.modelLaunchFlag, String(explicit.model));
    applied.model = explicit.model;
  }

  if (explicit.mode) {
    const modeStr = String(explicit.mode);
    const valid = !catalog.modes?.length || catalog.modes.some((m) => m.id === modeStr);
    if (valid) {
      applied.mode = modeStr;
    }
  }

  if (explicit.approvalMode) {
    const approvalStr = String(explicit.approvalMode);
    if (!isCliDefaultModelId(approvalStr)) {
      const valid = !catalog.approvalModes?.length || catalog.approvalModes.some((m) => m.id === approvalStr);
      if (valid) {
        applied.approvalMode = approvalStr;
      }
    }
  }

  if (catalog.agentId === 'codex') {
    if (applied.mode) {
      args.push('-c', `collaboration_mode="${applied.mode}"`);
    }
    if (applied.approvalMode === 'read-only') {
      args.push(
        '-c',
        'approval_policy="untrusted"',
        '-c',
        'approvals_reviewer="user"',
        '-c',
        'sandbox_mode="read-only"'
      );
    } else if (applied.approvalMode === 'workspace-write') {
      args.push(
        '-c',
        'approval_policy="on-request"',
        '-c',
        'approvals_reviewer="user"',
        '-c',
        'sandbox_mode="workspace-write"'
      );
    } else if (applied.approvalMode === 'auto') {
      args.push(
        '-c',
        'approval_policy="on-request"',
        '-c',
        'approvals_reviewer="auto_review"',
        '-c',
        'sandbox_mode="workspace-write"'
      );
    } else if (applied.approvalMode === 'danger-full-access') {
      args.push('-c', 'approval_policy="never"', '-c', 'sandbox_mode="danger-full-access"');
    } else if (applied.approvalMode) {
      args.push('-c', `sandbox_mode="${applied.approvalMode}"`);
    }
  } else if (catalog.agentId === 'claude-code') {
    if (applied.mode === 'plan') {
      args.push('--permission-mode', 'plan');
    } else if (applied.approvalMode) {
      const cliPermissionMode = applied.approvalMode === 'default' ? 'manual' : applied.approvalMode;
      args.push('--permission-mode', cliPermissionMode);
      if (applied.approvalMode === 'bypassPermissions') {
        args.push('--dangerously-skip-permissions');
      }
    } else if (applied.mode && applied.mode !== 'default') {
      args.push('--permission-mode', applied.mode);
    }
  } else if (catalog.agentId === 'opencode') {
    if (applied.mode) {
      args.push('--agent', applied.mode);
    }
    if (applied.approvalMode) {
      args.push('--approval-mode', applied.approvalMode);
    }
  } else if (catalog.agentId === 'antigravity') {
    if (applied.mode) {
      args.push('--mode', applied.mode);
    }
    if (applied.approvalMode) {
      args.push('--approval-mode', applied.approvalMode);
    }
  } else if (catalog.agentId === 'cursor') {
    if (applied.mode) {
      args.push('--mode', applied.mode);
    }
    if (applied.approvalMode === 'force') {
      args.push('--force');
    }
  } else if (catalog.agentId === 'aider') {
    if (applied.mode) {
      args.push('--chat-mode', applied.mode);
    }
    if (applied.approvalMode === 'yes-always') {
      args.push('--yes-always');
    }
  } else if (catalog.agentId === 'pi') {
    if (applied.approvalMode === 'autoApprove') {
      args.push('--approve');
    }
  } else if (applied.mode && catalog.modeLaunchFlag) {
    args.push(catalog.modeLaunchFlag, applied.mode);
  }

  const model = findCatalogModel(catalog, explicit.model);
  const optionDefs = model?.options ?? [];
  const picked = explicit.options || {};

  for (const [optId, rawValue] of Object.entries(picked)) {
    if (rawValue === undefined || rawValue === null || rawValue === '') continue;
    const def = optionDefs.find((o) => o.id === optId);
    if (!def?.launch) {
      applied.options![optId] = rawValue;
      continue;
    }

    const value = String(rawValue);
    applied.options![optId] = value;

    // fastMode boolean-ish
    if (optId === 'fastMode') {
      if (value === 'true' || value === '1' || value === 'on') {
        if (def.launch.valuePrefix) {
          args.push(def.launch.flag || '-c', `${def.launch.valuePrefix}fast`);
        } else if (def.launch.flag) {
          args.push(def.launch.flag);
        }
      }
      continue;
    }

    if (def.launch.configKey || def.launch.valuePrefix) {
      const flag = def.launch.flag || '-c';
      const payload = def.launch.valuePrefix
        ? `${def.launch.valuePrefix}${value}`
        : `${def.launch.configKey}=${value}`;
      args.push(flag, payload);
    } else if (def.launch.flag) {
      if (typeof rawValue === 'boolean') {
        if (rawValue) args.push(def.launch.flag);
      } else {
        args.push(def.launch.flag, value);
      }
    }
  }

  if (applied.options && Object.keys(applied.options).length === 0) {
    delete applied.options;
  }

  return { args, applied };
}

/** Map legacy thinkingEffort field into ExplicitSessionOptions when sessionOptions omitted. */
export function coerceLegacyThinkingEffort(
  agentId: string,
  thinkingEffort: string | undefined,
  existing: ExplicitSessionOptions | undefined
): ExplicitSessionOptions | undefined {
  if (existing?.options?.effort != null || existing?.options?.thinking != null) {
    return existing;
  }
  if (!thinkingEffort) return existing;

  const catalog = getAgentSessionOptionCatalog(agentId);
  if (!catalog) return existing;

  const model = findCatalogModel(catalog, existing?.model);
  const effortDef = model?.options.find((o) => o.id === 'effort' || o.id === 'thinking');
  if (!effortDef) return existing;

  const mapped = mapLegacyEffortValue(thinkingEffort, effortDef.choices.map((c) => c.value));
  if (!mapped) return existing;

  return {
    ...(existing || {}),
    options: {
      ...(existing?.options || {}),
      [effortDef.id]: mapped,
    },
  };
}

function mapLegacyEffortValue(
  effort: string,
  allowed: string[]
): SessionOptionValue | null {
  const aliases: Record<string, string[]> = {
    none: ['none', 'minimal'],
    minimal: ['minimal', 'none', 'low'],
    low: ['low'],
    med: ['medium', 'med'],
    medium: ['medium', 'med'],
    high: ['high'],
    xhigh: ['xhigh', 'high'],
    max: ['max', 'xhigh', 'high'],
    ultra: ['ultra', 'max', 'xhigh'],
  };
  const candidates = aliases[effort] || [effort];
  for (const c of candidates) {
    if (allowed.includes(c)) return c;
  }
  return null;
}

export function buildMidSessionCommands(
  agentId: string,
  explicit: ExplicitSessionOptions
): string[] {
  const catalog = getAgentSessionOptionCatalog(agentId);
  if (!catalog || !explicit) return [];
  const commands: string[] = [];

  if (explicit.model && !isCliDefaultModelId(explicit.model) && catalog.modelMidSessionCommand) {
    commands.push(catalog.modelMidSessionCommand.replace('{value}', String(explicit.model)));
  }

  const model = findCatalogModel(catalog, explicit.model);
  for (const [optId, value] of Object.entries(explicit.options || {})) {
    const def = model?.options.find((o) => o.id === optId);
    if (def?.midSessionCommand) {
      commands.push(def.midSessionCommand.replace('{value}', String(value)));
    }
  }
  return commands;
}
