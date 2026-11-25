/**
 * Mochi - Shared IPC & Protocol Specification
 * 
 * Defines the complete type-safe protocol contract shared between:
 * - `gateway/` (TypeScript ACP daemon & PTY multiplexer)
 * - `web/` (Browser-resident macOS Notch Cockpit frontend)
 * - `Sources/Mochi/AgentBridge/` (Native Swift AppKit/SwiftUI client)
 */

// ============================================================================
// 1. JSON-RPC 2.0 Base Types
// ============================================================================

export type JsonRpcId = string | number | null;

export interface JsonRpcRequest<TMethod extends string = string, TParams = unknown> {
  jsonrpc: '2.0';
  id: JsonRpcId;
  method: TMethod;
  params: TParams;
}

export interface JsonRpcResponse<TResult = unknown> {
  jsonrpc: '2.0';
  id: JsonRpcId;
  result?: TResult;
  error?: JsonRpcError;
}

export interface JsonRpcNotification<TMethod extends string = string, TParams = unknown> {
  jsonrpc: '2.0';
  method: TMethod;
  params: TParams;
}

export interface JsonRpcError {
  code: number;
  message: string;
  data?: unknown;
}

export const JsonRpcStandardErrors = {
  PARSE_ERROR: -32700,
  INVALID_REQUEST: -32600,
  METHOD_NOT_FOUND: -32601,
  INVALID_PARAMS: -32602,
  INTERNAL_ERROR: -32603,
  // ACP / Application error range
  SESSION_NOT_FOUND: -32001,
  AGENT_UNAVAILABLE: -32002,
  PERMISSION_DENIED: -32003,
  TIMEOUT: -32004,
  TASK_CANCELLED: -32005,
} as const;

// ============================================================================
// 2. ACP (Agent Client Protocol) Standard Specification
// ============================================================================

export const ACP_PROTOCOL_VERSION = 1;

export interface ClientCapabilities {
  streaming?: boolean;
  notifications?: boolean;
  fs?: {
    readTextFile?: boolean;
    writeTextFile?: boolean;
  };
  terminal?: {
    embedded?: boolean;
  };
  tools?: {
    interception?: boolean;
  };
}

export interface AgentCapabilities {
  promptStreaming?: boolean;
  thoughtStreaming?: boolean;
  toolCallInterception?: boolean;
  mcpServerSupport?: boolean;
  worktreeIsolation?: boolean;
}

export interface InitializeParams {
  protocolVersion: string;
  clientInfo: {
    name: string;
    version: string;
  };
  capabilities: ClientCapabilities;
}

export interface InitializeResult {
  protocolVersion: string;
  agentInfo: {
    name: string;
    version: string;
  };
  capabilities: AgentCapabilities;
}

export interface McpServerConfig {
  name: string;
  command: string;
  args?: string[];
  env?: Record<string, string>;
}

export interface SessionNewParams {
  sessionId: string;
  cwd: string;
  model?: string;
  mcpServers?: McpServerConfig[];
  useWorktree?: boolean;
}

export interface SessionNewResult {
  sessionId: string;
  status: 'ready' | 'initializing';
  worktreePath?: string;
  branchName?: string;
}

export interface PromptAttachment {
  type: 'file' | 'image';
  name: string;
  path: string;
  mimeType?: string;
  data?: string; // Base64 data for images
  content?: string; // Text content if small
}

export interface SessionPromptParams {
  sessionId: string;
  prompt: string;
  attachments?: PromptAttachment[];
  context?: {
    activeFilePath?: string;
    gitDiff?: string;
  };
}

export interface SessionPromptResult {
  turnId: string;
  status: 'processing' | 'completed';
}

export interface SessionCancelParams {
  sessionId: string;
  reason?: 'user_cancelled' | 'timeout' | 'error';
}

export interface SessionCancelResult {
  sessionId: string;
  status: 'cancelled';
}

// ============================================================================
// 3. ACP Streaming Notifications (`session/update`)
// ============================================================================

