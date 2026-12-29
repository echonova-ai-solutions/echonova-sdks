/**
 * Every REST operation the SDK calls, with its default timeouts.
 *
 * `name` is the SDK method as in `spec/mapping.json`. It also names the
 * operation's rate-limit bucket: the API counts requests per key per endpoint.
 *
 * `write` and `read` are the per-phase timeouts (seconds) shared by every
 * EchoNova SDK. `fetch` only has a total deadline per attempt, so this SDK
 * derives one from them: connect + upload + read (`attemptTimeout`).
 */

import { UsageError } from '../errors.js';

export interface Operation {
  readonly name: string;
  readonly method: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE';
  readonly path: string;
  readonly write: number;
  readonly read: number;
  /** The request carries an audio upload. */
  readonly upload?: boolean;
  /** The response body holds a secret (a ticket, a token or a signed link): never copy it into an error. */
  readonly sensitive?: boolean;
  /** The operation accepts an `Idempotency-Key` (ADR 0014): every call sends one. */
  readonly idempotencyKey?: boolean;
}

const op = (
  name: string,
  method: Operation['method'],
  path: string,
  write = 10,
  read = 30,
  flags: { upload?: boolean; sensitive?: boolean; idempotencyKey?: boolean } = {},
): Operation => ({ name, method, path, write, read, ...flags });

const TTS = '/v1/text-to-speech';
const STT = '/v1/speech-to-text';
const CLEAN = '/v1/sound-cleaning';
const AGENTS = '/v1/agents';
const AGENT_SESSIONS = '/v1/agents/{agentId}/sessions';
const AGENT_CONVERSATIONS = '/v1/agents/{agentId}/conversations';
const AGENT_TEST_RUNS = '/v1/agents/{agentId}/test-runs';
const AGENT_TOOLS = '/v1/agents/{agentId}/tools';
const AGENT_WORKFLOW = '/v1/agents/{agentId}/workflow';
const AGENT_CLIENT_TOOLS = '/v1/agents/{agentId}/client-tools';
const AGENT_GREETING_PRESETS = '/v1/agents/{agentId}/greeting-presets';
const TOOLS = '/v1/tools';
const upload = { upload: true };
const sensitive = { sensitive: true };
const idempotencyKey = { idempotencyKey: true };

