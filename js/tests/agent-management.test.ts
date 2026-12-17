// Agent management: agent IDs or objects, path escaping, the lost-reply rule for PATCH, which
// operations send an Idempotency-Key, and the behaviour the request tables can't show.
import { inspect } from 'node:util';
import { describe, expect, it } from 'vitest';
import { OPS } from '../src/core/operations.js';
import * as errors from '../src/errors.js';
import {
  Page,
  type Agent,
  type AgentWidgetSettings,
  type APIResult,
  type AuthConnection,
  type GreetingPreset,
  type LlmModel,
  type Secret,
  type Workflow,
} from '../src/index.js';
import { caught, fail, makeClient, ok, reset, type Captured, type Handler } from './rest-support.js';

const AGENT_ID = 'agt_0000000000000000000000a1';
const IN_PROGRESS = 'A request with this Idempotency-Key is still running.';
const CREATE = { name: 'Sales', systemPrompt: 'Be brief.', voices: [{ voiceId: 'v1', language: 'ar' }], llmModel: 'm1' };

const ARRAY_ROUTES = ['/sessions', '/transcript', '/test-runs', '/knowledge'];
/** Routes that answer with the whole list, after every change too. */
const LIST_ROUTES = ['/client-tools', '/greeting-presets', '/variable-usage'];

function anyResponse(request: Captured): Response {
  if (request.method === 'GET' && ARRAY_ROUTES.some((end) => request.url.pathname.endsWith(end))) return ok([]);
  if (LIST_ROUTES.some((part) => request.url.pathname.includes(part))) return ok([]);
  return ok({ id: 'agt_1', items: [], total: 0, agents: [], overview: {}, token: 't', status: 'active', url: 'u' });
}

function sequence(...replies: Array<Response | Error>): Handler {
  return () => replies.shift() ?? fail(500, 'no reply left');
}

const bodyOf = (request: Captured): unknown => JSON.parse(String(request.init.body));

// --- cross-cutting: ids, escaping, retries, idempotency keys -------------------------------------

type AgentCall = (client: any, agent: unknown) => PromiseLike<unknown>;

/** Every management method that takes an agent. Each later slice adds its methods to this list. */
const AGENT_METHODS: Array<[string, AgentCall]> = [
  ['agents.get', (c, a) => c.agents.get(a)],
  ['agents.update', (c, a) => c.agents.update(a, { name: 'Sales' })],
  ['agents.duplicate', (c, a) => c.agents.duplicate(a, {}, { idempotencyKey: 'dup-1' })],
  ['agents.archive', (c, a) => c.agents.archive(a)],
  ['agents.restore', (c, a) => c.agents.restore(a)],
  ['agents.compare', (c, a) => c.agents.compare([a, 'agt_2'])],
  ['agents.sessions.start', (c, a) => c.agents.sessions.start(a, {}, { idempotencyKey: 'start-1' })],
  ['agents.sessions.list', (c, a) => c.agents.sessions.list(a)],
  ['agents.sessions.get', (c, a) => c.agents.sessions.get(a, 'ses_1')],
  ['agents.sessions.end', (c, a) => c.agents.sessions.end(a, 'ses_1')],
  ['agents.conversations.list', (c, a) => c.agents.conversations.list(a)],
  ['agents.conversations.get', (c, a) => c.agents.conversations.get(a, 'ses_1')],
  ['agents.conversations.transcript', (c, a) => c.agents.conversations.transcript(a, 'ses_1')],
  ['agents.conversations.recording', (c, a) => c.agents.conversations.recording(a, 'ses_1')],
  ['agents.testRuns.list', (c, a) => c.agents.testRuns.list(a)],
  ['agents.testRuns.get', (c, a) => c.agents.testRuns.get(a, 'run_1')],
  ['agents.knowledge.list', (c, a) => c.agents.knowledge.list(a)],
  ['agents.knowledge.addText', (c, a) => c.agents.knowledge.addText(a, { name: 'Prices', content: 'Plan A' })],
  ['agents.knowledge.addWeb', (c, a) => c.agents.knowledge.addWeb(a, { url: 'https://example.com/docs' })],
  ['agents.knowledge.setRag', (c, a) => c.agents.knowledge.setRag(a, { enabled: true })],
  ['agents.tools.list', (c, a) => c.agents.tools.list(a)],
  ['agents.tools.attach', (c, a) => c.agents.tools.attach(a, ['tl_1'])],
  ['agents.tools.detach', (c, a) => c.agents.tools.detach(a, ['tl_1'])],
  ['agents.tools.setAssignments', (c, a) => c.agents.tools.setAssignments(a, 'tl_1', [])],
  ['agents.workflow.get', (c, a) => c.agents.workflow.get(a)],
  ['agents.workflow.saveDraft', (c, a) => c.agents.workflow.saveDraft(a, { workflow: {} }, { revision: 2 })],
  ['agents.workflow.publish', (c, a) => c.agents.workflow.publish(a, { revision: 2 })],
  ['agents.workflow.discard', (c, a) => c.agents.workflow.discard(a)],
  ['agents.workflow.remove', (c, a) => c.agents.workflow.remove(a)],
  ['agents.clientTools.list', (c, a) => c.agents.clientTools.list(a)],
  [
    'agents.clientTools.create',
    (c, a) => c.agents.clientTools.create(a, { name: 'open_cart', description: 'Opens it', parameters: [] }),
  ],
  ['agents.clientTools.update', (c, a) => c.agents.clientTools.update(a, 'open_cart', { description: 'x' })],
  ['agents.clientTools.remove', (c, a) => c.agents.clientTools.remove(a, 'open_cart')],
  ['agents.greetingPresets.list', (c, a) => c.agents.greetingPresets.list(a)],
  ['agents.greetingPresets.put', (c, a) => c.agents.greetingPresets.put(a, 'vip', { texts: { en: 'Hi' } })],
  ['agents.greetingPresets.remove', (c, a) => c.agents.greetingPresets.remove(a, 'vip')],
  ['agents.variables.usage', (c, a) => c.agents.variables.usage(a)],
  ['agents.variables.rename', (c, a) => c.agents.variables.rename(a, 'customer_name', { to: 'caller_name' })],
  ['agents.widget.get', (c, a) => c.agents.widget.get(a)],
];

