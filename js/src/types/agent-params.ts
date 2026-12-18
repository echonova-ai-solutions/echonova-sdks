/**
 * Request parameters for agent management. Keys are the API's own camelCase names.
 *
 * Leave a field out to keep the agent's current value: only the fields you set are
 * sent. A `null` you put inside a nested object (`settings.limits.concurrencyLimit:
 * null`) is sent as JSON null, which removes that cap. Values the API checks (lengths,
 * ranges, enums) are not checked here.
 */

import type { AgentStatus, GreetingMode } from './agent-models.js';

/** `agents.list()`: one page of agents, last changed first. */
export interface ListAgentsParams {
  /** How many agents to skip. Default 0. */
  offset?: number | undefined;
  /** How many agents per page. */
  limit?: number | undefined;
  /** Without it, every agent that isn't archived is listed. */
  status?: AgentStatus | undefined;
  /** Matches part of the name. */
  q?: string | undefined;
}

/**
 * A voice the agent speaks with, from `agentVoices.list()`, and the language it replies in
 * with it. Mark at most one `isDefault`; with none marked, the first voice is the default.
 * Tuning left out keeps a voice's current value; a new voice starts with the default tuning.
 */
export interface AgentVoiceInput {
  voiceId: string;
  language: 'ar' | 'en' | (string & {});
  isDefault?: boolean | undefined;
  speed?: number | undefined;
  cfg?: number | undefined;
  numSteps?: number | undefined;
  tashkeel?: boolean | undefined;
  expressiveness?: number | undefined;
}

/**
 * A dynamic variable, used as `{{ name }}` in the instructions and the first message.
 * `kind`: `input` is set when a session starts, `state` may change during it, `secret`
 * is set from your server only and reaches tool headers only.
 */
export interface AgentVariableInput {
  name: string;
  kind: 'input' | 'state' | 'secret' | (string & {});
  type: 'string' | 'number' | 'boolean' | 'enum' | (string & {});
  enumValues?: readonly string[] | undefined;
  required?: boolean | undefined;
  default?: string | number | boolean | undefined;
  description?: string | undefined;
}

/** When the agent answers, in minutes after local midnight. Send all three. */
export interface WorkingHoursInput {
  enabled: boolean;
  startMinute: number;
  endMinute: number;
}

/** Limits on voice calls. `null` for `concurrencyLimit` or `dailyLimit` removes that cap. */
export interface CallLimitsInput {
  maxDurationSeconds?: number | undefined;
  idleTimeoutSeconds?: number | undefined;
  concurrencyLimit?: number | null | undefined;
  dailyLimit?: number | null | undefined;
}

/** Limits on chats. `null` for `concurrencyLimit` or `dailyLimit` removes that cap. */
export interface ChatLimitsInput {
  maxDurationSeconds?: number | undefined;
  maxMessages?: number | undefined;
  concurrencyLimit?: number | null | undefined;
  dailyLimit?: number | null | undefined;
}

/** Recording, number reading, time zone, working hours and limits. */
export interface AgentSettingsInput {
  recordCalls?: boolean | undefined;
  normalizeNumbers?: boolean | undefined;
  timeZone?: string | undefined;
  workingHours?: WorkingHoursInput | undefined;
  limits?: CallLimitsInput | undefined;
  chatLimits?: ChatLimitsInput | undefined;
}

/** Answering from knowledge. `topK` and `minSimilarity` left out keep their value. */
export interface AgentRagInput {
  enabled: boolean;
  topK?: number | undefined;
  minSimilarity?: number | undefined;
}

/**
 * Looking things up in your databases. `resourceIds` is the whole list; empty means none.
 * Linking databases also needs Manage tools for the key's creator.
 */
export interface AgentDbToolsInput {
  enabled?: boolean | undefined;
  topK?: number | undefined;
  scoreThreshold?: number | undefined;
  resourceIds?: readonly string[] | undefined;
}

