/**
 * Response models for agent management.
 *
 * Like the other models, they mirror the API's JSON field for field: the API
 * reference applies as written, and fields this SDK version doesn't know yet are
 * kept on the object as received. Enum values (`status`, `greetingMode`, `kind`,
 * ...) are open: expect values added later.
 */

import type { APIResult } from './models.js';

/** `active` or `archived`. */
export type AgentStatus = 'active' | 'archived' | (string & {});
/** `text` speaks `firstMessage`, `generated` lets the agent write its opening line, `none` waits for the caller. */
export type GreetingMode = 'text' | 'generated' | 'none' | (string & {});

// --- Parts of an agent ----------------------------------------------------------------------

/** The agent's default voice. `name` is null when the voice is gone. */
export interface AgentVoiceRef {
  id: string;
  name: string | null;
}

/** The language model the agent thinks with. `reasoningEffort` is null for the model's default. */
export interface AgentLlm {
  provider: string;
  model: string;
  temperature: number;
  reasoningEffort: string | null;
}

/** The first seconds of a call. */
export interface AgentOpening {
  firstSpeaker: 'agent' | 'caller' | (string & {});
  speakAfterSeconds: number;
  instructions: string;
  interruptible: boolean;
}

/**
 * A saved opening line, per language in `texts`. Inside an `Agent` it carries no `requestId`;
 * the `agents.greetingPresets` calls return `GreetingPreset & APIResult`.
 */
export interface GreetingPreset {
  key: string;
  texts: Record<string, string>;
  isDefault?: boolean;
}

/** A dynamic variable. A `secret` variable never has a `default`. */
export interface AgentVariable {
  name: string;
  kind: 'input' | 'state' | 'secret' | (string & {});
  type: 'string' | 'number' | 'boolean' | 'enum' | (string & {});
  enumValues?: string[];
  required?: boolean;
  default?: string | number | boolean;
  description?: string;
}

/** Something worth a look, never an error, such as a `{{ name }}` that isn't declared. */
export interface VariableWarning {
  code: 'undefined_variable' | 'unused_variable' | 'state_inline' | (string & {});
  variable: string;
  where: string;
}

/** A voice the agent speaks with, and its tuning. */
export interface AgentVoiceSettings {
  voiceId: string;
  language: string;
  isDefault: boolean;
  speed: number;
  cfg: number;
  numSteps: number;
  tashkeel: boolean;
  expressiveness: number;
}

/** When the agent answers, in minutes after local midnight. */
export interface WorkingHours {
  enabled: boolean;
  startMinute: number;
  endMinute: number;
}

/** Limits on voice calls. A null limit is no cap. */
export interface CallLimits {
  maxDurationSeconds: number;
  idleTimeoutSeconds: number;
  concurrencyLimit: number | null;
  dailyLimit: number | null;
}

/** Limits on chats. A null limit is no cap. */
export interface ChatLimits {
  maxDurationSeconds: number;
  maxMessages: number;
  concurrencyLimit: number | null;
  dailyLimit: number | null;
}

/** Call settings: recording, number reading, working hours and limits. */
export interface AgentSettings {
  recordCalls: boolean;
  normalizeNumbers: boolean;
  timeZone: string;
  workingHours: WorkingHours;
  limits: CallLimits;
  chatLimits: ChatLimits;
}

/** How the agent answers from its knowledge. */
export interface AgentRag {
  enabled: boolean;
  topK: number;
  minSimilarity: number;
}

/** How the agent looks things up in your databases. An empty `resourceIds` means none. */
export interface AgentDbTools {
  enabled: boolean;
  topK: number;
  scoreThreshold: number;
  resourceIds: string[];
}

/** What the agent says while a lookup runs or a reply is slow. An empty list uses the default lines. */
export interface AgentFillers {
  enabled: boolean;
  ack: string[];
  hold: string[];
  think: string[];
  thinkSympathy: string[];
}