describe('agent objects are accepted wherever an id is', () => {
  it.each(AGENT_METHODS)('%s', async (_name, call) => {
    const byId = makeClient(anyResponse);
    const byObject = makeClient(anyResponse);
    await call(byId.client, 'agt_1');
    await call(byObject.client, { id: 'agt_1', name: 'Sales' });
    expect(byId.requests).toHaveLength(1);
    const [a, b] = [byId.requests[0]!, byObject.requests[0]!];
    expect(b.method).toBe(a.method);
    expect(b.url.href).toBe(a.url.href);
    expect(b.init.body).toEqual(a.init.body);
  });

  it.each([[''], ['   '], [null], [42], [{}], [{ id: '' }]])('refuses %j before sending anything', async (agent) => {
    const { client, requests } = makeClient(anyResponse);
    await expect(client.agents.get(agent as never)).rejects.toThrow(errors.UsageError);
    await expect(client.agents.update(agent as never, { name: 'x' })).rejects.toThrow('expected an agent ID or an agent object');
    await expect(client.agents.archive(agent as never)).rejects.toThrow(errors.UsageError);
    expect(requests).toEqual([]);
  });
});

describe('management path parameters', () => {
  it('are escaped', async () => {
    const { client, requests } = makeClient(anyResponse);
    await client.agents.get('../x');
    await client.agents.update(' a/b c ', { name: 'Sales' });
    expect(requests.map((r) => r.url.pathname)).toEqual(['/v1/agents/..%2Fx', '/v1/agents/a%2Fb%20c']);
  });
});

describe('agents.update after a lost reply', () => {
  it('is not retried, and may have executed', async () => {
    const { client, requests } = makeClient(() => reset());
    const error = await caught(client.agents.update('agt_1', { name: 'Sales' }));
    expect(error).toBeInstanceOf(errors.APIConnectionError);
    expect(requests.map((r) => [r.method, r.url.pathname])).toEqual([['PATCH', '/v1/agents/agt_1']]);
    expect(error.mayHaveExecuted).toBeTruthy();
    expect(error.message).toContain('The change may have been applied: read it back before sending it again.');
    expect(error.message).not.toContain('charged');
  });

  it('a POST without a key keeps its own wording', async () => {
    const { client } = makeClient(() => reset());
    const error = await caught(client.agents.archive('agt_1'));
    expect(error.mayHaveExecuted).toBe(true);
    expect(error.message).toContain('It may have run and been charged');
  });
});

describe('the Idempotency-Key', () => {
  it('only the four creates send one', () => {
    const expected = ['agents.create', 'agents.duplicate', 'tools.createOpenApi', 'tools.createWebhook'];
    const names = Object.values(OPS).map((o) => o.name);
    expect(names).toEqual(expect.arrayContaining(expected));
    const management = Object.values(OPS).filter(
      // sessions predate management and keep their own key
      (o) => ['agents', 'tools', 'secrets', 'authConnections'].includes(o.name.split('.')[0]!) && !o.name.startsWith('agents.sessions.'),
    );
    expect(management.filter((o) => 'idempotencyKey' in o && o.idempotencyKey).map((o) => o.name).sort()).toEqual(expected);
  });

  it.each([
    ['agents.create', (c: any, o?: object) => c.agents.create(CREATE, o)],
    ['agents.duplicate', (c: any, o?: object) => c.agents.duplicate(AGENT_ID, {}, o)],
  ])('%s sends a new key per call, takes the caller key, and waits out an in-progress 409', async (_name, call) => {
    const random = makeClient(() => ok({ id: AGENT_ID }));
    await call(random.client);
    await call(random.client);
    const keys = random.requests.map((r) => r.headers.get('idempotency-key'));
    expect(keys[0]).toBeTruthy();
    expect(keys[1]).toBeTruthy();
    expect(keys[0]).not.toBe(keys[1]);

    const busy = makeClient(sequence(fail(409, IN_PROGRESS), reset(), ok({ id: AGENT_ID })));
    const agent = await call(busy.client, { idempotencyKey: 'create-1' });
    expect(agent.id).toBe(AGENT_ID);
    expect(busy.requests.map((r) => r.headers.get('idempotency-key'))).toEqual(['create-1', 'create-1', 'create-1']);
    expect(busy.time.sleeps[0]).toBe(5000);
  });

  it.each([
    ['agents.update', (c: any) => c.agents.update(AGENT_ID, { name: 'x' })],
    ['agents.archive', (c: any) => c.agents.archive(AGENT_ID)],
    ['agents.get', (c: any) => c.agents.get(AGENT_ID)],
  ])('%s sends none', async (_name, call) => {
    const { client, requests } = makeClient(() => ok({ id: AGENT_ID }));
    await call(client);
    expect(requests[0]!.headers.has('idempotency-key')).toBe(false);
  });
});

// --- request bodies -------------------------------------------------------------------------------

describe('request bodies', () => {
  it('a null inside nested settings is sent as JSON null; top-level fields left out are not sent', async () => {
    const { client, requests } = makeClient(() => ok({ id: AGENT_ID }));
    await client.agents.update(AGENT_ID, {
      settings: { limits: { concurrencyLimit: null, dailyLimit: 100 } },
      variables: [{ name: 'tier', kind: 'state', type: 'string', default: undefined }],
      description: undefined,
    });
    expect(String(requests[0]!.init.body)).toBe(
      '{"variables":[{"name":"tier","kind":"state","type":"string"}],"settings":{"limits":{"concurrencyLimit":null,"dailyLimit":100}}}',
    );
  });

  it('update with nothing set sends an empty object', async () => {
    const { client, requests } = makeClient(() => ok({ id: AGENT_ID }));
    await client.agents.update(AGENT_ID, {});
    expect(bodyOf(requests[0]!)).toEqual({});
  });

  it('duplicate without a name sends an empty body: the copy is named after the original', async () => {
    const { client, requests } = makeClient(() => ok({ id: AGENT_ID }));
    await client.agents.duplicate(AGENT_ID);
    await client.agents.duplicate(AGENT_ID, { name: 'Support (Arabic)' });
    expect(requests.map(bodyOf)).toEqual([{}, { name: 'Support (Arabic)' }]);
  });
});

// --- compare ------------------------------------------------------------------------------------