export const OPS = {
  // 240 s to answer: above the 220 s after which the API answers 202 Processing (ADR 0014).
  ttsGenerate: op('textToSpeech.generate', 'POST', `${TTS}/sync`, 10, 240, idempotencyKey),
  ttsJobsCreate: op('textToSpeech.jobs.create', 'POST', TTS, 10, 30, idempotencyKey),
  ttsVoicesList: op('textToSpeech.voices.list', 'GET', `${TTS}/voices`),
  ttsJobsList: op('textToSpeech.jobs.list', 'GET', `${TTS}/jobs`),
  ttsJobsGet: op('textToSpeech.jobs.get', 'GET', `${TTS}/jobs/{jobId}`),
  ttsJobsDelete: op('textToSpeech.jobs.delete', 'DELETE', `${TTS}/jobs/{jobId}`),
  ttsCreateStreamToken: op('textToSpeech.createStreamToken', 'POST', `${TTS}/stream-tokens`, 10, 30, sensitive),

  sttTranscribe: op('speechToText.transcribe', 'POST', `${STT}/sync`, 60, 600, { ...upload, ...idempotencyKey }),
  sttJobsCreate: op('speechToText.jobs.create', 'POST', STT, 60, 120, { ...upload, ...idempotencyKey }),
  sttJobsList: op('speechToText.jobs.list', 'GET', `${STT}/jobs`),
  sttJobsGet: op('speechToText.jobs.get', 'GET', `${STT}/jobs/{jobId}`),
  sttJobsDelete: op('speechToText.jobs.delete', 'DELETE', `${STT}/jobs/{jobId}`),
  sttJobsExport: op('speechToText.jobs.export', 'GET', `${STT}/jobs/{jobId}/export`, 10, 60),
  sttCreateStreamToken: op('speechToText.createStreamToken', 'POST', `${STT}/stream-tokens`, 10, 30, sensitive),

  clean: op('soundCleaning.clean', 'POST', CLEAN, 60, 600, { ...upload, ...idempotencyKey }),
  cleanJobsList: op('soundCleaning.jobs.list', 'GET', `${CLEAN}/jobs`),
  cleanJobsGet: op('soundCleaning.jobs.get', 'GET', `${CLEAN}/jobs/{jobId}`),
  cleanJobsDelete: op('soundCleaning.jobs.delete', 'DELETE', `${CLEAN}/jobs/{jobId}`),

  widgetsCreateTicket: op('widgets.createTicket', 'POST', '/v1/widgets/{publicId}/tickets', 10, 30, sensitive),

  agentSessionsStart: op('agents.sessions.start', 'POST', AGENT_SESSIONS, 10, 30, { ...sensitive, ...idempotencyKey }),
  agentSessionsList: op('agents.sessions.list', 'GET', AGENT_SESSIONS),
  agentSessionsGet: op('agents.sessions.get', 'GET', `${AGENT_SESSIONS}/{sessionId}`),
  agentSessionsEnd: op('agents.sessions.end', 'POST', `${AGENT_SESSIONS}/{sessionId}/end`),

  agentsList: op('agents.list', 'GET', AGENTS),
  agentsCreate: op('agents.create', 'POST', AGENTS, 10, 30, idempotencyKey),
  agentsCompare: op('agents.compare', 'GET', `${AGENTS}/compare`),
  agentsGet: op('agents.get', 'GET', `${AGENTS}/{agentId}`),
  agentsUpdate: op('agents.update', 'PATCH', `${AGENTS}/{agentId}`),
  agentsDuplicate: op('agents.duplicate', 'POST', `${AGENTS}/{agentId}/duplicate`, 10, 30, idempotencyKey),
  agentsArchive: op('agents.archive', 'POST', `${AGENTS}/{agentId}/archive`),
  agentsRestore: op('agents.restore', 'POST', `${AGENTS}/{agentId}/restore`),
  agentConversationsList: op('agents.conversations.list', 'GET', AGENT_CONVERSATIONS),
  agentConversationsGet: op('agents.conversations.get', 'GET', `${AGENT_CONVERSATIONS}/{sessionId}`),
  agentConversationsTranscript: op('agents.conversations.transcript', 'GET', `${AGENT_CONVERSATIONS}/{sessionId}/transcript`),
  // The signed recording link is a credential.
  agentConversationsRecording: op('agents.conversations.recording', 'GET', `${AGENT_CONVERSATIONS}/{sessionId}/recording`, 10, 30, sensitive),
  agentTestRunsList: op('agents.testRuns.list', 'GET', AGENT_TEST_RUNS),
  agentTestRunsGet: op('agents.testRuns.get', 'GET', `${AGENT_TEST_RUNS}/{testRunId}`),
  agentKnowledgeList: op('agents.knowledge.list', 'GET', `${AGENTS}/{agentId}/knowledge`),
  agentKnowledgeAddText: op('agents.knowledge.addText', 'POST', `${AGENTS}/{agentId}/knowledge/text`),
  agentKnowledgeAddWeb: op('agents.knowledge.addWeb', 'POST', `${AGENTS}/{agentId}/knowledge/web`),
  agentKnowledgeSetRag: op('agents.knowledge.setRag', 'PATCH', `${AGENTS}/{agentId}/rag`),
  agentToolsList: op('agents.tools.list', 'GET', AGENT_TOOLS),
  agentToolsAttach: op('agents.tools.attach', 'POST', `${AGENT_TOOLS}/attach`),
  agentToolsDetach: op('agents.tools.detach', 'POST', `${AGENT_TOOLS}/detach`),
  agentToolsSetAssignments: op('agents.tools.setAssignments', 'PUT', `${AGENT_TOOLS}/{toolId}/assignments`),
  agentWorkflowGet: op('agents.workflow.get', 'GET', AGENT_WORKFLOW),
  agentWorkflowSaveDraft: op('agents.workflow.saveDraft', 'PUT', `${AGENT_WORKFLOW}/draft`),
  agentWorkflowPublish: op('agents.workflow.publish', 'POST', `${AGENT_WORKFLOW}/publish`),
  agentWorkflowDiscard: op('agents.workflow.discard', 'POST', `${AGENT_WORKFLOW}/discard`),
  agentWorkflowRemove: op('agents.workflow.remove', 'DELETE', AGENT_WORKFLOW),
  agentClientToolsList: op('agents.clientTools.list', 'GET', AGENT_CLIENT_TOOLS),
  agentClientToolsCreate: op('agents.clientTools.create', 'POST', AGENT_CLIENT_TOOLS),
  agentClientToolsUpdate: op('agents.clientTools.update', 'PATCH', `${AGENT_CLIENT_TOOLS}/{name}`),
  agentClientToolsRemove: op('agents.clientTools.remove', 'DELETE', `${AGENT_CLIENT_TOOLS}/{name}`),
  agentGreetingPresetsList: op('agents.greetingPresets.list', 'GET', AGENT_GREETING_PRESETS),
  agentGreetingPresetsPut: op('agents.greetingPresets.put', 'PUT', `${AGENT_GREETING_PRESETS}/{key}`),
  agentGreetingPresetsRemove: op('agents.greetingPresets.remove', 'DELETE', `${AGENT_GREETING_PRESETS}/{key}`),
  agentVariablesUsage: op('agents.variables.usage', 'GET', `${AGENTS}/{agentId}/variable-usage`),
  agentVariablesRename: op('agents.variables.rename', 'POST', `${AGENTS}/{agentId}/variables/{name}/rename`),
  agentWidgetGet: op('agents.widget.get', 'GET', `${AGENTS}/{agentId}/widget`),
  agentVoicesList: op('agentVoices.list', 'GET', '/v1/agent-voices'),
  llmModels: op('llm.models', 'GET', '/v1/llm/models'),
  llmEstimate: op('llm.estimate', 'GET', '/v1/llm/estimate'),

  toolsList: op('tools.list', 'GET', TOOLS),
  toolsGet: op('tools.get', 'GET', `${TOOLS}/{toolId}`),
  toolsCreateWebhook: op('tools.createWebhook', 'POST', `${TOOLS}/webhook`, 10, 30, idempotencyKey),
  toolsCreateOpenApi: op('tools.createOpenApi', 'POST', `${TOOLS}/openapi`, 10, 30, idempotencyKey),
  toolsPreviewOpenApi: op('tools.previewOpenApi', 'POST', `${TOOLS}/openapi/preview`),
  secretsList: op('secrets.list', 'GET', '/v1/secrets'),
  authConnectionsList: op('authConnections.list', 'GET', '/v1/auth-connections'),
} as const satisfies Record<string, Operation>;