/** What the agent says while a lookup runs or a reply is slow. An empty list uses the default lines. */
export interface AgentFillersInput {
  enabled?: boolean | undefined;
  ack?: readonly string[] | undefined;
  hold?: readonly string[] | undefined;
  think?: readonly string[] | undefined;
  thinkSympathy?: readonly string[] | undefined;
}

/** How callers can cut in while the agent speaks. */
export interface AgentInterruptionInput {
  mode?: 'off' | 'smart' | 'fast' | (string & {}) | undefined;
  minWords?: number | undefined;
  minSpeechSeconds?: number | undefined;
  resumeAfterSeconds?: number | undefined;
  ignoreBackchannels?: boolean | undefined;
  extraIgnoreWords?: readonly string[] | undefined;
}

/** The first seconds of a call: who speaks first and how the opening plays. */
export interface AgentOpeningInput {
  firstSpeaker?: 'agent' | 'caller' | (string & {}) | undefined;
  speakAfterSeconds?: number | undefined;
  instructions?: string | undefined;
  interruptible?: boolean | undefined;
}

/** The face for avatar calls; it replaces the stored one. */
export interface AgentAvatarInput {
  provider: 'anam' | 'tavus' | 'liveavatar' | (string & {});
  avatarId: string;
  avatarModel?: string | undefined;
  videoQuality?: 'very_high' | 'high' | 'medium' | 'low' | (string & {}) | undefined;
}

/** `agents.create()`. `voices` come from `agentVoices.list()` and `llmModel` from `llm.models()`. */
export interface CreateAgentParams {
  name: string;
  systemPrompt: string;
  voices: readonly AgentVoiceInput[];
  llmModel: string;
  description?: string | undefined;
  firstMessage?: string | undefined;
  variables?: readonly AgentVariableInput[] | undefined;
}

/**
 * `agents.update()`: only the fields you set are sent. An empty `description` or
 * `firstMessage` clears it. `variables` and `voices` replace the whole list.
 */
export interface UpdateAgentParams {
  name?: string | undefined;
  description?: string | undefined;
  systemPrompt?: string | undefined;
  firstMessage?: string | undefined;
  greetingMode?: GreetingMode | undefined;
  variables?: readonly AgentVariableInput[] | undefined;
  voices?: readonly AgentVoiceInput[] | undefined;
  llmModel?: string | undefined;
  llmTemperature?: number | undefined;
  llmReasoningEffort?: '' | 'none' | 'minimal' | 'low' | 'medium' | 'high' | 'xhigh' | (string & {}) | undefined;
  settings?: AgentSettingsInput | undefined;
  rag?: AgentRagInput | undefined;
  /** Linking databases also needs Manage tools for the key's creator. */
  dbTools?: AgentDbToolsInput | undefined;
  soundTags?: boolean | undefined;
  fillers?: AgentFillersInput | undefined;
  interruption?: AgentInterruptionInput | undefined;
  opening?: AgentOpeningInput | undefined;
  variablesOnMissing?: 'keep' | 'empty' | 'reject' | (string & {}) | undefined;
  callsOffered?: 'voice' | 'avatar' | 'both' | (string & {}) | undefined;
  avatar?: AgentAvatarInput | undefined;
}

/** `agents.duplicate()`. Without `name` the copy is the original's name with (copy) added. */
export interface DuplicateAgentParams {
  name?: string | undefined;
}

/** `agents.conversations.list()`: one page of conversations, newest first. */
export interface ListConversationsParams {
  /** How many conversations to skip. Default 0. */
  offset?: number | undefined;
  /** How many conversations per page. */
  limit?: number | undefined;
}

/** `agents.conversations.transcript()`: the newest `limit` messages, oldest first within the list. */
export interface TranscriptParams {
  /** How many of the newest messages to return. */
  limit?: number | undefined;
  /**
   * Only messages sent before this ISO 8601 date-time, as text or a `Date`. To read the page
   * before the one you have, pass the `createdAt` of its oldest message. Text goes to the API
   * as given; a `Date` goes as `toISOString()` (UTC).
   */
  before?: string | Date | undefined;
}