describe('agents.compare', () => {
  it('sends the ids comma-separated and takes agents', async () => {
    const { client, requests } = makeClient(() => ok({ agents: [], overview: {} }));
    await client.agents.compare(['agt_a', { id: 'agt_b' }]);
    expect(requests[0]!.url.searchParams.get('ids')).toBe('agt_a,agt_b');
  });

  it('refuses a bare string', async () => {
    const { client, requests } = makeClient(() => ok({ agents: [], overview: {} }));
    await expect(client.agents.compare('agt_a,agt_b' as never)).rejects.toThrow(/list/);
    expect(requests).toEqual([]);
  });

  it('keeps the overview keyed by agent id', async () => {
    const overview = { agt_a: { voiceCalls: 12, resolvedPct: null, replyP50Ms: 820 } };
    const { client } = makeClient(() => ok({ agents: [{ id: 'agt_a', name: 'Sales' }], overview }, {}, 'req-c'));
    const comparison = await client.agents.compare(['agt_a', 'agt_b']);
    expect(comparison.agents[0]!.name).toBe('Sales');
    expect(comparison.overview['agt_a']!.voiceCalls).toBe(12);
    expect(comparison.overview['agt_a']!.resolvedPct).toBeNull();
    expect(comparison.requestId).toBe('req-c');
  });
});

// --- list paging ----------------------------------------------------------------------------------

describe('agents.list', () => {
  it('pages keep status and q', async () => {
    const { client, requests } = makeClient((request) => {
      const offset = Number(request.url.searchParams.get('offset') ?? '0');
      const items = Array.from({ length: offset === 0 ? 2 : 1 }, (_, n) => ({ id: `agt_${offset + n}`, name: 'Sales' }));
      return ok({ items, total: 3 });
    });
    const page = await client.agents.list({ limit: 2, status: 'archived', q: 'sales' });
    expect(page).toBeInstanceOf(Page);
    const ids: string[] = [];
    for await (const agent of page) ids.push(agent.id);
    expect(ids).toEqual(['agt_0', 'agt_1', 'agt_2']);
    expect(requests.map((r) => Object.fromEntries(r.url.searchParams))).toEqual([
      { limit: '2', status: 'archived', q: 'sales' },
      { offset: '2', limit: '2', status: 'archived', q: 'sales' },
    ]);
  });

  it('keeps unknown fields and open enum values', async () => {
    const { client } = makeClient(() => ok({ items: [{ id: 'agt_1', status: 'paused', newField: 1 }], total: 1 }));
    const page = await client.agents.list();
    expect(page.items[0]!.status).toBe('paused');
    expect((page.items[0] as unknown as Record<string, unknown>)['newField']).toBe(1);
  });

  it('an agent without an id is a protocol error', async () => {
    const { client } = makeClient(() => ok({ name: 'Sales' }));
    await expect(client.agents.get(AGENT_ID)).rejects.toBeInstanceOf(errors.ProtocolError);
  });
});

// --- conversations and test runs -------------------------------------------------------------------

describe('agents.conversations.transcript', () => {
  it('passes limit and before through', async () => {
    const { client, requests } = makeClient(() => ok([{ id: 'msg_8', text: 'Hi' }]));
    const messages = await client.agents.conversations.transcript(AGENT_ID, 'ses_1', { limit: 50, before: '2026-11-02T10:00:00.000Z' });
    expect(Object.fromEntries(requests[0]!.url.searchParams)).toEqual({ limit: '50', before: '2026-11-02T10:00:00.000Z' });
    expect(requests[0]!.url.pathname).toBe(`/v1/agents/${AGENT_ID}/conversations/ses_1/transcript`);
    expect(Array.isArray(messages)).toBe(true);
    expect(messages[0]!.text).toBe('Hi');
  });

  it('sends a Date as its ISO 8601 UTC text, and refuses an invalid Date before sending', async () => {
    const { client, requests } = makeClient(() => ok([]));
    await client.agents.conversations.transcript(AGENT_ID, 'ses_1', { before: new Date('2026-11-02T10:00:00+04:00') });
    expect(Object.fromEntries(requests[0]!.url.searchParams)).toEqual({ before: '2026-11-02T06:00:00.000Z' });
    await expect(client.agents.conversations.transcript(AGENT_ID, 'ses_1', { before: new Date('nope') })).rejects.toThrow(
      errors.UsageError,
    );
    expect(requests).toHaveLength(1);
  });

  it('sends no query when none is set', async () => {
    const { client, requests } = makeClient(() => ok([]));
    await client.agents.conversations.transcript(AGENT_ID, 'ses_1');
    expect(requests[0]!.url.search).toBe('');
  });

  it('a result that is not a list is a protocol error', async () => {
    const { client } = makeClient(() => ok({ id: 'msg_1' }));
    await expect(client.agents.conversations.transcript(AGENT_ID, 'ses_1')).rejects.toBeInstanceOf(errors.ProtocolError);
  });
});

describe('agents.conversations.recording', () => {
  it('keeps the link out of console.log, but in the object and its JSON', async () => {
    const body = { url: 'https://storage.example.com/r.wav?sig=do-not-print', expiresAt: '2026-11-02T10:15:00Z' };
    const { client } = makeClient(() => ok(body));
    const link = await client.agents.conversations.recording(AGENT_ID, 'ses_1');
    expect(link.url.endsWith('sig=do-not-print')).toBe(true);
    expect(inspect(link)).not.toContain('do-not-print');
    expect(inspect(link)).toContain('[secret]');
    expect(JSON.parse(JSON.stringify(link)).url).toBe(body.url);
    expect(OPS.agentConversationsRecording.sensitive).toBe(true);
  });

  it('never copies the link into an error', async () => {
    const { client } = makeClient(() => ok({ expiresAt: '2026-11-02T10:15:00Z', note: 'sig=do-not-print' }));
    const error = await caught(client.agents.conversations.recording(AGENT_ID, 'ses_1'));
    expect(error).toBeInstanceOf(errors.ProtocolError);
    expect(error.rawBody).toBeNull();
    expect(inspect(error, { depth: 5 })).not.toContain('do-not-print');
  });
});

describe('session and test run ids', () => {
  it('are escaped, and an empty one is refused before sending', async () => {
    const { client, requests } = makeClient(anyResponse);
    await client.agents.conversations.get(AGENT_ID, ' a/b ');
    await client.agents.testRuns.get(AGENT_ID, '../x');
    expect(requests.map((r) => r.url.pathname)).toEqual([
      `/v1/agents/${AGENT_ID}/conversations/a%2Fb`,
      `/v1/agents/${AGENT_ID}/test-runs/..%2Fx`,
    ]);
    await expect(client.agents.conversations.transcript(AGENT_ID, '  ')).rejects.toThrow(errors.UsageError);
    await expect(client.agents.testRuns.get(AGENT_ID, '')).rejects.toThrow(errors.UsageError);
    expect(requests).toHaveLength(2);
  });
});