export type SessionUpdateType =
  | 'agent_message_chunk'
  | 'thought_chunk'
  | 'tool_call'
  | 'tool_call_update'
  | 'tool_result'
  | 'plan_update'
  | 'turn_complete';

export interface AgentMessageChunk {
  updateType: 'agent_message_chunk';
  sessionId: string;
  turnId: string;
  content: string;
}

export interface ThoughtChunk {
  updateType: 'thought_chunk';
  sessionId: string;
  turnId: string;
  thought: string;
}

export interface ToolCallUpdate {
  updateType: 'tool_call';
  sessionId: string;
  turnId: string;
  callId: string;
  tool: string;
  args: Record<string, any>;
}

export interface ToolCallProgressUpdate {
  updateType: 'tool_call_update';
  sessionId: string;
  turnId: string;
  callId: string;
  outputDelta: string;
}

export interface ToolResultUpdate {
  updateType: 'tool_result';
  sessionId: string;
  turnId: string;
  callId: string;
  result: string;
  isError: boolean;
}

export interface PlanUpdate {
  updateType: 'plan_update';
  sessionId: string;
  turnId: string;
  todos: Array<{
    id: string;
    content: string;
    status: 'pending' | 'in_progress' | 'completed' | 'cancelled';
  }>;
}

export interface TurnCompleteUpdate {
  updateType: 'turn_complete';
  sessionId: string;
  turnId: string;
  usage?: {
    inputTokens?: number;
    outputTokens?: number;
    cacheReadTokens?: number;
  };
}

export type SessionUpdateParams =
  | AgentMessageChunk
  | ThoughtChunk
  | ToolCallUpdate
  | ToolCallProgressUpdate
  | ToolResultUpdate
  | PlanUpdate
  | TurnCompleteUpdate;

// ============================================================================
// 4. ACP Permission Interception (`session/request_permission`)
// ============================================================================

export type RiskLevel = 'low' | 'medium' | 'high' | 'critical';

export interface RequestPermissionParams {
  sessionId: string;
  permissionId: string;
  tool: string;
  riskLevel: RiskLevel;
  reason: string;
  command?: string;
  diff?: string;
  path?: string;
}

export interface RequestPermissionResult {
  approved: boolean;
  scope?: 'once' | 'session' | 'always';
  reason?: string;
  modifiedCommand?: string;
}

// ============================================================================
// 5. Gateway Server-Sent Events (SSE) Protocol (Matching AgentClient.swift)
// ============================================================================

export type SseStatusKind = 'thinking' | 'acting' | 'waiting_confirm' | 'idle';

export interface SseStatusEvent {
  type: 'status';
  status: SseStatusKind;
}

export interface SseNarrateEvent {
  type: 'narrate';
  content: string;
}

export interface SseTextDeltaEvent {
  type: 'text_delta';
  content: string;
  parentCallId?: string;
  subagentId?: string;
  subagentName?: string;
}

export interface SseToolStartEvent {
  type: 'tool_start';
  tool: string;
  callId: string;
  args: Record<string, any>;
  parentCallId?: string;
  subagentId?: string;
  subagentName?: string;
}

export interface SseToolResultEvent {
  type: 'tool_result';
  callId: string;
  result: string;
  isError: boolean;
  parentCallId?: string;
  subagentId?: string;
  subagentName?: string;
}

export type ConfirmPromptKind = 'permission' | 'ask' | 'plan';

export interface ConfirmPermissionOption {
  id: string;
  label: string;
  kind?: string;
}

export interface AskQuestionChoice {
  label: string;
  description?: string;
}

export interface AskQuestionItem {
  id: string;
  header?: string;
  question: string;
  multiSelect?: boolean;
  options: AskQuestionChoice[];
}

export interface SseNeedsConfirmEvent {
  type: 'needs_confirm';
  confirmationId: string;
  command: string;
  reason: string;
  kind?: ConfirmPromptKind;
  tool?: string;
  path?: string;
  diff?: string;
  riskLevel?: RiskLevel;
  options?: ConfirmPermissionOption[];
  questions?: AskQuestionItem[];
  planContent?: string;
  subagentId?: string;
  subagentName?: string;
}