/** How callers can cut in while the agent speaks. */
export interface AgentInterruption {
  mode: 'off' | 'smart' | 'fast' | (string & {});
  minWords: number;
  minSpeechSeconds: number;
  resumeAfterSeconds: number;
  ignoreBackchannels: boolean;
  extraIgnoreWords: string[];
}

/** The face for avatar calls. `avatarModel` and `videoQuality` are null for the provider's default. */
export interface AgentAvatar {
  provider: 'anam' | 'tavus' | 'liveavatar' | (string & {});
  avatarId: string;
  avatarModel: string | null;
  videoQuality: 'very_high' | 'high' | 'medium' | 'low' | (string & {}) | null;
}

/** The workflow state. `agents.workflow.get()` has the document. */
export interface AgentWorkflowSummary {
  published: boolean;
  needsAttention: boolean;
}

/** A workspace member. A change made with an API key names the member who created the key. */
export interface UserRef {
  id: string;
  name: string;
}

// --- Agents ---------------------------------------------------------------------------------

/** An agent in `agents.list()`. `get()` returns the full `Agent`. `voice` and `dialect` are the default voice's, or null. */
export interface AgentSummary extends APIResult {
  id: string;
  name: string;
  description: string | null;
  status: AgentStatus;
  voice: AgentVoiceRef | null;
  dialect: string | null;
  llm: AgentLlm;
  channelsCount: number;
  sessionsCount: number;
  /** ISO 8601 date-time. */
  updatedAt: string;
}

/**
 * An agent with all its settings. `firstMessage` is null when the agent writes its own
 * opening line. `workflow` and `avatar` are null when there is none.
 */
export interface Agent extends AgentSummary {
  firstMessage: string | null;
  greetingMode: GreetingMode;
  opening: AgentOpening;
  greetingPresets: GreetingPreset[];
  systemPrompt: string;
  variables: AgentVariable[];
  variablesOnMissing: 'keep' | 'empty' | 'reject' | (string & {});
  variableWarnings: VariableWarning[];
  voices: AgentVoiceSettings[];
  settings: AgentSettings;
  rag: AgentRag;
  dbTools: AgentDbTools;
  soundTags: boolean;
  fillers: AgentFillers;
  interruption: AgentInterruption;
  callsOffered: 'voice' | 'avatar' | 'both' | (string & {});
  avatar: AgentAvatar | null;
  workflow: AgentWorkflowSummary | null;
  knowledgeCount: number;
  toolsCount: number;
  createdBy: UserRef;
  lastModifiedBy: UserRef;
  /** ISO 8601 date-time. */
  createdAt: string;
}

/** An agent's numbers for the last 30 days. `resolvedPct` (0 to 100) is null with no conversations. */
export interface AgentOverview {
  voiceCalls: number;
  textConversations: number;
  uniqueCustomers: number;
  resolvedPct: number | null;
  avgCallDurationSeconds: number;
  creditsUsedThisMonth: number;
  replyP50Ms: number | null;
  replyP95Ms: number | null;
}

/**
 * The result of `agents.compare()`: the agents in the order you sent, and `overview` keyed
 * by agent ID. The API keys `overview` by the agent ID in lower case. Only the comparison
 * itself carries `requestId`.
 */
export interface AgentComparison extends APIResult {
  agents: Agent[];
  overview: Record<string, AgentOverview>;
}

// --- Conversations and test runs ------------------------------------------------------------

/** `open`, `resolved` or `failed`. */
export type ConversationStatus = 'open' | 'resolved' | 'failed' | (string & {});

/** A tag a conversation carries. */
export interface ConversationTag {
  id: string;
  name: string;
}

/** The workflow a conversation ran. `draft` is true for the unpublished draft. `summary` (the path it took) is null until the call ends. */
export interface ConversationWorkflow {
  version: number;
  draft: boolean;
  summary: Record<string, unknown> | null;
}

/**
 * A conversation in `agents.conversations.list()`. `get()` returns the full `ConversationDetail`.
 * `channel` is where it happened, such as `web_chat` or `sip_trunk`. `durationMs` is null while
 * it is open.
 */
