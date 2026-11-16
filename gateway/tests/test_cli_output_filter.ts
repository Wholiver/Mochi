import {
  isNoiseLine,
  isSoftWarningMessage,
  filterCliNoiseChunk,
  CodexTranscriptExtractor,
  JsonLineChatExtractor,
  classifyCodexJsonEvent,
} from '../src/adapters/cliOutputFilter.js';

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

console.log('CLI output filter');

assert(isNoiseLine('2026-11-13T07:11:29.018499Z ERROR codex_models_manager::cache: boom'), 'timestamp ERROR is noise');
assert(isNoiseLine('OpenAI Codex v0.145.0'), 'banner is noise');
assert(!isNoiseLine('你好。说任务。'), 'reply is not noise');
assert(isSoftWarningMessage('Model metadata for `tierflow` not found. Defaulting to fallback metadata'), 'soft warning');

const mixed = filterCliNoiseChunk('2026-11-13T07:11:29Z ERROR boom\nhello world\n');
assert(mixed.includes('hello world') && !mixed.includes('ERROR boom'), 'chunk filter keeps reply');

assert(classifyCodexJsonEvent({ type: 'item.completed', item: { type: 'agent_message', text: 'hi' } }).kind === 'text', 'agent_message');
assert(
  classifyCodexJsonEvent({
    type: 'item.completed',
    item: { type: 'error', message: 'Model metadata for `tierflow` not found' },
  }).kind === 'ignore',
  'soft error ignored'
);
const sessionEmit = classifyCodexJsonEvent({ type: 'thread.started', thread_id: '01abc-thread' });
assert(sessionEmit.kind === 'session' && sessionEmit.id === '01abc-thread', 'thread.started');
assert(
  classifyCodexJsonEvent({ type: 'item.completed', item: { type: 'reasoning', summary: '分析依赖' } }).kind === 'thinking',
  'reasoning'
);
assert(
  (classifyCodexJsonEvent({
    type: 'item.started',
    item: { id: 'call-1', type: 'command_execution', command: 'git status -s' },
  }) as any).status === 'running',
  'tool start'
);

const texts: string[] = [];
new JsonLineChatExtractor().push(
  `ERROR boom\n{"type":"thread.started","thread_id":"x"}\n{"type":"item.completed","item":{"type":"agent_message","text":"你好。说任务。"}}\n`,
  (e) => {
    if (e.kind === 'text') texts.push(e.text);
  }
);
assert(texts.join('') === '你好。说任务。', 'json extractor');

const tx = new CodexTranscriptExtractor();
const out =
  tx.push(`OpenAI Codex v0.145.0
--------
user
你好
User said 你好. Need respond terse.
codex
你好。说任务。
tokens used
8,371
`) + tx.flush();
assert(out.includes('你好。说任务。') && !out.includes('OpenAI Codex') && !out.includes('tokens used'), 'transcript');

console.log(`\nResult: ${passed} passed, ${failed} failed`);
process.exit(failed > 0 ? 1 : 0);