describe('agents.conversations.list', () => {
  it('continues through the next pages', async () => {
    const { client, requests } = makeClient((request) => {
      const offset = Number(request.url.searchParams.get('offset') ?? '0');
      return ok({ items: Array.from({ length: offset === 0 ? 2 : 1 }, (_, n) => ({ id: `c_${offset + n}` })), total: 3 });
    });
    const page = await client.agents.conversations.list({ id: AGENT_ID }, { limit: 2 });
    expect(page).toBeInstanceOf(Page);
    const ids: string[] = [];
    for await (const conversation of page) ids.push(conversation.id);
    expect(ids).toEqual(['c_0', 'c_1', 'c_2']);
    expect(requests.map((r) => [r.url.pathname, Object.fromEntries(r.url.searchParams)])).toEqual([
      [`/v1/agents/${AGENT_ID}/conversations`, { limit: '2' }],
      [`/v1/agents/${AGENT_ID}/conversations`, { offset: '2', limit: '2' }],
    ]);
  });
});

describe('agents.testRuns', () => {
  it('list is a plain list, and get parses the messages', async () => {
    const { client, requests } = makeClient((request) =>
      request.url.pathname.endsWith('/test-runs')
        ? ok([{ id: 'run_1', kind: 'chat', status: 'passed' }])
        : ok({ id: 'run_1', kind: 'chat', status: 'passed', turns: 2, messages: [{ id: 'm1', text: 'Hi' }] }),
    );
    const runs = await client.agents.testRuns.list(AGENT_ID, { limit: 5 });
    expect(runs.map((r) => r.status)).toEqual(['passed']);
    expect(Object.fromEntries(requests[0]!.url.searchParams)).toEqual({ limit: '5' });
    const run = await client.agents.testRuns.get(AGENT_ID, 'run_1');
    expect(run.status).toBe('passed');
    expect(run.messages[0]!.text).toBe('Hi');
  });
});

// --- knowledge, tools, secrets and auth connections ------------------------------------------------

type HasKey<T, K extends string> = K extends keyof T ? true : false;

describe('secrets and auth connections', () => {
  it('list models no value field: the API never returns a secret value or a credential', async () => {
    const items = [{ id: 'sec_1', name: 'Orders API key', createdAt: '2026-11-01T10:00:00.000Z' }];
    const { client, requests } = makeClient(() => ok({ items, total: 1 }));
    const page = await client.secrets.list({ limit: 1 });
    expect(page).toBeInstanceOf(Page);
    expect(requests[0]!.url.pathname).toBe('/v1/secrets');
    const [secret] = page.items;
    expect([secret!.id, secret!.name, secret!.createdAt]).toEqual(['sec_1', 'Orders API key', '2026-11-01T10:00:00.000Z']);
    // Compile-time: neither model has a field for a value or a credential.
    const noValue: [HasKey<Secret, 'value'>, HasKey<AuthConnection, 'value'>, HasKey<AuthConnection, 'credentials'>] = [false, false, false];
    expect(noValue).toEqual([false, false, false]);
  });
});

describe('agents.tools attach and detach', () => {
  it('send only the tool ids, with no Idempotency-Key, and refuse a bare string', async () => {
    const { client, requests } = makeClient(() => ok({ system: [], attached: [] }));
    await client.agents.tools.attach(AGENT_ID, ['tl_1', 'tl_2']);
    await client.agents.tools.detach(AGENT_ID, ['tl_3']);
    expect(requests.map((r) => [r.method, r.url.pathname])).toEqual([
      ['POST', `/v1/agents/${AGENT_ID}/tools/attach`],
      ['POST', `/v1/agents/${AGENT_ID}/tools/detach`],
    ]);
    expect(requests.map(bodyOf)).toEqual([{ toolIds: ['tl_1', 'tl_2'] }, { toolIds: ['tl_3'] }]);
    expect(requests.every((r) => !r.headers.has('idempotency-key'))).toBe(true);
    await expect(client.agents.tools.attach(AGENT_ID, 'tl_1' as never)).rejects.toThrow(/list/);
    await expect(client.agents.tools.detach(AGENT_ID, [42] as never)).rejects.toThrow(errors.UsageError);
    expect(requests).toHaveLength(2);
  });

  it('return the agent tools', async () => {
    const { client } = makeClient(() => ok({ system: [{ key: 'web_search', name: 'Web search', enabled: true }], attached: [] }, {}, 'req-t'));
    const listed = await client.agents.tools.attach(AGENT_ID, ['tl_1']);
    expect(listed.system[0]!.enabled).toBe(true);
    expect(listed.requestId).toBe('req-t');
  });

  it('setAssignments sends the list as given, [] included, with an escaped tool id', async () => {
    const { client, requests } = makeClient(() => ok({ system: [], attached: [] }));
    await client.agents.tools.setAssignments(AGENT_ID, 'a/b', [{ path: 'order.status', variable: 'order_status' }]);
    await client.agents.tools.setAssignments(AGENT_ID, 'tl_1', []);
    expect(requests.map((r) => [r.method, r.url.pathname])).toEqual([
      ['PUT', `/v1/agents/${AGENT_ID}/tools/a%2Fb/assignments`],
      ['PUT', `/v1/agents/${AGENT_ID}/tools/tl_1/assignments`],
    ]);
    expect(requests.map(bodyOf)).toEqual([{ assignments: [{ path: 'order.status', variable: 'order_status' }] }, { assignments: [] }]);
    await expect(client.agents.tools.setAssignments(AGENT_ID, ' ', [])).rejects.toThrow(errors.UsageError);
    expect(requests).toHaveLength(2);
  });
});

describe('agents.knowledge', () => {
  it('setRag sends only what is set, false included', async () => {
    const { client, requests } = makeClient(() => ok({ enabled: false, topK: 4, minSimilarity: 0.3 }));
    const rag = await client.agents.knowledge.setRag(AGENT_ID, { enabled: false, topK: undefined });
    expect(requests[0]!.method).toBe('PATCH');
    expect(String(requests[0]!.init.body)).toBe('{"enabled":false}');
    expect(rag.topK).toBe(4);
  });

  it('list is a plain list; addWeb sends the camelCase fields set', async () => {
    const { client, requests } = makeClient((request) =>
      request.method === 'GET' ? ok([{ id: 'kn_1', name: 'example.com/docs', kind: 'web', status: 'crawling' }]) : ok({ id: 'kn_2' }),
    );
    const items = await client.agents.knowledge.list(AGENT_ID);
    expect(items.map((i) => i.status)).toEqual(['crawling']);
    await client.agents.knowledge.addWeb(AGENT_ID, { url: 'https://example.com/docs', type: 'website', maxUrls: 5 });
    expect(bodyOf(requests[1]!)).toEqual({ url: 'https://example.com/docs', type: 'website', maxUrls: 5 });
  });
});

