// Every operation in spec/mapping.json is reachable under its TypeScript name, accepts every
// documented parameter, and sends the documented request: method, path, query, headers, JSON or
// multipart. Operations the mapping marks `excluded` are not part of this SDK yet.
import { describe, expect, it } from 'vitest';
import { OPS, attemptTimeout } from '../src/core/operations.js';
import * as errors from '../src/errors.js';
import type { Language } from '../src/types/models.js';
import { loadSpec } from './helpers.js';
import { dataSchema, exampleFor, JOB_ID, makeClient, ok, partsOf, WAV, type Captured } from './rest-support.js';

interface MappedParam {
  api: string;
  in: 'path' | 'query' | 'json' | 'form' | 'header';
  required: boolean;
  ts: string;
}
interface MappedOperation {
  method: string;
  path: string;
  sdk: { ts: string };
  params: MappedParam[];
  idempotency_key: boolean;
  excluded?: string;
}
const specMapping = loadSpec<{
  operations: Record<string, MappedOperation>;
  not_published_yet: Record<string, Pick<MappedOperation, 'method' | 'path' | 'sdk'>>;
}>('mapping.json');
const mapping = Object.fromEntries(Object.entries(specMapping.operations).filter(([, o]) => !o.excluded));

const TERMS = { keywords: ['KYC', { term: 'Emirates NBD', variants: ['امريتس ان بي دي'] }] };

/** A value for every parameter, by its API name. */
const VALUES: Record<string, unknown> = {
  text: 'مرحبا',
  voiceId: 'v1',
  speed: 1.1,
  cfg: 3,
  numSteps: 32,
  tashkeel: true,
  normalize: false,
  expressiveness: 2,
  offset: 40,
  limit: 20,
  jobId: JOB_ID,
  file: WAV,
  language: 'ar',
  numbers_as_digits: false,
  identify_speakers: true,
  terminology: TERMS,
  format: 'srt',
  lang: 'ar',
  cutoffFreq: 80,
  qFactor: 0.707,
  targetLufs: -16,
  truePeakDbfs: -1,
  compThreshDb: -20,
  compRatio: 3,
  compAttackMs: 5,
  compReleaseMs: 50,
  sampleRate: 48000,
  bitDepth: 24,
  publicId: 'wdg_123',
  user: { id: 'u1', name: 'Visitor' },
  channel: 'chat',
  ttlSeconds: 300,
  agentId: 'agent-1',
  sessionId: 'session/1',
  testRunId: 'run/1',
  before: '2026-11-02T10:00:00.000Z',
  'Idempotency-Key': 'key-0f8b5c',
  variables: { name: 'Sara', visits: 3, vip: false },
  first_message: { type: 'preset', key: 'resume' },
  idle_timeout_seconds: 120,
  max_pause_seconds: 0,
  client_tools: [
    { name: 'open_cart', description: 'Opens the cart', parameters: [{ name: 'cart_id', type: 'string', required: true }], timeout_seconds: 5 },
  ],
  call_type: 'avatar',
  draft_workflow: false,
  status: 'active',
  q: 'sales',
  ids: ['agent-1', 'agent-2'], // sent as one comma-separated value
  name: 'Sales assistant',
  description: 'Answers questions about plans and prices.',
  systemPrompt: 'You are a friendly sales assistant.',
  firstMessage: 'Hello {{ name }}',
  greetingMode: 'generated',
  voices: [{ voiceId: 'v1', language: 'ar', isDefault: true }],
  llmModel: 'model-1',
  llmTemperature: 0.4,
  llmReasoningEffort: 'low',
  settings: { recordCalls: true, limits: { concurrencyLimit: null } },
  rag: { enabled: true, topK: 4 },
  dbTools: { enabled: false, resourceIds: [] },
  soundTags: true,
  fillers: { enabled: true, thinkSympathy: ['One moment'] },
  interruption: { mode: 'fast', minSpeechSeconds: 0.5 },
  opening: { firstSpeaker: 'caller', speakAfterSeconds: 2.5 },
  variablesOnMissing: 'reject',
  callsOffered: 'both',
  avatar: { provider: 'anam', avatarId: 'face-1' },
  content: 'Plan A costs 10 credits a minute.',
  url: 'https://example.com/docs',
  type: 'website',
  depth: 2,
  maxUrls: 10,
  enabled: false,
  topK: 4,
  minSimilarity: 0.35,
  toolIds: ['tool-1', 'tool-2'],
  toolId: 'tool/1',
  assignments: [{ path: 'order.status', variable: 'order_status' }],
  webhook: {
    target: { url: 'https://api.example.com/orders/{orderId}', method: 'GET', timeoutMs: 5000 },
    parameters: [{ location: 'path', name: 'orderId', dataType: 'string', required: true, valueType: 'llm' }],
  },
  // An OpenAPI document is free-form: its snake_case keys and nulls are data, sent as given.
  spec: { openapi: '3.0.3', info: { title: 'Orders API', x_owner_team: null }, paths: { '/orders/{order_id}': {} } },
  baseUrlOverride: 'https://api.example.com',
  includeOperations: ['get_order'],
  authConnectionId: 'YOUR_AUTH_CONNECTION_ID',
  operationEdits: [{ name: 'get_order', fieldValues: [{ target: 'body', name: 'region', valueType: 'constant', constantValue: 'ae' }] }],
  // A workflow document is the caller's data: snake_case keys, nulls and Arabic text, sent as JSON text.
  document: { workflow: { nodes: {}, edges: {} }, dynamic_variables: { customer_name: 'أحمد', order_id: null } },
  revision: 4,
  parameters: [
    { name: 'cart_id', type: 'string', required: true },
    { name: 'size', type: 'enum', enumValues: ['small', 'large'] },
  ],
  expectsResponse: false,
  timeoutSeconds: 20,
  key: 'returning customer',
  texts: { ar: 'أهلا {{ customer_name }}', en_gb: 'Welcome back' },
  isDefault: true,
  to: 'caller_name',
  model: 'gpt-4o',
  // Any dialect the API knows: the SDK keeps no list of them.
  dialect: 'emirati',
  gender: 'female',
};