/** `agents.testRuns.list()`. */
export interface ListTestRunsParams {
  /** How many of the latest test runs to return. */
  limit?: number | undefined;
}

// --- Knowledge ------------------------------------------------------------------------------

/** `agents.knowledge.addText()`. */
export interface TextKnowledgeParams {
  name: string;
  content: string;
}

/**
 * `agents.knowledge.addWeb()`. `type`: `single_url` (the API's default) reads one page;
 * `website` follows links from it, `depth` links deep and up to `maxUrls` pages. `name` left
 * out uses the URL.
 */
export interface WebKnowledgeParams {
  url: string;
  name?: string | undefined;
  type?: 'single_url' | 'website' | (string & {}) | undefined;
  depth?: number | undefined;
  maxUrls?: number | undefined;
}

/** `agents.knowledge.setRag()`. `topK` and `minSimilarity` left out keep their value. */
export interface RagParams {
  enabled: boolean;
  topK?: number | undefined;
  minSimilarity?: number | undefined;
}

// --- Tools ----------------------------------------------------------------------------------

/** Save the response field `path` (such as `order.status`) into the agent's state variable `variable`. */
export interface ToolAssignmentInput {
  path: string;
  variable: string;
}

/** Where a webhook tool calls: a public https `url` with `{curly}` path placeholders, and its `method`. */
export interface WebhookTargetInput {
  url: string;
  method: 'GET' | 'POST' | 'PUT' | 'PATCH' | 'DELETE' | (string & {});
  timeoutMs?: number | undefined;
}

/**
 * A value a webhook tool sends. `valueType`: `llm` (the model fills it, guided by
 * `description`), `constant` (a fixed, non-secret `constantValue`) or `secret` (a vault
 * `secretId` from `secrets.list()`, header parameters only).
 */
export interface WebhookParamInput {
  location: 'path' | 'query' | 'body' | 'header' | (string & {});
  name: string;
  dataType: 'string' | 'number' | 'boolean' | (string & {});
  required: boolean;
  valueType: 'llm' | 'constant' | 'secret' | (string & {});
  description?: string | undefined;
  constantValue?: string | undefined;
  secretId?: string | undefined;
}

/** The call a webhook tool makes. `connectionId` is an auth connection from `authConnections.list()`. */
export interface WebhookInput {
  target: WebhookTargetInput;
  parameters?: readonly WebhookParamInput[] | undefined;
  connectionId?: string | undefined;
}

/** `tools.createWebhook()`. `name` must be unique in the workspace. */
export interface CreateWebhookToolParams {
  name: string;
  webhook: WebhookInput;
  description?: string | undefined;
}

/**
 * A fixed value for a field the OpenAPI document declares. `target` is `parameter` (give its
 * `location`) or `body`. `valueType` is `constant` (with `constantValue`) or `secret` (with
 * `secretId`, header parameters only).
 */
export interface OperationFieldValueInput {
  target: 'parameter' | 'body' | (string & {});
  name: string;
  valueType: 'constant' | 'secret' | (string & {});
  location?: 'path' | 'query' | 'header' | 'cookie' | (string & {}) | undefined;
  constantValue?: string | undefined;
  secretId?: string | undefined;
}

/** Which auth an operation uses: `inherit` the tool's, `none`, or `connection` with `connectionId`. */
export interface OperationEditAuthInput {
  mode: 'inherit' | 'none' | 'connection' | (string & {});
  connectionId?: string | undefined;
}

/** Changes to one imported operation, by its `name` from `tools.previewOpenApi()`. */
export interface OperationEditInput {
  name: string;
  description?: string | undefined;
  fieldValues?: readonly OperationFieldValueInput[] | undefined;
  auth?: OperationEditAuthInput | undefined;
}