export interface Conversation extends APIResult {
  id: string;
  channel: string;
  status: ConversationStatus;
  /** ISO 8601 date-time. */
  startedAt: string;
  durationMs: number | null;
  rating: number | null;
  summary: string | null;
}

/**
 * A conversation with its numbers, variables and tags. `startVariables` and `finalVariables`
 * never show `secret__` values. `endReason` is open (`end_call`, `user_left`, `idle_timeout`,
 * ...) and null while the conversation is open. `credits` and `llmCredits` are null when not
 * measured.
 */
export interface ConversationDetail extends Conversation {
  startVariables: Record<string, string | number | boolean>;
  finalVariables: Record<string, string | number | boolean> | null;
  closeReason: string | null;
  turns: number | null;
  toolsUsed: string[];
  credits: number | null;
  /** ISO 8601 date-time, or null while open. */
  endedAt: string | null;
  endReason: string | null;
  messageCount: number;
  avgResponseMs: number | null;
  toolCalls: number;
  llmCredits: number | null;
  language: string | null;
  dialect: string | null;
  tags: ConversationTag[];
  workflow: ConversationWorkflow | null;
  ratingComment: string | null;
  widgetOrigin: string | null;
  customerName: string | null;
  contactId: string | null;
}

/** Where a message sits in the call recording, in milliseconds. */
export interface MessageAudio {
  startMs: number | null;
  endMs: number | null;
}

/**
 * A client tool the agent called on a turn. `outcome` is open: `ok`, `sent`, `timeout`,
 * `unavailable`, `error`. `arguments` and `result` are text, cut to 1 KiB.
 */
export interface ClientToolCall {
  name: string;
  outcome: 'ok' | 'sent' | 'timeout' | 'unavailable' | 'error' | (string & {});
  durationMs?: number;
  arguments?: string;
  result?: string;
}

/**
 * One message of a conversation or test run. `direction` is `inbound` (customer) or
 * `outbound` (agent); `sender` is `customer` or `bot`. `type` is open (`text`, `card`, ...).
 * `audio` is null without a recording; `workflow` is null when the agent ran without one;
 * `variables` never show `secret__` values.
 */
export interface Message extends APIResult {
  id: string;
  direction: 'inbound' | 'outbound' | (string & {});
  sender: 'customer' | 'bot' | (string & {});
  text: string;
  /** ISO 8601 date-time: pass the oldest one you have as the transcript's `before`. */
  createdAt: string;
  type: string;
  status: string;
  latencyMs: number | null;
  brainMs: number | null;
  credits: number | null;
  llmCredits: number | null;
  tag: string | null;
  audio: MessageAudio | null;
  workflow: Record<string, unknown> | null;
  variables: Record<string, string | number | boolean> | null;
  clientTools: ClientToolCall[];
}

/**
 * A signed link to a call recording. It stops working at `expiresAt`, 15 minutes after you
 * asked. `url` is a credential: `console.log` shows it as `[secret]`, so don't log or store it.
 */
export interface RecordingLink extends APIResult {
  url: string;
  /** ISO 8601 date-time. */
  expiresAt: string;
  format: string | null;
  durationMs: number | null;
}

/**
 * A test run of an agent. `kind` is `chat` or `voice`; `status` is `running`, `passed`,
 * `failed` or `incomplete` (open: expect new ones). `endedAt`, the reply times and
 * `plannedTurns` are absent until they apply.
 */
export interface TestRun extends APIResult {
  id: string;
  kind: 'chat' | 'voice' | (string & {});
  status: 'running' | 'passed' | 'failed' | 'incomplete' | (string & {});
  /** ISO 8601 date-time. */
  startedAt: string;
  /** ISO 8601 date-time. */
  endedAt?: string;
  latencyMs?: number;
  replyP50Ms?: number;
  replyP95Ms?: number;
  turns: number;
  toolsTriggered: number;
  toolsTotal?: number;
  plannedTurns?: number;
}