describe('workspace tools', () => {
  const webhook = { target: { url: 'https://api.example.com/ping', method: 'POST' } } as const;

  it('creates send a fresh key each call, and a given one overrides', async () => {
    const { client, requests } = makeClient(() => ok({ id: 'tl_1', type: 'webhook' }));
    await client.tools.createWebhook({ name: 'Ping', webhook });
    await client.tools.createWebhook({ name: 'Ping', webhook });
    await client.tools.createOpenApi({ name: 'Orders', url: 'https://api.example.com/o.json', baseUrlOverride: 'https://x.io' });
    await client.tools.createWebhook({ name: 'Ping', webhook }, { idempotencyKey: 'my-key-1' });
    const keys = requests.map((r) => r.headers.get('idempotency-key'));
    expect(keys.slice(0, 3).every(Boolean)).toBe(true);
    expect(new Set(keys.slice(0, 3)).size).toBe(3);
    expect(keys[3]).toBe('my-key-1');
  });

  it.each([
    ['tools.createWebhook', (c: any, o?: object) => c.tools.createWebhook({ name: 'Ping', webhook }, o)],
    ['tools.createOpenApi', (c: any, o?: object) => c.tools.createOpenApi({ name: 'O', url: 'https://x.io/o.json', baseUrlOverride: 'https://x.io' }, o)],
  ])('%s waits out an in-progress 409 with the same key', async (_name, call) => {
    const busy = makeClient(sequence(fail(409, IN_PROGRESS), reset(), ok({ id: 'tl_1' })));
    const tool = await call(busy.client, { idempotencyKey: 'tool-1' });
    expect(tool.id).toBe('tl_1');
    expect(busy.requests.map((r) => r.headers.get('idempotency-key'))).toEqual(['tool-1', 'tool-1', 'tool-1']);
  });

  it('the OpenAPI spec is sent as given', async () => {
    const spec = { paths: { '/a/{item_id}': { get: { operationId: 'get_item' } } }, x_meta: { owner_team: null } };
    const { client, requests } = makeClient(() => ok({ apiTitle: 'A', operations: [], warnings: [] }));
    await client.tools.previewOpenApi({ spec, baseUrlOverride: 'https://api.example.com' });
    expect(bodyOf(requests[0]!)).toEqual({ spec, baseUrlOverride: 'https://api.example.com' });
    expect(requests[0]!.headers.has('idempotency-key')).toBe(false);
  });

  it('get escapes the tool id and refuses an empty one', async () => {
    const { client, requests } = makeClient(() => ok({ id: 'tl_1' }));
    await client.tools.get(' a/b ');
    expect(requests[0]!.url.pathname).toBe('/v1/tools/a%2Fb');
    await expect(client.tools.get('')).rejects.toThrow(errors.UsageError);
    await expect(client.tools.get('..')).rejects.toThrow(errors.UsageError);
    expect(requests).toHaveLength(1);
  });

  it.each([
    ['tools', (c: any, p: object) => c.tools.list(p), '/v1/tools'],
    ['secrets', (c: any, p: object) => c.secrets.list(p), '/v1/secrets'],
    ['authConnections', (c: any, p: object) => c.authConnections.list(p), '/v1/auth-connections'],
  ])('%s.list pages through', async (_name, call, path) => {
    const { client, requests } = makeClient((request) => {
      const offset = Number(request.url.searchParams.get('offset') ?? '0');
      return ok({ items: Array.from({ length: offset === 0 ? 2 : 1 }, (_, n) => ({ id: `id_${offset + n}`, name: 'T' })), total: 3 });
    });
    const page = await call(client, { limit: 2 });
    expect(page).toBeInstanceOf(Page);
    const ids: string[] = [];
    for await (const item of page) ids.push(item.id);
    expect(ids).toEqual(['id_0', 'id_1', 'id_2']);
    expect(requests.map((r) => [r.url.pathname, Object.fromEntries(r.url.searchParams)])).toEqual([
      [path, { limit: '2' }],
      [path, { offset: '2', limit: '2' }],
    ]);
  });
});

// --- workflow -------------------------------------------------------------------------------------

const WORKFLOW_TEXT = '{"workflow":{"nodes":{"start":{"type":"start"}},"edges":{}},"dynamic_variables":{"name":"أحمد"}}';