export interface SseTodoSyncEvent {
  type: 'todo_sync';
  todos: Array<{
    id: string;
    content: string;
    status: 'pending' | 'in_progress' | 'completed' | 'cancelled';
  }>;
  subagentId?: string;
}

export interface SseProviderEvent {
  type: 'provider';
  providerId: string;
}

export interface SseDoneEvent {
  type: 'done';
}

export interface SseErrorEvent {
  type: 'error';
  message: string;
}

export interface SseDiffHunkEvent {
  type: 'diff_hunk';
  hunk: DiffHunkFile;
}

export interface SsePlanStepEvent {
  type: 'plan_step';
  stepId: string;
  text: string;
  status: 'pending' | 'running' | 'completed';
}

export interface SsePlanUpdateEvent {
  type: 'plan_update';
  title?: string;
  explanation?: string;
  content?: string;
  isComplete?: boolean;
  steps?: Array<{
    id: string;
    content: string;
    status: 'pending' | 'in_progress' | 'completed' | 'cancelled';
  }>;
  subagentId?: string;
}

export interface SseThinkingEvent {
  type: 'thinking';
  content: string;
  duration?: number;
  isComplete?: boolean;
  parentCallId?: string;
  subagentId?: string;
  subagentName?: string;
}

export interface SseToolCallEvent {
  type: 'tool_call';
  callId: string;
  tool: string;
  summary: string;
  status: 'running' | 'completed' | 'failed';
  duration?: number;
  output?: string;
  parentCallId?: string;
  subagentId?: string;
  subagentName?: string;
  subagentModel?: string;
}

export interface SseSessionMetaEvent {
  type: 'session_meta';
  providerId?: string;
  providerSessionId?: string;
  title?: string;
}

export interface SseModeChangedEvent {
  type: 'mode_changed';
  mode: string;
}

export interface SseCheckpointEvent {
  type: 'checkpoint';
  checkpointId: string;
  turnIndex: number;
  canRevertFiles: boolean;
  providerId: string;
}

export type SseEvent =
  | SseStatusEvent
  | SseNarrateEvent
  | SseTextDeltaEvent
  | SseToolStartEvent
  | SseToolResultEvent
  | SseNeedsConfirmEvent
  | SseTodoSyncEvent
  | SseDiffHunkEvent
  | SsePlanStepEvent
  | SsePlanUpdateEvent
  | SseProviderEvent
  | SseDoneEvent
  | SseErrorEvent
  | SseThinkingEvent
  | SseToolCallEvent
  | SseSessionMetaEvent
  | SseModeChangedEvent
  | SseCheckpointEvent;

// ============================================================================
// 6. Gateway REST API Contracts
// ============================================================================

export interface HealthResponse {
  status: 'ok';
  uptime: number;
  version: string;
  activeSessions: number;
  detectedAgentsCount: number;
}

export interface DiscoveredAgent {
  id: string;
  name: string;
  tag: string;
  binaryPath: string;
  version: string;
  isAvailable: boolean;
  capabilities: {
    supportsAcp: boolean;
    supportsStreamJson: boolean;
    supportsPty: boolean;
    supportsMcpInjection: boolean;
  };
  authStatus: 'authenticated' | 'unauthenticated' | 'unknown';
  /** Per-agent composer schema — drives UI pickers and launch argv mapping. */
  sessionOptions?: AgentSessionOptionCatalog;
  /** Where sessionOptions came from: live CLI, on-disk cache, --help parse, or empty. */
  sessionOptionsSource?: 'live' | 'cache' | 'help' | 'empty';
  /** True when this entry is a user-defined profile derived from a base agent. */
  isProfile?: boolean;
  baseAgentId?: string;
}

export interface AgentsListResponse {
  activeProviderId: string;
  agents: DiscoveredAgent[];
  profiles?: AgentProfile[];
}

// ============================================================================
// 5b. User Center — account / plan / local API bindings
// ============================================================================