/** A test run with its `messages`, oldest first. Only the test run itself carries `requestId`. */
export interface TestRunDetail extends TestRun {
  messages: Omit<Message, 'requestId'>[];
}

// --- Knowledge ------------------------------------------------------------------------------

/**
 * A knowledge folder or source the agent answers from. `kind` is `folder`, `file` or `web`; a
 * web source's `name` shows its host and path only. `status` is the source's indexing status
 * (`pending`, `crawling`, `processing`, `ready`, `failed`, ...; open: expect new ones), and null
 * for a folder.
 */
export interface KnowledgeItem extends APIResult {
  id: string;
  name: string;
  kind: 'file' | 'web' | 'folder' | (string & {});
  status:
    | 'uploading'
    | 'uploaded'
    | 'pending'
    | 'crawling'
    | 'processing'
    | 'ready'
    | 'failed'
    | 'deleting'
    | (string & {})
    | null;
}

/** How the agent answers from its knowledge, as `agents.knowledge.setRag()` saved it. */
export interface RagSettings extends AgentRag, APIResult {}

// --- Tools on an agent ----------------------------------------------------------------------

/**
 * A built-in tool and whether the agent can use it. `key` is open: `web_search`,
 * `dialect_detection`, `end_conversation`, `transfer_to_human`, ...
 */
export interface SystemTool {
  key: 'web_search' | 'dialect_detection' | 'end_conversation' | 'transfer_to_human' | (string & {});
  name: string;
  enabled: boolean;
}

/** A response field (`path`, such as `order.status`) saved into the state variable `variable`. */
export interface ToolAssignment {
  path: string;
  variable: string;
}

/** `webhook`, `openapi` or `integration` (open: expect new ones). */
export type ToolType = 'webhook' | 'integration' | 'openapi' | (string & {});

/**
 * A workspace tool attached to the agent. Its URL and credentials are never shown here.
 * `assignments` are the response fields this agent saves into its state variables after the
 * tool's successful call.
 */
export interface AttachedTool {
  id: string;
  name: string;
  type: ToolType;
  description: string | null;
  assignments: ToolAssignment[];
}

/** The agent's tools: the built-in ones (`system`) and the workspace tools attached to it (`attached`). */
export interface AgentToolList extends APIResult {
  system: SystemTool[];
  attached: AttachedTool[];
}

// --- Workspace tools, secrets and auth connections ------------------------------------------

/**
 * A value a webhook tool sends. `valueType` is `llm`, `constant` or `secret`. Constant values
 * are never returned. `secretId` is set when `valueType` is `secret`.
 */
export interface ToolWebhookParam {
  location: string;
  name: string;
  dataType: string;
  required: boolean;
  description: string | null;
  valueType: string;
  secretId: string | null;
}

/** The call a webhook tool makes. `timeoutMs` is null for the default; `connectionId` null for no auth. */
export interface ToolWebhook {
  url: string;
  method: string;
  timeoutMs: number | null;
  connectionId: string | null;
  parameters: ToolWebhookParam[];
}

/**
 * An OpenAPI tool's import. `status` is `importing`, `ready` or `failed`; `error` says why it
 * failed. An empty `includeOperations` means every operation.
 */
export interface ToolOpenApi {
  apiTitle: string;
  operationCount: number;
  status: 'importing' | 'ready' | 'failed' | (string & {});
  baseUrl: string | null;
  includeOperations: string[];
  authConnectionId: string | null;
  error: string | null;
}

/** An integration tool, such as `provider` `slack` with `key` `add_reaction`. */
export interface ToolIntegration {
  provider: string;
  key: string;
}

/**
 * A workspace tool. Only the part for its `type` is set: `webhook`, `openapi` or `integration`;
 * the others are null.
 */
export interface Tool extends APIResult {
  id: string;
  name: string;
  type: ToolType;
  description: string | null;
  /** ISO 8601 date-time. */
  createdAt: string;
  /** ISO 8601 date-time. */
  updatedAt: string;
  webhook: ToolWebhook | null;
  openapi: ToolOpenApi | null;
  integration: ToolIntegration | null;
}