describe('agents.workflow', () => {
  it('get parses the document text, and raw keeps the text', async () => {
    const { client } = makeClient(() => ok({ document: WORKFLOW_TEXT, revision: 4, needsAttention: null }, {}, 'req-w'));
    const workflow = await client.agents.workflow.get(AGENT_ID);
    expect(workflow.document).toEqual({
      workflow: { nodes: { start: { type: 'start' } }, edges: {} },
      dynamic_variables: { name: 'أحمد' },
    });
    expect(workflow.raw['document']).toBe(WORKFLOW_TEXT);
    expect(workflow.revision).toBe(4);
    expect(workflow.requestId).toBe('req-w');
    // raw is not enumerated: JSON and spreads hold the parsed document once.
    expect(JSON.parse(JSON.stringify(workflow)).document).toEqual(workflow.document);
    expect(Object.keys(workflow)).not.toContain('raw');
    expect((await client.agents.workflow.discard(AGENT_ID)).document).toEqual(workflow.document);

    const empty = makeClient(() => ok({ document: null, revision: 0 }));
    expect((await empty.client.agents.workflow.get(AGENT_ID)).document).toBeNull(); // the agent has no workflow
  });

  it.each([['{not json'], ['[1, 2]'], ['"just text"'], ['42'], ['']])(
    'get tolerates %j, which is not a JSON object',
    async (text) => {
      const { client } = makeClient(() => ok({ document: text, revision: 4 }));
      const workflow: Workflow = await client.agents.workflow.get(AGENT_ID);
      expect(workflow.document).toEqual({});
      expect(workflow.raw['document']).toBe(text);
      expect(workflow.revision).toBe(4);
    },
  );

  it('saveDraft sends the document as compact JSON text, as written, with the revision', async () => {
    const { client, requests } = makeClient(() => ok({ document: '{}', revision: 1 }));
    await client.agents.workflow.saveDraft(AGENT_ID, { dynamic_variables: { customer_name: 'أحمد', order_id: null } }, { revision: 0 });
    expect(requests[0]!.method).toBe('PUT');
    expect(requests[0]!.url.pathname).toBe(`/v1/agents/${AGENT_ID}/workflow/draft`);
    expect(bodyOf(requests[0]!)).toEqual({
      document: '{"dynamic_variables":{"customer_name":"أحمد","order_id":null}}',
      revision: 0,
    });
    expect(requests[0]!.headers.has('idempotency-key')).toBe(false);
  });

  it.each([['{"workflow":{}}'], [['workflow']], [null], [3], [new Map([['workflow', {}]])], [new Date(0)]])(
    'saveDraft refuses %j, which is not an object, and sends nothing',
    async (document) => {
      const { client, requests } = makeClient(() => ok({}));
      await expect(client.agents.workflow.saveDraft(AGENT_ID, document as never, { revision: 1 })).rejects.toThrow(
        /document must be an object/,
      );
      expect(requests).toEqual([]);
    },
  );

  const cyclic: Record<string, unknown> = { name: 'loop' };
  cyclic['self'] = cyclic;

  it.each([
    ['NaN', { x: Number.NaN }],
    ['Infinity', { x: Number.POSITIVE_INFINITY }],
    ['-Infinity', { x: [Number.NEGATIVE_INFINITY] }],
    ['undefined', { x: undefined }],
    ['a function', { x: () => 1 }],
    ['a symbol', { x: Symbol('s') }],
    ['a bigint', { x: 10n }],
    ['a Date', { x: new Date(0) }],
    ['a Map', { x: new Map() }],
    ['a hole in a list', { x: [1, , 3] }],
    ['a cycle', cyclic],
  ])('saveDraft refuses %s inside the document, and sends nothing', async (_name, value) => {
    const { client, requests } = makeClient(() => ok({}));
    const document = { dynamic_variables: value };
    await expect(client.agents.workflow.saveDraft(AGENT_ID, document, { revision: 1 })).rejects.toThrow(errors.UsageError);
    await expect(client.agents.workflow.saveDraft(AGENT_ID, document, { revision: 1 })).rejects.toThrow(/only JSON values/);
    expect(requests).toEqual([]);
  });

  it('saveDraft refuses a symbol-keyed property, which JSON would drop, and sends nothing', async () => {
    const { client, requests } = makeClient(() => ok({}));
    const document = { dynamic_variables: { customer_name: 'أحمد', [Symbol('hidden')]: 'x' } };
    await expect(client.agents.workflow.saveDraft(AGENT_ID, document, { revision: 1 })).rejects.toThrow(errors.UsageError);
    await expect(client.agents.workflow.saveDraft(AGENT_ID, document, { revision: 1 })).rejects.toThrow(
      /only JSON values: document\.dynamic_variables has a symbol key/,
    );
    expect(requests).toEqual([]);
  });

  it('saveDraft refuses a document nested too deep for JSON, and sends nothing', async () => {
    let deep: Record<string, unknown> = {};
    for (let n = 0; n < 100_000; n += 1) deep = { a: deep };
    const { client, requests } = makeClient(() => ok({}));
    const error = await caught(client.agents.workflow.saveDraft(AGENT_ID, deep, { revision: 1 }));
    expect(error).toBeInstanceOf(errors.UsageError);
    expect(error.message).toMatch(/only JSON values: .*nested too deep/);
    expect(requests).toEqual([]);
  });

  it.each([
    ['saveDraft', (c: any) => c.agents.workflow.saveDraft(AGENT_ID, { workflow: {} }, { revision: 3 })],
    ['publish', (c: any) => c.agents.workflow.publish(AGENT_ID, { revision: 3 })],
  ])('%s: a changed draft raises ConflictError, still an InvalidRequestError, after one request', async (_name, call) => {
    const { client, requests } = makeClient(() => fail(409, 'The workflow was changed elsewhere, reload and try again'));
    const error = await caught(call(client));
    expect(error).toBeInstanceOf(errors.InvalidRequestError);
    expect(error.constructor).toBe(errors.ConflictError);
    expect(requests).toHaveLength(1);
  });

  it('saveDraft is not retried after a lost reply', async () => {
    const { client, requests } = makeClient(() => reset());
    const error = await caught(client.agents.workflow.saveDraft(AGENT_ID, { workflow: {} }, { revision: 3 }));
    expect(error).toBeInstanceOf(errors.APIConnectionError);
    expect(requests).toHaveLength(1);
    expect(error.mayHaveExecuted).toBeTruthy();
  });

  it('publish sends the revision; remove and discard send no body', async () => {
    const { client, requests } = makeClient((request) =>
      request.url.pathname.endsWith('/publish')
        ? ok({ published: false, version: null, publishedAt: null, findings: [{ level: 'error', code: 'unknown_tool', nodeId: 'lookup' }] })
        : ok({ removed: true, revision: 0, document: null }),
    );
    const result = await client.agents.workflow.publish(AGENT_ID, { revision: 3 });
    expect(bodyOf(requests[0]!)).toEqual({ revision: 3 });
    expect(result.published).toBe(false);
    expect(result.findings[0]!.code).toBe('unknown_tool');
    const removed = await client.agents.workflow.remove(AGENT_ID);
    await client.agents.workflow.discard(AGENT_ID);
    expect(removed.removed).toBe(true);
    expect(requests.slice(1).map((r) => [r.method, r.url.pathname, r.init.body])).toEqual([
      ['DELETE', `/v1/agents/${AGENT_ID}/workflow`, undefined],
      ['POST', `/v1/agents/${AGENT_ID}/workflow/discard`, undefined],
    ]);
  });
});

// --- client tools, greeting presets, variables -----------------------------------------------------

const CLIENT_TOOLS = [
  {
    name: 'open_cart',
    description: 'Opens the cart screen in the app',
    parameters: [
      { name: 'size', type: 'enum', required: true, enumValues: ['small', 'large'] },
      { name: 'customer_name', type: 'string', value: '{{ customer_name }}' },
    ],
    expectsResponse: true,
    timeoutSeconds: 10,
    assignments: [{ path: 'cart.total', variable: 'cart_total' }],
  },
];