/** How the agent is authenticated / routed for model calls. */
export type AgentBindingKind =
  | 'subscription'
  | 'api_key'
  | 'local_api'
  | 'unauthenticated'
  | 'unknown';

export interface AgentUsageLimit {
  /** Display label, e.g. "5 小时窗口" / "周限额" */
  label: string;
  used?: number;
  limit?: number;
  remaining?: number;
  /** Unit hint for UI: requests | tokens | percent | credits */
  unit?: string;
  resetsAt?: string;
}

export interface AgentLocalApiInfo {
  baseUrl: string;
  reachable: boolean;
  statusCode?: number;
  modelCount?: number;
  providerLabel?: string;
  /** Short human status: 在线 / 离线 / 需鉴权 / 服务异常 */
  statusLabel: string;
}

export interface AgentAccountDetailRow {
  label: string;
  value: string;
}

export type AgentSettingKind = 'select' | 'toggle' | 'text';

export interface AgentSettingChoice {
  value: string;
  label: string;
}

export interface AgentEditableSetting {
  key: string;
  label: string;
  description?: string;
  kind: AgentSettingKind;
  value: string;
  choices?: AgentSettingChoice[];
  placeholder?: string;
}

export interface AgentCustomProvider {
  id: string;
  baseUrl?: string;
  apiType?: string;
  hasApiKey: boolean;
  models: string[];
}

/** Auth method offered by a `/connect`-style provider entry. */
export type AgentConnectAuthMethod = 'oauth' | 'api_key' | 'command' | 'other';

/**
 * One row in an OpenCode `/connect` or Pi `/login`·`/connect` style catalog.
 * Status mirrors pi-connect: connected (auth.json) | env | new.
 */
export interface AgentConnectProvider {
  id: string;
  name: string;
  methods: AgentConnectAuthMethod[];
  status: 'connected' | 'env' | 'new';
  /** Saved credential kind when status is connected. */
  authType?: 'oauth' | 'api' | 'api_key' | 'environment';
  /** Preferred method label to pass to CLI (e.g. OpenCode `--method`). */
  preferredMethod?: string;
  /** True for the catch-all Other / custom OpenAI-compatible path. */
  isCustom?: boolean;
}

export interface AgentEditableConfig {
  model?: string;
  effort?: string;
  baseUrl?: string;
  hasApiKey?: boolean;
  modelChoices?: string[];
  effortChoices?: string[];
  canEditModel: boolean;
  canEditEffort: boolean;
  canEditBaseUrl: boolean;
  canEditApiKey: boolean;
  /** False for API-key-only agents (e.g. Aider) that have no interactive login/logout flow. */
  canLogin?: boolean;
  /** True for multi-provider aggregators (OpenCode, Pi) that support managing multiple named API providers. */
  supportsMultiProvider?: boolean;
  customProviders?: AgentCustomProvider[];
  /**
   * OpenCode `/connect` / Pi `/login` style provider catalog for the User Center UI.
   * When present, the client should render this instead of a crude OAuth-vs-custom-API toggle.
   */
  connectProviders?: AgentConnectProvider[];
  /** Short hint shown above the catalog (e.g. "对齐 OpenCode /connect"). */
  connectHint?: string;
  settings?: AgentEditableSetting[];
}

export interface AgentAccountBinding {
  agentId: string;
  agentName: string;
  kind: AgentBindingKind;
  /** True when CLI binary is installed / available. */
  isAvailable: boolean;
  /** True when some form of auth or local endpoint is configured. */
  isBound: boolean;
  planName?: string;
  planType?: string;
  emailMasked?: string;
  accountIdMasked?: string;
  subscriptionActiveUntil?: string;
  localApi?: AgentLocalApiInfo;
  limits?: AgentUsageLimit[];
  details?: AgentAccountDetailRow[];
  /** Editable fields surfaced in User Center. */
  editable?: AgentEditableConfig;
  lastCheckedAt: string;
}

export interface AccountConfigUpdateRequest {
  agentId: string;
  model?: string;
  effort?: string;
  baseUrl?: string;
  apiKey?: string;
  clearApiKey?: boolean;
  settings?: Record<string, string | boolean | null>;
  /** Also switch Mochi active provider to this agent. */
  setActive?: boolean;
}