/** A parameter of a previewed operation. `location` is `path`, `query`, `header` or `cookie`. */
export interface OpenApiPreviewParameter {
  name: string;
  location: string;
  required: boolean;
  type: string;
}

/** A top-level request body field of a previewed operation. */
export interface OpenApiPreviewBodyField {
  name: string;
  type: string;
  required: boolean;
}

/** An operation a tool would import. `name` is the one `operationEdits` uses. */
export interface OpenApiPreviewOperation {
  name: string;
  method: string;
  path: string;
  description: string;
  mutating: boolean;
  parameters: OpenApiPreviewParameter[];
  bodyFields: OpenApiPreviewBodyField[];
}

/**
 * What `tools.createOpenApi()` would import from a document. Nothing is saved. `warnings` are
 * things the import would skip or change. `baseUrl` is the server the document declares, or an
 * empty string.
 */
export interface OpenApiPreview extends APIResult {
  apiTitle: string;
  operationCount: number;
  warnings: string[];
  baseUrl: string;
  operations: OpenApiPreviewOperation[];
}

/** A secret in the workspace vault: its ID (for a `secretId`) and name. The value is never returned. */
export interface Secret extends APIResult {
  id: string;
  name: string;
  /** ISO 8601 date-time. */
  createdAt: string;
}

/**
 * An auth connection in the workspace vault, for a `connectionId` or `authConnectionId`.
 * `type` is open, such as `bearer`. Credentials are never returned.
 */
export interface AuthConnection extends APIResult {
  id: string;
  name: string;
  type: string;
  /** ISO 8601 date-time. */
  createdAt: string;
}

// --- Workflow -------------------------------------------------------------------------------

/** The published workflow uses something that is gone. `reason` is open, such as `tool_removed`. */
export interface WorkflowNeedsAttention {
  reason: string;
  /** ISO 8601 date-time. */
  at: string;
}

/**
 * An agent's workflow: the draft document with its revision, and the published version.
 *
 * `document` is the draft (`workflow.nodes`, `workflow.edges` and `dynamic_variables`) as an
 * object, parsed from the JSON text the API sends; `raw.document` keeps that text. It is null
 * when the agent has no workflow, and `{}` when the stored text isn't a JSON object. Pass
 * `revision` back to `saveDraft()` and `publish()`; it is 0 when there is no draft.
 * `publishedVersion` is null when nothing is published. `needsAttention` is set when the
 * published workflow uses something that is gone.
 */
export interface Workflow extends APIResult {
  document: Record<string, unknown> | null;
  revision: number;
  /** ISO 8601 date-time, or null. */
  updatedAt: string | null;
  publishedVersion: number | null;
  /** ISO 8601 date-time, or null. */
  publishedAt: string | null;
  hasUnpublishedChanges: boolean;
  needsAttention: WorkflowNeedsAttention | null;
  /** The JSON as received, `document` as text. It is not enumerated, so `JSON.stringify` leaves it out. */
  readonly raw: Readonly<Record<string, unknown>>;
}

/**
 * A check that found something at publish. `level` `error` stops the publish; `warning` does
 * not. `code` is a stable code for the problem, such as `unknown_tool`. `nodeId` and `edgeId`
 * name the step or connection it is about, or are null.
 */
export interface WorkflowFinding {
  level: 'error' | 'warning' | (string & {});
  code: string;
  message: string;
  nodeId: string | null;
  edgeId: string | null;
}

/**
 * What `agents.workflow.publish()` did. `published` is false when a finding has level `error`;
 * nothing changed then, and `version` and `publishedAt` are null. `findings` is empty when every
 * check passed.
 */
export interface WorkflowPublishResult extends APIResult {
  published: boolean;
  version: number | null;
  /** ISO 8601 date-time, or null. */
  publishedAt: string | null;
  findings: WorkflowFinding[];
}