describe('agents.clientTools', () => {
  it('every change answers with the whole list', async () => {
    const { client, requests } = makeClient(() => ok(CLIENT_TOOLS, {}, 'req-ct'));
    const results = [
      await client.agents.clientTools.list(AGENT_ID),
      await client.agents.clientTools.create(AGENT_ID, { name: 'open_cart', description: 'Opens it', parameters: [] }),
      await client.agents.clientTools.update(AGENT_ID, 'open_cart', { timeoutSeconds: 20 }),
      await client.agents.clientTools.remove(AGENT_ID, 'close_cart'),
    ];
    for (const tools of results) {
      expect(Array.isArray(tools)).toBe(true);
      const tool = tools[0]!;
      expect([tool.name, tool.expectsResponse, tool.timeoutSeconds]).toEqual(['open_cart', true, 10]);
      expect(tool.parameters[0]!.enumValues).toEqual(['small', 'large']);
      expect(tool.parameters[1]!.value).toBe('{{ customer_name }}');
      expect(tool.assignments![0]!.variable).toBe('cart_total');
      expect(tool.requestId).toBe('req-ct');
    }
    expect(requests.map((r) => r.method)).toEqual(['GET', 'POST', 'PATCH', 'DELETE']);
    expect(requests.every((r) => !r.headers.has('idempotency-key'))).toBe(true);
  });

  it('create sends the camelCase fields as given', async () => {
    const { client, requests } = makeClient(() => ok([]));
    await client.agents.clientTools.create(AGENT_ID, {
      name: 'open_cart',
      description: 'Opens the cart screen in the app',
      parameters: [
        { name: 'size', type: 'enum', enumValues: ['small', 'large'] },
        { name: 'customer_name', type: 'string', value: '{{ customer_name }}' },
      ],
      expectsResponse: false,
      timeoutSeconds: undefined,
      assignments: [{ path: 'cart.total', variable: 'cart_total' }],
    });
    expect(bodyOf(requests[0]!)).toEqual({
      name: 'open_cart',
      description: 'Opens the cart screen in the app',
      parameters: [
        { name: 'size', type: 'enum', enumValues: ['small', 'large'] },
        { name: 'customer_name', type: 'string', value: '{{ customer_name }}' },
      ],
      expectsResponse: false,
      assignments: [{ path: 'cart.total', variable: 'cart_total' }],
    });
  });

  it('update renames with newName: the path keeps the current name', async () => {
    const { client, requests } = makeClient(() => ok([]));
    await client.agents.clientTools.update(AGENT_ID, 'open_cart', { newName: 'show_cart' });
    await client.agents.clientTools.update(AGENT_ID, 'open_cart', {});
    expect(requests[0]!.url.pathname).toBe(`/v1/agents/${AGENT_ID}/client-tools/open_cart`);
    expect(requests.map(bodyOf)).toEqual([{ name: 'show_cart' }, {}]);
  });

  it('a result that is not a list is a protocol error', async () => {
    const { client } = makeClient(() => ok({ name: 'open_cart' }));
    await expect(client.agents.clientTools.list(AGENT_ID)).rejects.toBeInstanceOf(errors.ProtocolError);
  });
});

describe('agents.greetingPresets', () => {
  it('put sends texts untouched, with no Idempotency-Key, and parses the list', async () => {
    const presets = [{ key: 'vip', texts: { ar: 'أهلا {{ customer_name }}', en_gb: 'Hi' }, isDefault: true }];
    const { client, requests } = makeClient(() => ok(presets));
    const result = await client.agents.greetingPresets.put(AGENT_ID, 'vip', {
      texts: { ar: 'أهلا {{ customer_name }}', en_gb: 'Hi' },
    });
    expect(requests[0]!.method).toBe('PUT');
    expect(requests[0]!.url.pathname).toBe(`/v1/agents/${AGENT_ID}/greeting-presets/vip`);
    expect(bodyOf(requests[0]!)).toEqual({ texts: { ar: 'أهلا {{ customer_name }}', en_gb: 'Hi' } });
    expect(requests[0]!.headers.has('idempotency-key')).toBe(false);
    expect(result[0]!.texts).toEqual({ ar: 'أهلا {{ customer_name }}', en_gb: 'Hi' });
    expect(result[0]!.isDefault).toBe(true);
    await client.agents.greetingPresets.put(AGENT_ID, 'vip', { texts: { en: 'Hi' }, isDefault: false });
    expect(bodyOf(requests[1]!)).toEqual({ texts: { en: 'Hi' }, isDefault: false });
  });

  it('put is not retried after a lost reply', async () => {
    const { client, requests } = makeClient(() => reset());
    const error = await caught(client.agents.greetingPresets.put(AGENT_ID, 'vip', { texts: { en: 'Hi' } }));
    expect(error).toBeInstanceOf(errors.APIConnectionError);
    expect(requests).toHaveLength(1);
    expect(error.mayHaveExecuted).toBeTruthy();
  });
});

describe('greeting presets nested in an agent', () => {
  it('carry no requestId; the preset routes do', async () => {
    const presets = [{ key: 'vip', texts: { en: 'Hi' } }];
    const { client } = makeClient((request) =>
      request.url.pathname.endsWith('/greeting-presets') ? ok(presets, {}, 'req-p') : ok({ id: AGENT_ID, greetingPresets: presets }),
    );
    const listed: Array<GreetingPreset & APIResult> = await client.agents.greetingPresets.list(AGENT_ID);
    expect(listed[0]!.requestId).toBe('req-p');
    const agent = await client.agents.get(AGENT_ID);
    expect(agent.greetingPresets[0]!.key).toBe('vip');
    expect('requestId' in agent.greetingPresets[0]!).toBe(false);
    // Compile-time: a nested preset has no requestId field; a listed one does.
    const fields: [HasKey<Agent['greetingPresets'][number], 'requestId'>, HasKey<(typeof listed)[number], 'requestId'>] = [false, true];
    expect(fields).toEqual([false, true]);
  });
});

describe('agents.variables', () => {
  it('usage lists the places; rename sends `to` and returns the agent', async () => {
    const { client, requests } = makeClient((request) =>
      request.url.pathname.endsWith('/variable-usage')
        ? ok([{ name: 'customer_name', usedIn: ['systemPrompt', 'tool:create_booking'] }])
        : ok({ id: AGENT_ID, name: 'Sales' }),
    );
    const usage = await client.agents.variables.usage(AGENT_ID);
    expect([usage[0]!.name, usage[0]!.usedIn]).toEqual(['customer_name', ['systemPrompt', 'tool:create_booking']]);
    const agent = await client.agents.variables.rename(AGENT_ID, 'customer_name', { to: 'caller_name' });
    expect(agent.id).toBe(AGENT_ID);
    expect([requests[1]!.method, requests[1]!.url.pathname]).toEqual(['POST', `/v1/agents/${AGENT_ID}/variables/customer_name/rename`]);
    expect(bodyOf(requests[1]!)).toEqual({ to: 'caller_name' });
  });
});