export interface AccountConfigUpdateResponse {
  ok: boolean;
  message?: string;
  activeProviderId?: string;
  editable?: AgentEditableConfig;
  binding?: AgentAccountBinding;
}

export interface AccountCenterResponse {
  activeProviderId: string;
  gatewayConnected: true;
  bindings: AgentAccountBinding[];
  refreshedAt: string;
}

// ============================================================================
// 6a. Per-agent Session Option Catalog (Orca-style)
// ============================================================================

/** Explicit user selections only — omit a key to keep the agent's own CLI default. */
export type SessionOptionValue = string | number | boolean;

export interface CatalogOptionChoice {
  value: string;
  label: string;
}

export type CatalogOptionId = 'effort' | 'thinking' | 'fastMode' | 'permissionMode' | string;

export interface CatalogOption {
  id: CatalogOptionId;
  label: string;
  choices: CatalogOptionChoice[];
  /** Default shown in UI; never auto-injected into launch unless user picked explicitly. */
  defaultValue?: string;
  /** How this option maps to CLI argv / ACP fields. */
  launch?: CatalogOptionLaunch;
  /** Mid-session slash / PTY command template, e.g. "/effort {value}". */
  midSessionCommand?: string;
}

export interface CatalogOptionLaunch {
  /** Positional or flag style: "--model", "-m", "-c" */
  flag?: string;
  /** For Codex-style `-c key=value` config overrides. */
  configKey?: string;
  /** Prefix before value when using a bare flag, e.g. "model_reasoning_effort=" */
  valuePrefix?: string;
}

export interface CatalogModel {
  id: string;
  label: string;
  isDefault?: boolean;
  options: CatalogOption[];
}

export interface AgentModeOption {
  id: string;
  label: string;
  description?: string;
  isDefault?: boolean;
}

export interface AgentSessionOptionCatalog {
  agentId: string;
  supportsExecutionMode: boolean;
  supportsWorktree: boolean;
  /** Real modes discovered from the agent CLI/protocol itself (never fabricated). */
  modes?: AgentModeOption[];
  /** Real approval/bypass levels discovered from the agent CLI itself (never fabricated). */
  approvalModes?: AgentModeOption[];
  /** Launch flag used when an explicit mode is selected (e.g. "--permission-mode"). */
  modeLaunchFlag?: string;
  /** Launch flag used when an explicit model is selected (e.g. "--model", "-m"). */
  modelLaunchFlag?: string;
  /** Mid-session model switch command template, e.g. "/model {value}". */
  modelMidSessionCommand?: string;
  models: CatalogModel[];
}

export interface AgentProfile {
  id: string;
  baseAgentId: string;
  label: string;
  command?: string;
  args?: string[];
  env?: Record<string, string>;
}

export interface ExplicitSessionOptions {
  /** Model id only when user explicitly picked one. */
  model?: string;
  /** Mode id only when user explicitly picked one (from catalog.modes). */
  mode?: string;
  /** Approval/bypass level id only when user explicitly picked one (from catalog.approvalModes). */
  approvalMode?: string;
  /** Option id → value; only keys the user explicitly set. */
  options?: Record<string, SessionOptionValue>;
}

export type ExecutionMode = 'act' | 'plan';
export type ThinkingEffort = 'none' | 'low' | 'med' | 'high';

export interface ContextMention {
  type: 'file' | 'git' | 'terminal' | 'symbol';
  label: string;
  value: string;
}

export interface DiffHunkFile {
  filePath: string;
  oldPath?: string;
  status: 'added' | 'modified' | 'deleted';
  additions: number;
  deletions: number;
  patch: string;
}

export interface PlanStepItem {
  stepId: string;
  text: string;
  status: 'pending' | 'running' | 'completed';
}

export interface AgentEngineConfig {
  id: string;
  name: string;
  binaryPath: string;
  isAvailable: boolean;
  version?: string;
  authStatus?: 'authenticated' | 'unauthenticated' | 'unknown';
  customArgs?: string[];
  envOverrides?: Record<string, string>;
}

