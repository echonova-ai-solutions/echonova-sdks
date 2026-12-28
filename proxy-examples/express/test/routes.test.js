// The allow-list matches the public API spec, and path matching can't be steered elsewhere.

import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

import {
  APP_VARIABLES,
  JOB_CREATING_ROUTES,
  REST_ROUTES,
  SESSION_LIST_ROUTE,
  SESSION_START_ROUTE,
  STREAM_ROUTES,
  agentIdOf,
  createdJobId,
  jobIdOf,
  matchRest,
  productOf,
  sessionIdOf,
  sessionJobId,
  sessionList,
  sessionStartBody,
} from '../src/routes.js';
import { StreamTokenLedger, mintStreamToken, verifyStreamToken } from '../src/tokens.js';

const SPEC = fileURLToPath(new URL('../../../spec/', import.meta.url));
const skip = existsSync(`${SPEC}openapi.json`) ? false : 'run inside the SDK repo (needs spec/)';
const SPEECH_PREFIXES = ['/v1/text-to-speech', '/v1/speech-to-text', '/v1/sound-cleaning'];

/** @param {string} name */
const readSpec = (name) => JSON.parse(readFileSync(`${SPEC}${name}`, 'utf8'));

// Left out on purpose: with one workspace key behind every user, a list would show everyone's jobs.
const JOB_LISTS = ['GET /v1/text-to-speech/jobs', 'GET /v1/speech-to-text/jobs', 'GET /v1/sound-cleaning/jobs'];

const AGENT_SESSIONS = [
  'POST /v1/agents/{agentId}/sessions',
  'GET /v1/agents/{agentId}/sessions',
  'GET /v1/agents/{agentId}/sessions/{sessionId}',
  'POST /v1/agents/{agentId}/sessions/{sessionId}/end',
];

test('the REST allow-list is the speech routes without the job lists, and the agent sessions', { skip }, () => {
  const spec = readSpec('openapi.json');
  const operations = Object.entries(spec.paths).flatMap(([path, item]) =>
    Object.keys(/** @type {object} */ (item))
      .filter((m) => ['get', 'post', 'put', 'patch', 'delete'].includes(m))
      .map((m) => `${m.toUpperCase()} ${path}`),
  );
  const speech = operations.filter((op) => SPEECH_PREFIXES.some((p) => op.split(' ')[1].startsWith(p)));
  for (const op of JOB_LISTS) assert.ok(speech.includes(op), op);
  for (const op of AGENT_SESSIONS) assert.ok(operations.includes(op), op);
  assert.deepEqual(
    new Set(REST_ROUTES.map(([m, p]) => `${m} ${p}`)),
    new Set([...speech.filter((op) => !JOB_LISTS.includes(op)), ...AGENT_SESSIONS]),
  );
  assert.equal(REST_ROUTES.length, 17);
  // Everything else in the spec stays server-side only: widget tickets, which your backend mints for
  // a visitor, and the agent-management API, which only your backend uses.
  const MANAGEMENT = ['/v1/agents', '/v1/agent-voices', '/v1/tools', '/v1/secrets', '/v1/auth-connections', '/v1/llm/'];
  // Not in the SDKs yet, so not forwarded either.
  MANAGEMENT.push('/v1/subscription', '/v1/dialect-classification');
  const TICKETS = 'POST /v1/widgets/{publicId}/tickets';
  const others = operations.filter((op) => !speech.includes(op) && !AGENT_SESSIONS.includes(op));
  assert.ok(others.includes(TICKETS));
  assert.deepEqual(
    others.filter((op) => op !== TICKETS && !MANAGEMENT.some((p) => op.split(' ')[1].startsWith(p))),
    [],
  );
});

test('agent session routes name their agent and session', () => {
  const start = '/v1/agents/{agentId}/sessions';
  const end = '/v1/agents/{agentId}/sessions/{sessionId}/end';
  assert.equal(SESSION_START_ROUTE, `POST ${start}`);
  assert.equal(matchRest('POST', '/v1/agents/agt_1/sessions').template, start);
  assert.equal(matchRest('POST', '/v1/agents/agt_1/sessions/ses_1/end').template, end);
  assert.equal(agentIdOf(start, '/v1/agents/agt_1/sessions'), 'agt_1');
  assert.equal(sessionIdOf(start, '/v1/agents/agt_1/sessions'), null);
  assert.equal(sessionIdOf(end, '/v1/agents/agt_1/sessions/ses_1/end'), 'ses_1');
  assert.equal(agentIdOf('/v1/text-to-speech/sync', '/v1/text-to-speech/sync'), null);
  // Other agent routes (the agent-management API) are not forwarded.
  assert.deepEqual(matchRest('GET', '/v1/agents/agt_1').allowed, []);
  assert.deepEqual(matchRest('PUT', '/v1/agents/agt_1/sessions').allowed, ['POST', 'GET']);
  assert.equal(`GET ${matchRest('GET', '/v1/agents/agt_1/sessions').template}`, SESSION_LIST_ROUTE);
  assert.equal(agentIdOf(start, '/v1/agents/agt_1/sessions'), 'agt_1');
  assert.deepEqual(matchRest('POST', '/v1/agents/..%2Fx/sessions').allowed, []);
});