describe('client tool names, preset keys and variable names in the path', () => {
  it('are escaped', async () => {
    const { client, requests } = makeClient(anyResponse);
    await client.agents.clientTools.remove('../x', ' a/b c ');
    await client.agents.greetingPresets.put('agt_1', 'a/b?c', { texts: { en: 'Hi' } });
    await client.agents.variables.rename('agt_1', 'x/../y', { to: 'z' });
    expect(requests.map((r) => r.url.pathname)).toEqual([
      '/v1/agents/..%2Fx/client-tools/a%2Fb%20c',
      '/v1/agents/agt_1/greeting-presets/a%2Fb%3Fc',
      '/v1/agents/agt_1/variables/x%2F..%2Fy/rename',
    ]);
  });

  it.each([[''], ['  '], ['.'], ['..']])('refuse %j before sending', async (value) => {
    const { client, requests } = makeClient(anyResponse);
    await expect(client.agents.clientTools.update(AGENT_ID, value, { description: 'x' })).rejects.toThrow(errors.UsageError);
    await expect(client.agents.clientTools.remove(AGENT_ID, value)).rejects.toThrow(errors.UsageError);
    await expect(client.agents.greetingPresets.put(AGENT_ID, value, { texts: { en: 'Hi' } })).rejects.toThrow(errors.UsageError);
    await expect(client.agents.greetingPresets.remove(AGENT_ID, value)).rejects.toThrow(errors.UsageError);
    await expect(client.agents.variables.rename(AGENT_ID, value, { to: 'z' })).rejects.toThrow(errors.UsageError);
    expect(requests).toEqual([]);
  });
});

// --- widget, agent voices, language models -----------------------------------------------------

const WIDGET = {
  publicId: 'wdg_a1B2c3D4e5F6',
  enabled: true,
  mode: 'private',
  allowedOrigins: ['https://shop.example.com'],
  look: { theme: 'auto', position: 'end' },
};

describe('agents.widget.get', () => {
  it('parses the settings, and gives null without a widget', async () => {
    const { client, requests } = makeClient(() => ok(WIDGET, {}, 'req-w'));
    const widget = await client.agents.widget.get({ id: AGENT_ID });
    expect(requests[0]!.url.pathname).toBe(`/v1/agents/${AGENT_ID}/widget`);
    expect(widget!.publicId).toBe('wdg_a1B2c3D4e5F6');
    expect(widget!.allowedOrigins).toEqual(['https://shop.example.com']);
    expect([widget!.look.theme, widget!.look.position]).toEqual(['auto', 'end']);
    expect(widget!.requestId).toBe('req-w');
    const none = makeClient(() => ok(null));
    const missing: AgentWidgetSettings | null = await none.client.agents.widget.get(AGENT_ID);
    expect(missing).toBeNull();
  });

  it('a widget that is not an object is a protocol error', async () => {
    const { client } = makeClient(() => ok('wdg_1'));
    await expect(client.agents.widget.get(AGENT_ID)).rejects.toBeInstanceOf(errors.ProtocolError);
  });
});

describe('agentVoices.list', () => {
  it('pages keep the filters and the voice fields', async () => {
    const voice = {
      id: 'v1',
      name: 'huda',
      displayName: { en: 'Huda', ar: 'هدى' },
      dialect: 'emirati',
      gender: 'female',
      language: 'ar',
      type: 'public',
    };
    const { client, requests } = makeClient((request) =>
      ok({ items: request.url.searchParams.get('offset') === '1' ? [{ ...voice, id: 'v2' }] : [voice], total: 2 }),
    );
    const page = await client.agentVoices.list({ limit: 1, dialect: 'emirati', gender: 'female', q: 'hu' });
    expect(page).toBeInstanceOf(Page);
    expect(page.items[0]!.displayName.ar).toBe('هدى');
    const ids: string[] = [];
    for await (const item of page) ids.push(item.id);
    expect(ids).toEqual(['v1', 'v2']);
    expect(requests.map((r) => [r.url.pathname, Object.fromEntries(r.url.searchParams)])).toEqual([
      ['/v1/agent-voices', { limit: '1', dialect: 'emirati', gender: 'female', q: 'hu' }],
      ['/v1/agent-voices', { offset: '1', limit: '1', dialect: 'emirati', gender: 'female', q: 'hu' }],
    ]);
  });

  it('sends no query when none is set', async () => {
    const { client, requests } = makeClient(() => ok({ items: [], total: 0 }));
    await client.agentVoices.list();
    expect(requests[0]!.url.search).toBe('');
  });
});

describe('llm', () => {
  it('models is a plain list; deprecatesAt is kept as the number the API sent', async () => {
    const body = [
      { provider: 'openai', model: 'gpt-4o', label: 'GPT-4o', deprecatesAt: null },
      { provider: 'openai', model: 'old-model', label: 'Old', deprecatesAt: 1798761600000.5 },
    ];
    const { client, requests } = makeClient(() => ok(body, {}, 'req-m'));
    const models: LlmModel[] = await client.llm.models();
    expect(requests[0]!.url.pathname).toBe('/v1/llm/models');
    expect(Array.isArray(models)).toBe(true);
    expect(models.map((m) => [m.label, m.deprecatesAt])).toEqual([
      ['GPT-4o', null],
      ['Old', 1798761600000.5],
    ]);
    expect(models[0]!.requestId).toBe('req-m');
  });

  it('estimate sends the model, and keeps unpriced models as null', async () => {
    const body = {
      model: 'gpt-4o',
      creditsPerMinute: null,
      creditsPerMillionOnYourPlan: null,
      creditsPerMillionAtCurrentRate: { input: 10, output: 40, cachedInput: null, cacheWrite: 2.5 },
    };
    const { client, requests } = makeClient(() => ok(body));
    const estimate = await client.llm.estimate({ model: 'gpt-4o' });
    expect(Object.fromEntries(requests[0]!.url.searchParams)).toEqual({ model: 'gpt-4o' });
    expect(estimate.creditsPerMinute).toBeNull();
    expect(estimate.creditsPerMillionOnYourPlan).toBeNull();
    expect(estimate.creditsPerMillionAtCurrentRate!.output).toBe(40);
    expect(estimate.creditsPerMillionAtCurrentRate!.cacheWrite).toBe(2.5);
    expect(estimate.creditsPerMillionAtCurrentRate!.cachedInput).toBeNull();
  });
});