export interface AppSettings {
  activeProviderId: string;
  workspacePath: string;
  globalHotkey: string;
  mascotShape: BloubShape;
  soundEnabled: boolean;
  autoExpandOnHover: boolean;
  defaultExecutionMode?: ExecutionMode;
  defaultThinkingEffort?: ThinkingEffort;
  securitySandboxLevel?: 'strict' | 'standard' | 'yolo';
  blockedCommands?: string[];
  agentOverrides?: Record<string, Partial<AgentEngineConfig>>;
  apiKeys?: {
    anthropic?: string;
    openai?: string;
    gemini?: string;
  };
}

export interface ChatRequestBody {
  prompt: string;
  sessionId: string;
  providerId: string;
  cwd: string;
  providerSessionId?: string;
  executionMode?: ExecutionMode;
  /** @deprecated Prefer sessionOptions.options.effort / thinking — kept for older clients. */
  thinkingEffort?: ThinkingEffort;
  worktreeIsolated?: boolean;
  /** Explicit per-agent session options (model + effort etc). Unset keys = CLI default. */
  sessionOptions?: ExplicitSessionOptions;
  contextMentions?: ContextMention[];
  images?: Array<{
    name: string;
    mimeType: string;
    data: string;
    path: string;
  }>;
  attachments?: Array<{
    index: number;
    name: string;
    path: string;
    type: 'file' | 'image';
    mimeType?: string;
    data?: string;
    content?: string;
  }>;
}

export interface SessionOptionsRequestBody {
  sessionId: string;
  sessionOptions: ExplicitSessionOptions;
}

export interface SessionOptionsResponse {
  success: boolean;
  sessionId: string;
  applied: ExplicitSessionOptions;
  midSessionCommands?: string[];
  needsTerminalInteraction?: boolean;
}

export interface ConfirmRequestBody {
  confirmationId: string;
  approved: boolean;
  modifiedCommand?: string;
  optionId?: string;
  answers?: Record<string, string | string[]>;
  feedback?: string;
}

export interface ConfirmResponse {
  success: boolean;
  confirmationId: string;
  approved: boolean;
}

export interface CancelRequestBody {
  sessionId?: string;
}

export interface CancelResponse {
  success: boolean;
  sessionId?: string;
}

export interface RollbackRequestBody {
  sessionId: string;
  checkpointId?: string;
  numTurns?: number;
}

export interface RollbackResponse {
  success: boolean;
  sessionId: string;
  revertedFiles?: string[];
  message?: string;
}

// ============================================================================
// 7. WebSocket PTY Protocol (`/ws/pty/:sessionId`)
// ============================================================================

export type PtyClientFrame =
  | { type: 'input'; data: string }
  | { type: 'resize'; cols: number; rows: number }
  | { type: 'signal'; signal: 'SIGINT' | 'SIGTERM' | 'SIGKILL' };

export type PtyServerFrame =
  | { type: 'output'; data: string }
  | { type: 'replay'; data: string }
  | { type: 'exit'; exitCode: number; signal?: string }
  | { type: 'status'; state: 'idle' | 'busy'; processName?: string };

// ============================================================================
// 8. Telemetry & Heatmap Protocol
// ============================================================================

export interface ActivityDay {
  id: string; // "YYYY-MM-DD"
  date: string;
  level: 0 | 1 | 2 | 3;
  count: number;
}

export interface ActivityStats {
  total: number;
  activeDays: number;
  currentStreak: number;
  bestStreak: number;
  todayCount: number;
  weekCount: number;
}

export interface TelemetryHeatmapResponse {
  weeks: number;
  days: ActivityDay[];
  stats: ActivityStats;
}

// ============================================================================
// 9. Mascot (Bloub) State & Reactive Protocol
// ============================================================================

export type BloubState =
  | 'idle'
  | 'thinking'
  | 'orbit'
  | 'alert'
  | 'wink'
  | 'exclaim'
  | 'sleep'
  | 'wide'
  | 'notify'
  | 'play'
  | 'swirl'
  | 'burst'
  | 'comet';