test('the start body may hold only the fields apps may set', () => {
  /** @param {string} text */
  const start = (text) => {
    const result = sessionStartBody(Buffer.from(text));
    return 'error' in result ? result.error : JSON.parse(String(result.body));
  };
  const allowed = {
    channel: 'voice',
    language: 'ar',
    variables: {},
    first_message: { type: 'none' },
    idle_timeout_seconds: 60,
    max_pause_seconds: 0,
    client_tools: [{ name: 'show', description: 'Shows it' }],
  };
  assert.deepEqual(start(JSON.stringify(allowed)), allowed);
  assert.deepEqual(start(''), {});
  assert.equal(start('{"draft_workflow":true}'), "draft_workflow can't be set from the app");
  assert.equal(start('{"variables":{"secret__key":"x"}}'), "variables.secret__key can't be set from the app");
  // A variable may say who the user is: the app sets none unless APP_VARIABLES lists it.
  assert.equal(start('{"variables":{"user_id":"someone-else"}}'), "variables.user_id can't be set from the app");
  // The API fills placeholders with the agent's own values, and the app sees the result.
  const peek = "{{ }} placeholders can't be set from the app";
  assert.equal(start('{"first_message":{"type":"text","text":"Hi {{ plan }}"}}'), peek);
  assert.equal(start('{"first_message":{"type":"text","text":"Hi \\u007b{plan}}"}}'), peek);
  assert.equal(start('{"client_tools":[{"name":"a","parameters":[{"name":"b","value":"{{plan}}"}]}]}'), peek);
  assert.equal(start('{"first_message":{"type":"text","text":"Hi {{ plan | default: \\"you\\" }}"}}'), peek);
  assert.deepEqual(start('{"first_message":{"type":"text","text":"Hi {you}"}}').first_message.text, 'Hi {you}');
  for (const bad of ['[1]', 'null', '{']) assert.equal(start(bad), 'The request body must be a JSON object');
  assert.deepEqual(start('{"variables":null}'), { variables: null }); // the API says what is wrong with it
});

test('an app may use a listed variable in {{ }}, in its plain form only', () => {
  const listed = /** @type {Set<string>} */ (APP_VARIABLES);
  /** @param {string} text */
  const start = (text) =>
    'body' in sessionStartBody(Buffer.from(JSON.stringify({ first_message: { type: 'text', text } })));
  listed.add('name');
  try {
    assert.equal(start('Hi {{ name }} and {{name}}'), true);
    // A default is filled in as it is, so it could complete another placeholder.
    assert.equal(start('Hi {{ name | default: "{" }}{ plan }}'), false);
    assert.equal(start('Hi {{ name | default: "{\\{ plan }}" }}'), false);
    assert.equal(start('Hi {{{ name }}'), false);
    assert.equal(start('Hi {{ name }} on {{ plan }}'), false);
  } finally {
    listed.delete('name');
  }
});

test('the stream allow-list matches the asyncapi channels and their query', { skip }, () => {
  const spec = readSpec('asyncapi.json');
  const channels = new Map(Object.values(spec.channels).map((c) => [c.address, c]));
  assert.deepEqual(new Set(Object.keys(STREAM_ROUTES)), new Set(channels.keys()));
  for (const [address, params] of Object.entries(STREAM_ROUTES)) {
    const query = channels.get(address)?.bindings?.ws?.query?.properties ?? {};
    assert.deepEqual(new Set(params), new Set(Object.keys(query)));
  }
});

test('routes match their templates', () => {
  assert.equal(matchRest('POST', '/v1/text-to-speech/sync').template, '/v1/text-to-speech/sync');
  assert.equal(
    matchRest('GET', '/v1/speech-to-text/jobs/65a1b2c3d4e5f60718293a4b/export').template,
    '/v1/speech-to-text/jobs/{jobId}/export',
  );
  assert.equal(matchRest('DELETE', '/v1/sound-cleaning/jobs/abc').template, '/v1/sound-cleaning/jobs/{jobId}');
});