/**
 * `tools.createOpenApi()`. Send exactly one of `spec` or `url`. `spec` is the OpenAPI document
 * as an object, sent as given.
 */
export interface CreateOpenApiToolParams {
  name: string;
  baseUrlOverride: string;
  spec?: Record<string, unknown> | undefined;
  url?: string | undefined;
  description?: string | undefined;
  includeOperations?: readonly string[] | undefined;
  authConnectionId?: string | undefined;
  operationEdits?: readonly OperationEditInput[] | undefined;
}

/** `tools.previewOpenApi()`. Send exactly one of `spec` or `url`. */
export interface OpenApiSourceParams {
  spec?: Record<string, unknown> | undefined;
  url?: string | undefined;
  baseUrlOverride?: string | undefined;
}

// --- Workflow -------------------------------------------------------------------------------

/** `agents.workflow.saveDraft()`. `revision` is the one you last read with `get()` (0 for a new workflow). */
export interface SaveWorkflowDraftParams {
  revision: number;
}

/** `agents.workflow.publish()`. `revision` is the draft revision you checked: if the draft changed since, nothing is published. */
export interface PublishWorkflowParams {
  revision: number;
}

// --- Client tools, greeting presets and variables -------------------------------------------

/**
 * One argument of an agent's client tool, in the API's own field names (camelCase:
 * `enumValues`, unlike a session's `ClientToolParameter`). `value` is a fixed value the model
 * never chooses; it may use `{{ variable }}`.
 */
export interface ClientToolParameterInput {
  name: string;
  type: 'string' | 'number' | 'boolean' | 'enum' | (string & {});
  description?: string | undefined;
  required?: boolean | undefined;
  /** The allowed values, for type `enum`. */
  enumValues?: readonly string[] | undefined;
  value?: string | undefined;
}

/**
 * `agents.clientTools.create()`. `name` must not be used by another of the agent's tools.
 * `timeoutSeconds` is how long the agent waits for the app's answer (1 to 60, 10 by default).
 */
export interface ClientToolParams {
  name: string;
  description: string;
  parameters: readonly ClientToolParameterInput[];
  expectsResponse?: boolean | undefined;
  timeoutSeconds?: number | undefined;
  assignments?: readonly ToolAssignmentInput[] | undefined;
}

/** `agents.clientTools.update()`. `newName` renames the tool (the API's `name` field). Left out, a field keeps its value. */
export interface UpdateClientToolParams {
  newName?: string | undefined;
  description?: string | undefined;
  parameters?: readonly ClientToolParameterInput[] | undefined;
  expectsResponse?: boolean | undefined;
  timeoutSeconds?: number | undefined;
  assignments?: readonly ToolAssignmentInput[] | undefined;
}

/**
 * `agents.greetingPresets.put()`. `texts` is the opening line per language, such as
 * `{ ar: 'أهلا {{ customer_name }}' }`, sent as given.
 */
export interface GreetingPresetParams {
  texts: Readonly<Record<string, string>>;
  isDefault?: boolean | undefined;
}

/** `agents.variables.rename()`: `to` is the new name. */
export interface RenameVariableParams {
  to: string;
}

// --- Agent voices and language models -------------------------------------------------------

/** `agentVoices.list()`. The filters are kept on the next pages. */
export interface ListAgentVoicesParams {
  /** How many voices to skip. Default 0. */
  offset?: number | undefined;
  /** How many voices per page. */
  limit?: number | undefined;
  /** Only voices of this dialect: one the API knows, as the voices themselves name it. */
  dialect?: string | undefined;
  /** Only voices of this gender, such as `female`. */
  gender?: string | undefined;
  /** Matches part of the voice name. */
  q?: string | undefined;
}

/** `llm.estimate()`. */
export interface LlmEstimateParams {
  /** A model ID from `llm.models()`. */
  model: string;
}