/** The answer of `agents.workflow.remove()`: `removed` is true, also when there was no workflow. */
export interface WorkflowRemoved extends APIResult {
  removed: boolean;
}

// --- Client tools and variables -------------------------------------------------------------

/**
 * One argument of a client tool. `type` is open: `string`, `number`, `boolean` or `enum`.
 * `enumValues` are the allowed values for `enum`. `value` is a fixed value the model never
 * chooses; it may use `{{ variable }}`.
 */
export interface ClientToolDefinitionParameter {
  name: string;
  type: 'string' | 'number' | 'boolean' | 'enum' | (string & {});
  description?: string;
  required?: boolean;
  enumValues?: string[];
  value?: string;
}

/**
 * A tool your app runs during a call: the agent asks your app over the call's room and uses
 * its answer. With `expectsResponse` false the agent goes on at once; otherwise it waits up to
 * `timeoutSeconds`. `assignments` are the answer fields saved into the agent's state variables
 * after a successful call.
 */
export interface ClientToolDefinition extends APIResult {
  name: string;
  description: string;
  parameters: ClientToolDefinitionParameter[];
  expectsResponse?: boolean;
  timeoutSeconds?: number;
  assignments?: ToolAssignment[];
}

/**
 * A declared variable and every place that uses it; `usedIn` is empty when nothing does.
 * Places are open, such as `systemPrompt`, `firstMessage`, `openingInstructions`,
 * `greetingPreset:<key>:<language>`, `clientTool:<name>`, `workflow` or `tool:<name>` (a
 * workspace tool attached to the agent).
 */
export interface VariableUsage extends APIResult {
  name: string;
  usedIn: string[];
}

// --- Widget, agent voices and language models -----------------------------------------------

/** How the widget looks. `theme` is `light`, `dark` or `auto`; `position` is `end` or `start`. */
export interface WidgetLook {
  theme: 'light' | 'dark' | 'auto' | (string & {});
  position: 'end' | 'start' | (string & {});
}

/**
 * An agent's website widget settings (`agents.widget.get()`).
 *
 * `publicId` is not a secret: it goes in the embed snippet and in `widgets.createTicket()`.
 * `mode` is `public` (anyone on an allowed site) or `private` (visitors with a ticket). Enum
 * values are open: expect new ones.
 */
export interface AgentWidgetSettings extends APIResult {
  publicId: string;
  enabled: boolean;
  mode: 'public' | 'private' | (string & {});
  allowedOrigins: string[];
  look: WidgetLook;
}

/** A voice's name to show, in English and Arabic. */
export interface VoiceDisplayName {
  en: string;
  ar: string;
}

/**
 * A voice an agent can speak with. Pass `id` as `voiceId` in the agent's `voices`.
 *
 * `type` is `public` for EchoNova voices and `cloned` for this workspace's clones. Enum values
 * are open: expect new ones.
 */
export interface AgentVoice extends APIResult {
  id: string;
  name: string;
  displayName: VoiceDisplayName;
  dialect: string;
  gender: string;
  language: string;
  type: 'public' | 'cloned' | (string & {});
}

/**
 * A language model an agent can think with. Pass `model` as `llmModel`.
 *
 * `deprecatesAt` is the planned retirement time as the API sent it (a number), or null when no
 * date is set.
 */
export interface LlmModel extends APIResult {
  provider: string;
  model: string;
  label: string;
  deprecatesAt: number | null;
}

/** Credits per million tokens. `cachedInput` and `cacheWrite` are null when the model has no such price. */
export interface TokenPrices {
  input: number;
  output: number;
  cachedInput: number | null;
  cacheWrite: number | null;
}

/**
 * What one model costs this workspace in credits.
 *
 * Every price is null when the workspace has no usable rate card. `creditsPerMinute` is per
 * minute of a voice call.
 */
export interface LlmEstimate extends APIResult {
  model: string;
  creditsPerMinute: number | null;
  creditsPerMillionOnYourPlan: TokenPrices | null;
  creditsPerMillionAtCurrentRate: TokenPrices | null;
}