/** What a parameter's value becomes on the wire, when the SDK changes it: the document goes as JSON text. */
const SENT: Record<string, unknown> = { document: JSON.stringify(VALUES['document']) };

/** Methods that take their one non-path parameter as a plain argument, as in Python: `agents.compare(ids)`. */
const POSITIONAL: Record<string, string> = {
  'agents.compare': 'ids',
  'agents.tools.attach': 'toolIds',
  'agents.tools.detach': 'toolIds',
  'agents.tools.setAssignments': 'assignments',
  'agents.workflow.saveDraft': 'document', // then `{ revision }`
};

/** How a value travels in a multipart field. */
function formValue(value: unknown): string {
  if (typeof value === 'object') return JSON.stringify(value);
  return String(value);
}

function respond(operation: MappedOperation) {
  return (request: Captured): Response => {
    if (request.url.pathname.endsWith('/export')) return new Response('1\n00:00:00,000 --> 00:00:01,000\nhi\n', { status: 200 });
    const schemaPath = operation.path;
    return ok(exampleFor(dataSchema(schemaPath, operation.method)));
  };
}

/**
 * Call `client.<ts path>` with path parameters first, then one object with every other parameter,
 * then the request options, which carry the header parameters (`idempotencyKey`).
 */
async function invoke(client: any, operation: MappedOperation) {
  const names = operation.sdk.ts.split('.');
  let target = client;
  for (const name of names.slice(0, -1)) target = target[name];
  const method = target[names.at(-1)!];
  expect(typeof method, operation.sdk.ts).toBe('function');
  const args: unknown[] = operation.params.filter((p) => p.in === 'path').map((p) => VALUES[p.api]);
  const rest = operation.params.filter((p) => p.in !== 'path' && p.in !== 'header');
  const headers = operation.params.filter((p) => p.in === 'header');
  const positional = POSITIONAL[operation.sdk.ts];
  if (positional !== undefined) args.push(VALUES[positional]);
  const named = rest.filter((p) => p.api !== positional);
  if (named.length > 0) args.push(Object.fromEntries(named.map((p) => [p.ts, VALUES[p.api]])));
  if (headers.length > 0) args.push(Object.fromEntries(headers.map((p) => [p.ts, VALUES[p.api]])));
  return method.apply(target, args);
}

