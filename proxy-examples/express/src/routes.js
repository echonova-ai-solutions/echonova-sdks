// The allow-list: the only EchoNova routes the proxy forwards.
//
// These are the speech routes of the public API spec (Text to Speech, Speech to Text and Sound
// Cleaning), and the agent session routes an app needs for a voice call with an agent. A test
// checks this table against spec/openapi.json and spec/asyncapi.json. Delete the rows your app
// doesn't use.
//
// Agent sessions are forwarded only for the agents in ECHONOVA_AGENT_IDS (none by default), and a
// session is only its starter's to read or end. The list of an agent's open sessions holds every
// user's sessions (one workspace key serves them all), so the proxy keeps only the caller's in it.
//
// Deliberately left out: POST /v1/widgets/{publicId}/tickets. Minting a widget ticket is a call
// your own backend makes directly with the API key, never something an app should reach.
//
// Also left out: the three job lists (GET /v1/{text-to-speech,speech-to-text,sound-cleaning}/jobs).
// Every user's calls go upstream with the same workspace key, so a list would show each user every
// other user's jobs. To offer a list in your app, list the jobs your own database records for the
// user (see JobOwners in hooks.js). The single-job routes below are checked against the job's owner.

/** @type {ReadonlyArray<readonly [string, string]>} */
export const REST_ROUTES = Object.freeze([
  ['POST', '/v1/text-to-speech'],
  ['POST', '/v1/text-to-speech/sync'],
  ['GET', '/v1/text-to-speech/voices'],
  ['GET', '/v1/text-to-speech/jobs/{jobId}'],
  ['DELETE', '/v1/text-to-speech/jobs/{jobId}'],
  ['POST', '/v1/speech-to-text'],
  ['POST', '/v1/speech-to-text/sync'],
  ['GET', '/v1/speech-to-text/jobs/{jobId}'],
  ['DELETE', '/v1/speech-to-text/jobs/{jobId}'],
  ['GET', '/v1/speech-to-text/jobs/{jobId}/export'],
  ['POST', '/v1/sound-cleaning'],
  ['GET', '/v1/sound-cleaning/jobs/{jobId}'],
  ['DELETE', '/v1/sound-cleaning/jobs/{jobId}'],
  ['POST', '/v1/agents/{agentId}/sessions'],
  ['GET', '/v1/agents/{agentId}/sessions'],
  ['GET', '/v1/agents/{agentId}/sessions/{sessionId}'],
  ['POST', '/v1/agents/{agentId}/sessions/{sessionId}/end'],
]);

/**
 * Starting a session answers its id (data.id), which the proxy records as the calling user's, and
 * the room token, which goes to that user's app only.
 */
export const SESSION_START_ROUTE = 'POST /v1/agents/{agentId}/sessions';

/**
 * Listing an agent's open sessions answers every user's (data is a list of sessions, each with its id).
 * The proxy relays only the sessions recorded as the calling user's, so an app can find a session it lost.
 */
export const SESSION_LIST_ROUTE = 'GET /v1/agents/{agentId}/sessions';

/** The owner records of agent sessions live next to the jobs', under this name. */
export const AGENT_SESSIONS = 'agent-sessions';

/**
 * The start-session fields an app may send; a start with any other field is refused. Remove the
 * ones your backend should decide: an app user can send any value here. Left out on purpose:
 * draft_workflow (testing) and call_type (avatar calls cost more).
 * @type {ReadonlySet<string>}
 */
export const SESSION_START_FIELDS = new Set([
  'channel',
  'language',
  'variables',
  'first_message',
  'idle_timeout_seconds',
  'max_pause_seconds',
  'client_tools',
]);

/**
 * The agent variables an app may set in `variables`; none by default. Your backend should set the ones that
 * say who the user is (a customer id a tool acts on, say) from its own sign-in, never take them from the app:
 * an app user can send any value. Names starting with `secret__` are refused even when listed.
 * An app may use only these in `{{ name }}` too, or it could read the agent's other variables.
 * @type {ReadonlySet<string>}
 */