export type BloubShape =
  | 'squircle'
  | 'hexagon'
  | 'triangle'
  | 'egg'
  | 'cercle'
  | 'galet'
  | 'capsule'
  | 'nuage'
  | 'goutte';

export interface BloubGaze {
  yaw: number;   // -38 deg to +38 deg
  pitch: number; // -30 deg to +30 deg
}

// ============================================================================
// 10. Git Worktree Management Models
// ============================================================================

export interface WorktreeSession {
  sessionId: string;
  worktreePath: string;
  branchName: string;
  baseBranch: string;
  createdAt: number;
}

export interface WorktreeDiffFile {
  path: string;
  status: 'added' | 'modified' | 'deleted';
  additions: number;
  deletions: number;
}

export interface WorktreeDiff {
  sessionId: string;
  files: WorktreeDiffFile[];
  unifiedDiff: string;
}

// ============================================================================
// 11. Slash Command / Skill / Plugin / MCP Catalog
// ============================================================================

export type SlashItemCategory = 'skill' | 'plugin' | 'mcp' | 'command';

export interface SlashCatalogItem {
  id: string;
  name: string;
  description: string;
  category: SlashItemCategory;
  insertText: string;
  source?: string;
  enabled?: boolean;
}

export interface SlashCatalogResponse {
  agentId: string;
  cwd?: string;
  items: SlashCatalogItem[];
}

// ============================================================================
// 12. Extension (Skill / Plugin / MCP) Catalog & Installer
// ============================================================================

export type ExtensionCategory = 'skill' | 'plugin' | 'mcp';
export type ExtensionScope = 'user' | 'project';

export interface AgentExtensionCapabilities {
  agentId: string;
  supportsSkill: boolean;
  supportsPlugin: boolean;
  supportsMcp: boolean;
  supportsProjectScope: boolean;
  pluginNote?: string;
  skillFormat: string;
  mcpFormat: string;
  pluginFormat?: string;
}

export interface InstalledExtensionItem {
  id: string;
  name: string;
  description: string;
  category: ExtensionCategory;
  scope: ExtensionScope;
  source: string;
  location?: string;
  removable: boolean;
}

export interface InstallableMcpSpec {
  transport: 'stdio' | 'http' | 'sse';
  command?: string;
  args?: string[];
  env?: Record<string, string>;
  url?: string;
  headers?: Record<string, string>;
  bearerTokenEnvVar?: string;
}

export interface CatalogExtensionItem {
  id: string;
  name: string;
  description: string;
  category: ExtensionCategory;
  source: string;
  repository?: string;
  homepage?: string;
  author?: string;
  iconUrl?: string;
  installed: boolean;
  /** For skills: GitHub `owner/repo` or `owner/repo@skill` */
  skillSource?: string;
  /** For plugins: agent-specific package/plugin spec */
  pluginSpec?: string;
  /** For MCP: structured server config */
  mcpSpec?: InstallableMcpSpec;
}

export interface ExtensionCatalogResponse {
  agentId: string;
  cwd?: string;
  capabilities: AgentExtensionCapabilities;
  installed: InstalledExtensionItem[];
  catalog: CatalogExtensionItem[];
  nextCursor?: string;
  nextSkillPage?: number;
  totalSkills?: number;
  nextPluginPage?: number;
}

export interface ExtensionInstallRequest {
  agentId: string;
  category: ExtensionCategory;
  scope?: ExtensionScope;
  cwd?: string;
  id: string;
  name?: string;
  description?: string;
  skillSource?: string;
  pluginSpec?: string;
  mcpSpec?: InstallableMcpSpec;
}

export interface ExtensionUninstallRequest {
  agentId: string;
  category: ExtensionCategory;
  scope?: ExtensionScope;
  cwd?: string;
  id: string;
}

export interface ExtensionActionResponse {
  ok: boolean;
  message: string;
  item?: InstalledExtensionItem;
}