describe.each(Object.entries(mapping))('%s', (operationId, operation) => {
  it(`is ${operation.sdk.ts}() and sends ${operation.method} ${operation.path}`, async () => {
    const { client, requests } = makeClient(respond(operation));
    await invoke(client, operation);
    expect(requests).toHaveLength(1);
    const request = requests[0]!;

    expect(request.method).toBe(operation.method);
    let path = operation.path;
    for (const p of operation.params.filter((q) => q.in === 'path')) {
      path = path.replace(`{${p.api}}`, encodeURIComponent(String(VALUES[p.api])));
    }
    expect(request.url.pathname).toBe(path);
    expect(request.url.origin).toBe('https://api.echonova.ai');

    const query = Object.fromEntries(request.url.searchParams);
    const expectedQuery = Object.fromEntries(
      operation.params.filter((p) => p.in === 'query').map((p) => [p.api, String(VALUES[p.api])]),
    );
    expect(query).toEqual(expectedQuery);
    for (const p of operation.params.filter((q) => q.in === 'header')) {
      expect(request.headers.get(p.api), p.api).toBe(VALUES[p.api]);
    }
    expect(request.headers.has('idempotency-key')).toBe(operation.idempotency_key);

    const json = operation.params.filter((p) => p.in === 'json');
    const form = operation.params.filter((p) => p.in === 'form');
    if (json.length > 0) {
      expect(request.headers.get('content-type')).toBe('application/json');
      expect(JSON.parse(String(request.init.body))).toEqual(
        Object.fromEntries(json.map((p) => [p.api, p.api in SENT ? SENT[p.api] : VALUES[p.api]])),
      );
    } else if (form.length > 0) {
      expect(request.init.redirect).toBe('error');
      const { fields, file, names } = await partsOf(request);
      expect(fields).toEqual(
        Object.fromEntries(form.filter((p) => p.api !== 'file').map((p) => [p.api, formValue(VALUES[p.api])])),
      );
      expect(names.at(-1)).toBe('file'); // fields first, so the server reads them before the audio
      expect(file?.name).toBe('audio.wav');
      expect(file?.type).toBe('audio/wav');
      expect(new Uint8Array(await file!.arrayBuffer())).toEqual(WAV);
    } else {
      expect(request.init.body).toBeUndefined();
    }
    expect(operationId).toMatch(/^V1/);
  });
});