export const APP_VARIABLES = new Set([]);

/** Variables with this prefix hold secrets for your tools: only your backend may set them. */
export const SECRET_VARIABLE_PREFIX = 'secret__';

/** A start-session body is a small JSON object; client tool definitions are its largest part. */
export const MAX_SESSION_START_BODY = 64 * 1024;

const NOT_AN_OBJECT = 'The request body must be a JSON object';

export const AGENT_NOT_FOUND = 'Agent not found';
export const SESSION_NOT_FOUND = 'Session not found';

/**
 * Routes whose successful answer creates a job (data.jobId, or data.id for a Sound Cleaning job that
 * finished in the call). The proxy records the job as the calling user's.
 * @type {ReadonlySet<string>}
 */
export const JOB_CREATING_ROUTES = new Set([
  'POST /v1/text-to-speech',
  'POST /v1/text-to-speech/sync',
  'POST /v1/speech-to-text',
  'POST /v1/speech-to-text/sync',
  'POST /v1/sound-cleaning',
]);

// The streams whose session.started and session.saved messages carry the job id of the session.
export const JOB_CREATING_STREAMS = new Set(['/v1/speech-to-text/stream', '/v1/speech-to-text/stream/live']);

// What the API answers for an unknown job. The proxy answers the same for another user's job, so a
// caller can't tell whether the id exists.
/** @type {Readonly<Record<string, string>>} */
export const JOB_NOT_FOUND = Object.freeze({
  'text-to-speech': 'TTS Job not found',
  'speech-to-text': 'STT Job not found',
  'sound-cleaning': 'Clean Job not found',
});

/**
 * WebSocket streams, with the query parameters forwarded upstream (everything else is dropped).
 * @type {Readonly<Record<string, readonly string[]>>}
 */
export const STREAM_ROUTES = Object.freeze({
  '/v1/text-to-speech/stream': [],
  '/v1/speech-to-text/stream': ['sample_rate', 'language', 'encoding'],
  '/v1/speech-to-text/stream/live': ['sample_rate', 'language', 'encoding'],
});

/** @param {string} path */
export function isStreamRoute(path) {
  return Object.hasOwn(STREAM_ROUTES, path);
}

// A path parameter is one plain segment. Anything else (percent-encoding, dots, slashes)
// doesn't match, so a crafted ID can never steer the request to another upstream path.
const PARAM = '[A-Za-z0-9_-]{1,128}';
const JOB_ID = new RegExp(`^${PARAM}$`);

/**
 * The product of a speech route: 'text-to-speech' for /v1/text-to-speech/jobs/{jobId}.
 * @param {string} path
 */
export function productOf(path) {
  return path.split('/')[2] ?? '';
}

/**
 * The job a matched route acts on, or null for a route that isn't about one job.
 * @param {string} template
 * @param {string} path the concrete path the template matched
 */
export function jobIdOf(template, path) {
  return template.includes('{jobId}') ? (path.split('/')[4] ?? null) : null;
}

/**
 * The agent an agent session route is for, or null for any other route.
 * @param {string} template
 * @param {string} path the concrete path the template matched
 */
export function agentIdOf(template, path) {
  return template.startsWith('/v1/agents/') ? (path.split('/')[3] ?? null) : null;
}

/**
 * The session a matched route acts on, or null for a route that isn't about one session.
 * @param {string} template
 * @param {string} path the concrete path the template matched
 */
export function sessionIdOf(template, path) {
  return template.includes('{sessionId}') ? (path.split('/')[5] ?? null) : null;
}

/**
 * The start-session body to send upstream, or why it is refused.
 * @param {Buffer} body
 * @returns {{ body: Buffer } | { error: string }}
 */