test('unknown or crafted paths do not match', () => {
  for (const path of [
    '/v1/widgets/w1/tickets',
    '/v1/text-to-speech/jobs/..%2F..%2Fwidgets%2Fw1%2Ftickets',
    '/v1/text-to-speech/jobs/%2e%2e',
    '/v1/text-to-speech/jobs/a/b',
    '/v1/text-to-speech/sync/',
    '/v1//text-to-speech/sync',
    '/v2/text-to-speech/sync',
    `/v1/text-to-speech/jobs/${'a'.repeat(129)}`,
  ]) {
    assert.deepEqual(matchRest('GET', path).allowed, [], path);
    assert.deepEqual(matchRest('POST', path).allowed, [], path);
  }
});

test('a wrong method reports the allowed ones', () => {
  const result = matchRest('PUT', '/v1/text-to-speech/jobs/abc');
  assert.equal(result.template, null);
  assert.deepEqual(result.allowed, ['GET', 'DELETE']);
});

test('stream tokens round-trip, and match the FastAPI proxy vector', () => {
  const secret = Buffer.from('vector-secret');
  const token = mintStreamToken('user-42', secret, 60, 1_700_000_000, Buffer.alloc(16, 7));
  assert.equal(token, 'dXNlci00Mg.1700000060.BwcHBwcHBwcHBwcHBwcHBw.Wlg781opyFEiH1sS1tJOjeJ0ppz3EQtZNQJLUDb82jo');
  assert.equal(verifyStreamToken(token, secret, 1_700_000_059), 'user-42');
  // The old three-part format (no nonce) is refused: such a token could be used more than once.
  assert.equal(verifyStreamToken('dXNlci00Mg.1700000060.Ezl3zLWTzcJfGhuqAcZyIvWhytL4KhcAwd-1sBKasUg', secret, 0), null);
  // The ledger hands out the user once; a second use of the same token is refused.
  const ledger = new StreamTokenLedger();
  assert.equal(ledger.redeem(token, secret, 1_700_000_001), 'user-42');
  assert.equal(ledger.redeem(token, secret, 1_700_000_001), null);
  assert.equal(verifyStreamToken(token, secret, 1_700_000_060), null); // expired
  assert.equal(verifyStreamToken(token, Buffer.from('other-secret'), 1_700_000_000), null); // forged
  assert.equal(verifyStreamToken(token.replace('dXNlci00Mg', 'dXNlci00Mw'), secret, 0), null);
  assert.equal(verifyStreamToken('garbage', secret), null);
});

test('the job lists are not routes', () => {
  for (const path of ['/v1/text-to-speech/jobs', '/v1/speech-to-text/jobs', '/v1/sound-cleaning/jobs']) {
    assert.deepEqual(matchRest('GET', path).allowed, [], path);
  }
});

test('every job-creating route is an allowed POST', () => {
  const allowed = new Set(REST_ROUTES.map(([m, p]) => `${m} ${p}`));
  for (const route of JOB_CREATING_ROUTES) assert.ok(allowed.has(route) && route.startsWith('POST '), route);
});

test('job ids are read from routes, answers and stream messages', () => {
  assert.equal(productOf('/v1/speech-to-text/jobs/abc/export'), 'speech-to-text');
  assert.equal(jobIdOf('/v1/speech-to-text/jobs/{jobId}/export', '/v1/speech-to-text/jobs/abc/export'), 'abc');
  assert.equal(jobIdOf('/v1/text-to-speech/voices', '/v1/text-to-speech/voices'), null);
  const answer = (/** @type {unknown} */ data) => Buffer.from(JSON.stringify({ data, success: true }));
  assert.equal(createdJobId(answer({ jobId: 'job-1', status: 'processing' })), 'job-1');
  assert.equal(createdJobId(answer({ id: 'clean-1', status: 'completed' })), 'clean-1');
  assert.equal(createdJobId(answer({ jobId: '../widgets' })), null);
  assert.equal(createdJobId(answer(null)), null);
  assert.equal(createdJobId(Buffer.from('not json')), null);
  const message = (/** @type {object} */ m) => Buffer.from(JSON.stringify(m));
  assert.equal(sessionJobId(message({ type: 'session.started', jobId: 'stt-1' })), 'stt-1');
  assert.equal(sessionJobId(message({ type: 'session.saved', jobId: 'stt-1', status: 'saved' })), 'stt-1');
  assert.equal(sessionJobId(message({ type: 'transcript.final', jobId: 'stt-1', text: 'session.' })), null);
  assert.equal(sessionJobId(message({ type: 'session.started' })), null);
});

test('a session list is read only in the shape the API answers', () => {
  const answer = { data: [{ id: 'ses_1' }], success: true, statusCode: 200, errorMessage: null };
  assert.deepEqual(sessionList(Buffer.from(JSON.stringify(answer))), { answer, sessions: [{ id: 'ses_1' }] });
  for (const body of ['', 'not json', '[]', '{"data":null}', '{"data":{"id":"ses_1"}}', '"ses_1"']) {
    assert.equal(sessionList(Buffer.from(body)), null, body);
  }
});
