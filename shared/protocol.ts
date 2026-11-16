/**
 * NotchAgent - Shared IPC & Protocol Specification
 * 
 * Defines the complete type-safe protocol contract shared between:
 * - `gateway/` (TypeScript ACP daemon & PTY multiplexer)
 * - `web/` (Browser-resident macOS Notch Cockpit frontend)
 * - `Sources/NotchAgent/AgentBridge/` (Native Swift AppKit/SwiftUI client)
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

export const ACP_PROTOCOL_VERSION = '2024-11-05';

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
}

export interface SseToolStartEvent {
  type: 'tool_start';
  tool: string;
  callId: string;
  args: Record<string, any>;
}

export interface SseToolResultEvent {
  type: 'tool_result';
  callId: string;
  result: string;
  isError: boolean;
}

export interface SseNeedsConfirmEvent {
  type: 'needs_confirm';
  confirmationId: string;
  command: string;
  reason: string;
}

export interface SseTodoSyncEvent {
  type: 'todo_sync';
  todos: Array<{
    id: string;
    content: string;
    status: 'pending' | 'in_progress' | 'completed' | 'cancelled';
  }>;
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

export interface SseThinkingEvent {
  type: 'thinking';
  content: string;
  duration?: number;
  isComplete?: boolean;
}

export interface SseToolCallEvent {
  type: 'tool_call';
  callId: string;
  tool: string;
  summary: string;
  status: 'running' | 'completed' | 'failed';
  duration?: number;
  output?: string;
}

export interface SseSessionMetaEvent {
  type: 'session_meta';
  providerId?: string;
  providerSessionId?: string;
  title?: string;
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
  | SseProviderEvent
  | SseDoneEvent
  | SseErrorEvent
  | SseThinkingEvent
  | SseToolCallEvent
  | SseSessionMetaEvent;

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
  | { type: 'exit'; exitCode: number; signal?: string };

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