describe('the operation table', () => {
  it('names every mapped operation and nothing else', () => {
    const expected = [...Object.values(mapping), ...Object.values(specMapping.not_published_yet)];
    const fromMapping = expected.map((o) => `${o.method} ${o.path} ${o.sdk.ts}`).sort();
    const fromTable = Object.values(OPS).map((o) => `${o.method} ${o.path} ${o.name}`).sort();
    expect(fromTable).toEqual(fromMapping);
  });

  it('marks the operations that accept an Idempotency-Key', () => {
    const fromMapping = Object.values(mapping).filter((o) => o.idempotency_key).map((o) => o.sdk.ts).sort();
    const fromTable = Object.values(OPS).filter((o) => 'idempotencyKey' in o && o.idempotencyKey).map((o) => o.name).sort();
    expect(fromTable).toEqual(fromMapping);
    expect(fromTable).toEqual([
      'agents.create',
      'agents.duplicate',
      'agents.sessions.start',
      'soundCleaning.clean',
      'speechToText.jobs.create',
      'speechToText.transcribe',
      'textToSpeech.generate',
      'textToSpeech.jobs.create',
      'tools.createOpenApi',
      'tools.createWebhook',
    ]);
  });

  it.each([
    ['textToSpeech', '/v1/text-to-speech/stream-tokens'],
    ['speechToText', '/v1/speech-to-text/stream-tokens'],
  ] as const)('%s.createStreamToken gets a one-use token, with no body', async (service, path) => {
    const token = { token: 'est_example', expiresAt: '2026-12-27T09:31:00.000Z', expiresIn: 60 };
    const { client, requests } = makeClient(() => ok(token));
    expect(await client[service].createStreamToken()).toMatchObject(token);
    expect(requests).toHaveLength(1);
    expect(requests[0]!.method).toBe('POST');
    expect(requests[0]!.url.href).toBe(`https://api.echonova.ai${path}`);
    expect(requests[0]!.init.body).toBeUndefined();
    expect(requests[0]!.headers.has('idempotency-key')).toBe(false);
  });

  it('a malformed stream token response is not kept on the error', async () => {
    const { client } = makeClient(() => ok({ token: null, note: 'est_do-not-keep' }));
    const error = await client.speechToText.createStreamToken().then(
      () => undefined,
      (e: unknown) => e as errors.ProtocolError,
    );
    expect(error).toBeInstanceOf(errors.ProtocolError);
    expect(error!.rawBody).toBeNull();
  });

  it('sends only the parameters that are set', async () => {
    const { client, requests } = makeClient((request) =>
      request.method === 'GET'
        ? ok({ items: [], total: 0 })
        : ok({ jobId: JOB_ID, status: 'completed', id: JOB_ID, ticket: 't', token: 'x' }),
    );
    await client.textToSpeech.generate({ text: 'hi', voiceId: 'v1', speed: undefined });
    await client.speechToText.transcribe({ file: WAV });
    await client.soundCleaning.clean({ file: WAV, targetLufs: undefined });
    await client.widgets.createTicket('wdg_1');
    await client.agents.sessions.start('a1');
    await client.textToSpeech.jobs.list();
    expect(JSON.parse(String(requests[0]!.init.body))).toEqual({ text: 'hi', voiceId: 'v1' });
    expect((await partsOf(requests[1]!)).fields).toEqual({}); // no language: the API's default (auto) applies
    expect((await partsOf(requests[2]!)).fields).toEqual({});
    expect(JSON.parse(String(requests[3]!.init.body))).toEqual({});
    expect(JSON.parse(String(requests[4]!.init.body))).toEqual({});
    expect(requests[5]!.url.search).toBe('');
  });

  it('agents.create sends the camelCase fields as given', async () => {
    const { client, requests } = makeClient(() => ok({ id: 'agent-1' }));
    await client.agents.create({
      name: 'Sales assistant',
      systemPrompt: 'You are a friendly sales assistant.',
      voices: [{ voiceId: 'v1', language: 'ar' }],
      llmModel: 'model-1',
    });
    expect(JSON.parse(String(requests[0]!.init.body))).toEqual({
      name: 'Sales assistant',
      systemPrompt: 'You are a friendly sales assistant.',
      voices: [{ voiceId: 'v1', language: 'ar' }],
      llmModel: 'model-1',
    });
  });

  it('agents.update with only a name sends exactly that name', async () => {
    const { client, requests } = makeClient(() => ok({ id: 'agent-1' }));
    await client.agents.update('agent-1', { name: 'Support', description: undefined });
    expect(requests[0]!.method).toBe('PATCH');
    expect(String(requests[0]!.init.body)).toBe('{"name":"Support"}');
  });

  it('agents.list with status and q sends exactly those two', async () => {
    const { client, requests } = makeClient(() => ok({ items: [], total: 0 }));
    await client.agents.list({ status: 'archived', q: 'sales' });
    expect(Object.fromEntries(requests[0]!.url.searchParams)).toEqual({ status: 'archived', q: 'sales' });
  });

  it('language is optional: left out, no field is sent and the API detects it (auto)', async () => {
    const { client, requests } = makeClient(() =>
      ok({ jobId: JOB_ID, status: 'completed', transcription: 'hi', language: 'auto', segments: [], speakers: [] }),
    );
    const result = await client.speechToText.transcribe({ file: WAV });
    await client.speechToText.jobs.create({ file: WAV, numbersAsDigits: false });
    await client.speechToText.transcribe({ file: WAV, language: 'auto' });
    await client.speechToText.jobs.create({ file: WAV, language: 'auto' });
    const fields = await Promise.all(requests.map(async (r) => (await partsOf(r)).fields));
    expect(fields).toEqual([{}, { numbers_as_digits: 'false' }, { language: 'auto' }, { language: 'auto' }]);
    const language: Language = result.language!; // results may report 'auto'
    expect(language).toBe('auto');
  });

  it('sends terminology given as a string unchanged', async () => {
    const { client, requests } = makeClient(() => ok({ jobId: JOB_ID, status: 'pending' }));
    await client.speechToText.jobs.create({ file: WAV, language: 'en', terminology: '{"keywords":[]}' });
    expect((await partsOf(requests[0]!)).fields['terminology']).toBe('{"keywords":[]}');
  });

  it('accepts a job object wherever a job ID is expected', async () => {
    const { client, requests } = makeClient(() => ok({ id: JOB_ID, status: 'completed' }));
    await client.textToSpeech.jobs.get({ jobId: JOB_ID });
    await client.speechToText.jobs.get({ id: JOB_ID });
    expect(requests.map((r) => r.url.pathname)).toEqual([
      `/v1/text-to-speech/jobs/${JOB_ID}`,
      `/v1/speech-to-text/jobs/${JOB_ID}`,
    ]);
    await expect(client.textToSpeech.jobs.get('  ')).rejects.toThrow(/job ID/);
    await expect(client.agents.sessions.get('', 's1')).rejects.toThrow(/agent ID/);
  });

  it.each([['.'], ['..'], [' .. ']])('refuses %j as a path parameter before sending anything', async (id) => {
    const { client, requests } = makeClient(() => ok({ id: JOB_ID, status: 'completed' }));
    await expect(client.agents.sessions.get(id, 's1')).rejects.toThrow(errors.UsageError);
    await expect(client.agents.sessions.get('a1', id)).rejects.toThrow(/sessionId/);
    await expect(client.agents.sessions.end('a1', id)).rejects.toThrow(errors.UsageError);
    await expect(client.textToSpeech.jobs.get(id)).rejects.toThrow(errors.UsageError);
    await expect(client.speechToText.jobs.delete({ id })).rejects.toThrow(errors.UsageError);
    await expect(client.soundCleaning.jobs.get(id)).rejects.toThrow(errors.UsageError);
    expect(requests).toEqual([]);
  });

  it('still encodes IDs that only contain dots', async () => {
    const { client, requests } = makeClient(() => ok({ id: JOB_ID, status: 'completed' }));
    await client.textToSpeech.jobs.get('...');
    await client.textToSpeech.jobs.get('a/../b');
    expect(requests.map((r) => r.url.pathname)).toEqual(['/v1/text-to-speech/jobs/...', '/v1/text-to-speech/jobs/a%2F..%2Fb']);
  });

  it.each([
    [OPS.ttsJobsGet, null, 50_000],
    [OPS.sttJobsExport, null, 80_000],
    [OPS.ttsJobsCreate, null, 50_000],
    [OPS.ttsGenerate, null, 260_000], // 240 s to answer: above the 220 s after which the API answers 202
    [OPS.sttJobsCreate, 1000, 190_000],
    [OPS.sttTranscribe, 1000, 670_000],
    [OPS.clean, 100 * 1024 * 1024, 810_000],
    [OPS.clean, null, 910_000],
    [OPS.agentSessionsStart, null, 50_000],
    [OPS.agentsCreate, null, 50_000],
    [OPS.agentsUpdate, null, 50_000],
  ] as const)('derives the attempt deadline for %o', (operation, bytes, expected) => {
    expect(attemptTimeout(operation, bytes)).toBe(expected);
  });
});
