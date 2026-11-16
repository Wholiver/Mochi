import {
  isPathMatching,
  detectAgentSessions,
  isInternalHelperPrompt,
  isInternalHelperSessionMessages,
} from '../src/session/agentSessionHarvester.js';
import { TITLE_GEN_PROMPT_PREFIX } from '../src/session/sessionTitle.js';

let passed = 0;
let failed = 0;

function check(label: string, cond: boolean) {
  if (cond) {
    console.log(`  ✓ ${label}`);
    passed++;
  } else {
    console.error(`  ✗ ${label}`);
    failed++;
  }
}

async function run() {
  console.log('Agent session harvester');

  check('empty target matches all', isPathMatching('/Users/test/dir', undefined));
  check('exact path match', isPathMatching('/Users/test/dir', '/Users/test/dir'));
  check('subdirectory match', isPathMatching('/Users/test/dir/sub', '/Users/test/dir'));
  check('parent directory match', isPathMatching('/Users/test/dir', '/Users/test/dir/sub'));
  check('different path rejected', !isPathMatching('/Users/test/other', '/Users/test/dir'));

  check(
    'detects title-gen prompt',
    isInternalHelperPrompt(`${TITLE_GEN_PROMPT_PREFIX} in the same language as the user.`)
  );
  check('ignores normal prompt', !isInternalHelperPrompt('Fix the sidebar layout bug'));
  check(
    'detects title-gen messages',
    isInternalHelperSessionMessages([
      { role: 'user', content: `${TITLE_GEN_PROMPT_PREFIX}...\n\nUser: hello` },
      { role: 'assistant', content: 'Greeting' },
    ])
  );

  const sessions = await detectAgentSessions({ limit: 10 });
  check('detectAgentSessions returns array', Array.isArray(sessions));
  check(
    'no harvested title-gen sessions',
    sessions.every((s) => !isInternalHelperSessionMessages(s.messages))
  );
  if (sessions[0]) {
    const s = sessions[0];
    check(
      'first session shape',
      Boolean(s.providerId && s.providerSessionId && s.title?.trim() && s.cwd && s.createdAt > 0)
    );
  }

  console.log(`\nResult: ${passed} passed, ${failed} failed`);
  if (failed > 0) process.exit(1);
}

run().catch((e) => {
  console.error(e);
  process.exit(1);
});