export function sessionStartBody(body) {
  const text = body.toString('utf8');
  if (!text.trim()) return { body: Buffer.from('{}') };
  let request;
  try {
    request = JSON.parse(text);
  } catch {
    return { error: NOT_AN_OBJECT };
  }
  if (request === null || typeof request !== 'object' || Array.isArray(request)) return { error: NOT_AN_OBJECT };
  const refused = Object.keys(request).find((name) => !SESSION_START_FIELDS.has(name));
  if (refused !== undefined) return { error: `${refused.slice(0, 64)} can't be set from the app` };
  const variables = request.variables;
  const names = variables !== null && typeof variables === 'object' ? Object.keys(variables) : [];
  const refusedVariable = names.find((name) => !APP_VARIABLES.has(name) || name.startsWith(SECRET_VARIABLE_PREFIX));
  if (refusedVariable !== undefined)
    return { error: `variables.${refusedVariable.slice(0, 64)} can't be set from the app` };
  // Serialised again, so upstream reads exactly the object checked here.
  const checked = JSON.stringify(request);
  // The API fills {{ name }} with the agent's own variables, and the app sees the result. Only this plain
  // form is allowed: the default text of {{ name | default: "..." }} could complete another placeholder.
  for (const [, name] of checked.matchAll(/\{\{(?: *(\w+) *\}\})?/g)) {
    if (!name || !APP_VARIABLES.has(name) || name.startsWith(SECRET_VARIABLE_PREFIX)) {
      return { error: "{{ }} placeholders can't be set from the app" };
    }
  }
  return { body: Buffer.from(checked) };
}

/**
 * A job id the proxy can record: one that its job routes would match.
 * @param {unknown} id
 * @returns {id is string}
 */
export function isJobId(id) {
  return typeof id === 'string' && JOB_ID.test(id);
}

/**
 * The job a job-creating answer names, or null.
 * @param {Buffer} body
 */
export function createdJobId(body) {
  let data;
  try {
    data = JSON.parse(body.toString('utf8'))?.data;
  } catch {
    return null;
  }
  const id = data?.jobId ?? data?.id;
  return isJobId(id) ? id : null;
}

/**
 * A session-list answer and its sessions (its data), or null for any other shape.
 * @param {Buffer} body
 * @returns {{ answer: Record<string, unknown>, sessions: unknown[] } | null}
 */
export function sessionList(body) {
  let answer;
  try {
    answer = JSON.parse(body.toString('utf8'));
  } catch {
    return null;
  }
  if (answer === null || typeof answer !== 'object' || Array.isArray(answer) || !Array.isArray(answer.data)) {
    return null;
  }
  return { answer, sessions: answer.data };
}

/**
 * The job id in a Speech to Text stream's session.started or session.saved message, or null.
 * @param {Buffer} frame a text frame from EchoNova
 */
export function sessionJobId(frame) {
  if (frame.length > 64 * 1024 || !frame.includes('"session.')) return null;
  let message;
  try {
    message = JSON.parse(frame.toString('utf8'));
  } catch {
    return null;
  }
  if (message?.type !== 'session.started' && message?.type !== 'session.saved') return null;
  return isJobId(message.jobId) ? message.jobId : null;
}

/** @param {string} template */
function compile(template) {
  const body = template
    .split(/(\{[A-Za-z]+\})/)
    .map((part) => (part.startsWith('{') ? PARAM : part.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')))
    .join('');
  return new RegExp(`^${body}$`);
}

const PATTERNS = REST_ROUTES.map(([method, template]) => ({ method, template, pattern: compile(template) }));

/**
 * Match a raw (still percent-encoded) path such as /v1/text-to-speech/sync.
 * @param {string} method
 * @param {string} path
 * @returns {{ template: string | null, allowed: string[] }} allowed is empty when the path is unknown
 */
export function matchRest(method, path) {
  /** @type {string[]} */
  const allowed = [];
  let template = null;
  for (const route of PATTERNS) {
    if (route.pattern.test(path)) {
      allowed.push(route.method);
      if (route.method === method) template = route.template;
    }
  }
  return { template, allowed };
}