export const CONNECT_TIMEOUT_SECONDS = 10;
/** The slowest upload the SDK plans for: about 4.2 Mbit/s, which sends 150 MiB in 300 s. */
export const MIN_UPLOAD_BYTES_PER_SECOND = 512 * 1024;
/** The server stops waiting for an upload body after this long. */
export const MAX_UPLOAD_SECONDS = 300;

/**
 * The default deadline for one attempt, in milliseconds: connect, then the
 * upload (scaled by its size, between `write` and 300 s), then the read.
 * An upload of unknown size (a stream) gets the full 300 s.
 */
export function attemptTimeout(operation: Operation, uploadBytes?: number | null): number {
  let upload = operation.write;
  if (operation.upload) {
    const needed = uploadBytes == null ? MAX_UPLOAD_SECONDS : uploadBytes / MIN_UPLOAD_BYTES_PER_SECOND;
    upload = Math.min(MAX_UPLOAD_SECONDS, Math.max(operation.write, Math.ceil(needed)));
  }
  return (CONNECT_TIMEOUT_SECONDS + upload + operation.read) * 1000;
}

/**
 * Fill `{name}` placeholders, percent-encoding each value. `encodeURIComponent`
 * keeps "." and "..", which the URL parser would resolve into another route
 * (`/sessions/../x` is `/x`), so those are refused, like an empty value.
 */
export function buildPath(path: string, params: Readonly<Record<string, string>> = {}): string {
  return path.replace(/\{(\w+)\}/g, (_, name: string) => {
    const value = params[name];
    if (value === undefined) throw new TypeError(`missing path parameter ${name}`);
    if (value === '' || value === '.' || value === '..') {
      throw new UsageError(`${name} must be an ID, not ${JSON.stringify(value)}`);
    }
    return encodeURIComponent(value);
  });
}
