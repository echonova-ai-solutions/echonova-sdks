// Response models against openapi.json: every documented field is in the TypeScript interface
// (checked by the compiler and here), optional exactly when the spec says so, and every
// operation parses an example synthesised from its schema.
import { inspect } from 'node:util';
import { describe, expect, it } from 'vitest';
import * as errors from '../src/errors.js';
import type * as A from '../src/types/agent-models.js';
import type * as M from '../src/types/models.js';
import { loadSpec } from './helpers.js';
import { dataSchema, exampleFor, JOB_ID, makeClient, OPENAPI, ok, resolve, schemaProperties, WAV } from './rest-support.js';

// --- Compile-time field lists ------------------------------------------------------------------

// `requestId` is added by the SDK to results; on a nested model (`TtsJobStream`) it is an API field.
type SdkOnly<T> =
  | (T extends { requestId: infer R } ? (null extends R ? 'requestId' : never) : never)
  | (T extends { readonly raw: Readonly<Record<string, unknown>> } ? 'raw' : never) // the JSON as received (`Workflow`)
  | 'alreadyDeleted'
  | typeof Symbol.iterator;
type Fields<T> = Exclude<keyof T, SdkOnly<T>>;
type RequiredFields<T> = Exclude<{ [K in keyof T]-?: {} extends Pick<T, K> ? never : K }[keyof T], SdkOnly<T>>;

/** Every field of `T`, and nothing else: the compiler rejects a missing or unknown name. */
const fields =
  <T>() =>
  <const A extends readonly Fields<T>[]>(names: A & ([Fields<T>] extends [A[number]] ? unknown : 'missing a field')) =>
    names as readonly string[];
/** Exactly the non-optional fields of `T`. */
const required =
  <T>() =>
  <const A extends readonly RequiredFields<T>[]>(
    names: A & ([RequiredFields<T>] extends [A[number]] ? unknown : 'missing a required field'),
  ) =>
    names as readonly string[];

const AGENT_SUMMARY_FIELDS = [
  'id', 'name', 'description', 'status', 'voice', 'dialect', 'llm', 'channelsCount', 'sessionsCount', 'updatedAt',
] as const;
const AGENT_FIELDS = [
  ...AGENT_SUMMARY_FIELDS,
  'firstMessage', 'greetingMode', 'opening', 'greetingPresets', 'systemPrompt', 'variables', 'variablesOnMissing',
  'variableWarnings', 'voices', 'settings', 'rag', 'dbTools', 'soundTags', 'fillers', 'interruption', 'callsOffered',
  'avatar', 'workflow', 'knowledgeCount', 'toolsCount', 'createdBy', 'lastModifiedBy', 'createdAt',
] as const;
const CONVERSATION_FIELDS = ['id', 'channel', 'status', 'startedAt', 'durationMs', 'rating', 'summary'] as const;
const CONVERSATION_DETAIL_FIELDS = [
  ...CONVERSATION_FIELDS,
  'startVariables', 'finalVariables', 'closeReason', 'turns', 'toolsUsed', 'credits', 'endedAt', 'endReason',
  'messageCount', 'avgResponseMs', 'toolCalls', 'llmCredits', 'language', 'dialect', 'tags', 'workflow',
  'ratingComment', 'widgetOrigin', 'customerName', 'contactId',
] as const;
const MESSAGE_FIELDS = [
  'id', 'direction', 'sender', 'text', 'createdAt', 'type', 'status', 'latencyMs', 'brainMs', 'credits', 'llmCredits',
  'tag', 'audio', 'workflow', 'variables', 'clientTools',
] as const;
const TEST_RUN_FIELDS = [
  'id', 'kind', 'status', 'startedAt', 'endedAt', 'latencyMs', 'replyP50Ms', 'replyP95Ms', 'turns', 'toolsTriggered',
  'toolsTotal', 'plannedTurns',
] as const;
const TEST_RUN_REQUIRED = ['id', 'kind', 'status', 'startedAt', 'turns', 'toolsTriggered'] as const;
const TOOL_FIELDS = [
  'id', 'name', 'type', 'description', 'createdAt', 'updatedAt', 'webhook', 'openapi', 'integration',
] as const;
const WORKFLOW_FIELDS = [
  'document', 'revision', 'updatedAt', 'publishedVersion', 'publishedAt', 'hasUnpublishedChanges', 'needsAttention',
] as const;
const AGENT_OVERVIEW_FIELDS = [
  'voiceCalls', 'textConversations', 'uniqueCustomers', 'resolvedPct', 'avgCallDurationSeconds', 'creditsUsedThisMonth',
  'replyP50Ms', 'replyP95Ms',
] as const;

interface ModelCase {
  schema: string;
  fields: readonly string[];
  required: readonly string[];
}

const MODELS: Record<string, ModelCase> = {
  SyncProcessing: {
    schema: 'V1SyncProcessingResponseDto',
    fields: fields<M.SyncProcessing>()(['jobId', 'status', 'resultUrl']),
    required: required<M.SyncProcessing>()(['jobId', 'status', 'resultUrl']),
  },
  JobInitiated: {
    schema: 'V1JobInitiatedResponseDto',
    fields: fields<M.JobInitiated>()(['jobId', 'status']),
    required: required<M.JobInitiated>()(['jobId', 'status']),
  },
  TtsResult: {
    schema: 'V1TtsSyncResponseDto',
    fields: fields<M.TtsResult>()(['jobId', 'status', 'audioUrl', 'durationSeconds', 'creditsConsumed']),
    required: required<M.TtsResult>()(['jobId', 'status', 'audioUrl', 'creditsConsumed']),
  },
  Voice: {
    schema: 'V1VoiceResponseDto',
    fields: fields<M.Voice>()(['id', 'name', 'displayName', 'language', 'gender', 'previewUrl']),
    required: required<M.Voice>()(['id', 'name', 'language']),
  },
  TtsJobStream: {
    schema: 'V1TtsJobStreamDto',
    fields: fields<M.TtsJobStream>()(['sessionId', 'requestId', 'cancelled', 'audioDropped']),
    required: required<M.TtsJobStream>()(['sessionId', 'requestId']),
  },
  TtsJob: {
    schema: 'V1TtsJobResponseDto',
    fields: fields<M.TtsJob>()([
      'id', 'status', 'text', 'voiceId', 'audioUrl', 'durationSeconds', 'creditsConsumed', 'error', 'stream', 'createdAt',
    ]),
    required: required<M.TtsJob>()(['id', 'status', 'text', 'voiceId', 'creditsConsumed', 'createdAt']),
  },
  DeleteResult: {
    schema: 'V1DeleteJobResponseDto',
    fields: fields<M.DeleteResult>()(['deleted']),
    required: required<M.DeleteResult>()(['deleted']),
  },
  SttSegment: {
    schema: 'V1SttSegmentDto',
    fields: fields<M.SttSegment>()(['start', 'end', 'text', 'speaker']),
    required: required<M.SttSegment>()(['start', 'end', 'text', 'speaker']),
  },
  SttSpeaker: {
    schema: 'V1SttSpeakerDto',
    fields: fields<M.SttSpeaker>()(['id', 'talkTime']),
    required: required<M.SttSpeaker>()(['id', 'talkTime']),
  },
  TerminologyEdit: {
    schema: 'SttTerminologyEditDto',
    fields: fields<M.TerminologyEdit>()(['start', 'end', 'original', 'replacement', 'stage', 'score']),
    required: required<M.TerminologyEdit>()(['start', 'end', 'original', 'replacement', 'stage', 'score']),
  },
  TerminologyNearMiss: {
    schema: 'SttTerminologyNearMissDto',
    fields: fields<M.TerminologyNearMiss>()(['start', 'end', 'original', 'candidate', 'score']),
    required: required<M.TerminologyNearMiss>()(['start', 'end', 'original', 'candidate', 'score']),
  },
  TerminologyWarning: {
    schema: 'SttTerminologyWarningDto',
    fields: fields<M.TerminologyWarning>()(['code', 'detail']),
    required: required<M.TerminologyWarning>()(['code', 'detail']),
  },
  TerminologyResult: {
    schema: 'SttTerminologyResultDto',
    fields: fields<M.TerminologyResult>()(['raw', 'corrected', 'edits', 'nearMisses', 'warnings', 'mapperStatus', 'mapperVersion']),
    required: required<M.TerminologyResult>()(['raw', 'corrected', 'edits', 'nearMisses', 'warnings', 'mapperStatus', 'mapperVersion']),
  },
  SttResult: {
    schema: 'V1SttSyncResponseDto',
    fields: fields<M.SttResult>()([
      'jobId', 'status', 'transcription', 'durationSeconds', 'language', 'numbersAsDigits', 'identifySpeakers',
      'segments', 'speakers', 'terminology', 'creditsConsumed',
    ]),
    required: required<M.SttResult>()([
      'jobId', 'status', 'transcription', 'language', 'numbersAsDigits', 'identifySpeakers', 'segments', 'speakers', 'creditsConsumed',
    ]),
  },
  SttJobStream: {
    schema: 'V1SttJobStreamDto',
    fields: fields<M.SttJobStream>()(['sessionId']),
    required: required<M.SttJobStream>()(['sessionId']),
  },
  SttJob: {
    schema: 'V1SttJobResponseDto',
    fields: fields<M.SttJob>()([
      'id', 'status', 'transcription', 'durationSeconds', 'language', 'numbersAsDigits', 'identifySpeakers', 'segments',
      'speakers', 'terminology', 'stream', 'audioUrl', 'creditsConsumed', 'error', 'createdAt',
    ]),
    required: required<M.SttJob>()([
      'id', 'status', 'language', 'numbersAsDigits', 'identifySpeakers', 'segments', 'speakers', 'creditsConsumed', 'createdAt',
    ]),
  },
  CleanJobOptions: {
    schema: 'CleanOptionsResponseDto',
    fields: fields<M.CleanJobOptions>()([
      'cutoffFreq', 'qFactor', 'targetLufs', 'truePeakDbfs', 'compThreshDb', 'compRatio', 'compAttackMs', 'compReleaseMs',
    ]),
    required: required<M.CleanJobOptions>()([]),
  },
  CleanMetrics: {
    schema: 'CleanMetricsResponseDto',
    fields: fields<M.CleanMetrics>()(['sampleRate', 'bitDepth', 'integratedLufs', 'truePeakDbfs']),
    required: required<M.CleanMetrics>()([]),
  },
  CleanJob: {
    schema: 'V1CleanJobResponseDto',
    fields: fields<M.CleanJob>()([
      'id', 'status', 'fileName', 'outputUrl', 'durationSeconds', 'creditsConsumed', 'options', 'metrics', 'error', 'createdAt',
    ]),
    required: required<M.CleanJob>()(['id', 'status', 'fileName', 'creditsConsumed', 'createdAt']),
  },
  WidgetTicket: {
    schema: 'WidgetTicketResponseDto',
    fields: fields<M.WidgetTicket>()(['ticket', 'expiresAt']),
    required: required<M.WidgetTicket>()(['ticket', 'expiresAt']),
  },
  AgentSessionDetail: {
    schema: 'V1SessionDetailResponseDto',
    fields: fields<M.AgentSessionDetail>()([
      'id', 'agentId', 'channel', 'status', 'startedAt', 'endedAt', 'language', 'variables', 'endReason',
    ]),
    required: required<M.AgentSessionDetail>()([
      'id', 'agentId', 'channel', 'status', 'startedAt', 'endedAt', 'language', 'variables', 'endReason',
    ]),
  },
  ActiveAgentSession: {
    schema: 'V1ActiveSessionResponseDto',
    fields: fields<M.ActiveAgentSession>()(['id', 'status', 'startedAt', 'channel']),
    required: required<M.ActiveAgentSession>()(['id', 'status', 'startedAt', 'channel']),
  },
  StartedAgentSession: {
    schema: 'V1StartedSessionResponseDto',
    fields: fields<M.StartedAgentSession>()([
      'id', 'agentId', 'channel', 'status', 'startedAt', 'endedAt', 'token', 'wsUrl', 'greeting', 'callType', 'avatarUnavailable',
    ]),
    required: required<M.StartedAgentSession>()([
      'id', 'agentId', 'channel', 'status', 'startedAt', 'endedAt', 'token', 'wsUrl', 'greeting',
    ]),
  },
  AgentVoiceRef: {
    schema: 'V1AgentVoiceDto',
    fields: fields<A.AgentVoiceRef>()(['id', 'name']),
    required: required<A.AgentVoiceRef>()(['id', 'name']),
  },
  AgentLlm: {
    schema: 'V1AgentLlmDto',
    fields: fields<A.AgentLlm>()(['provider', 'model', 'temperature', 'reasoningEffort']),
    required: required<A.AgentLlm>()(['provider', 'model', 'temperature', 'reasoningEffort']),
  },
  AgentOpening: {
    schema: 'V1OpeningResponseDto',
    fields: fields<A.AgentOpening>()(['firstSpeaker', 'speakAfterSeconds', 'instructions', 'interruptible']),
    required: required<A.AgentOpening>()(['firstSpeaker', 'speakAfterSeconds', 'instructions', 'interruptible']),
  },
  GreetingPreset: {
    schema: 'GreetingPresetResponseDto',
    fields: fields<A.GreetingPreset>()(['key', 'texts', 'isDefault']),
    required: required<A.GreetingPreset>()(['key', 'texts']),
  },
  AgentVariable: {
    schema: 'V1AgentVariableDto',
    fields: fields<A.AgentVariable>()(['name', 'kind', 'type', 'enumValues', 'required', 'default', 'description']),
    required: required<A.AgentVariable>()(['name', 'kind', 'type']),
  },
  VariableWarning: {
    schema: 'V1VariableWarningDto',
    fields: fields<A.VariableWarning>()(['code', 'variable', 'where']),
    required: required<A.VariableWarning>()(['code', 'variable', 'where']),
  },
  AgentVoiceSettings: {
    schema: 'V1AgentVoiceSettingsDto',
    fields: fields<A.AgentVoiceSettings>()(['voiceId', 'language', 'isDefault', 'speed', 'cfg', 'numSteps', 'tashkeel', 'expressiveness']),
    required: required<A.AgentVoiceSettings>()([
      'voiceId', 'language', 'isDefault', 'speed', 'cfg', 'numSteps', 'tashkeel', 'expressiveness',
    ]),
  },
  WorkingHours: {
    schema: 'V1WorkingHoursDto',
    fields: fields<A.WorkingHours>()(['enabled', 'startMinute', 'endMinute']),
    required: required<A.WorkingHours>()(['enabled', 'startMinute', 'endMinute']),
  },
  CallLimits: {
    schema: 'V1CallLimitsDto',
    fields: fields<A.CallLimits>()(['maxDurationSeconds', 'idleTimeoutSeconds', 'concurrencyLimit', 'dailyLimit']),
    required: required<A.CallLimits>()(['maxDurationSeconds', 'idleTimeoutSeconds', 'concurrencyLimit', 'dailyLimit']),
  },
  ChatLimits: {
    schema: 'V1ChatLimitsDto',
    fields: fields<A.ChatLimits>()(['maxDurationSeconds', 'maxMessages', 'concurrencyLimit', 'dailyLimit']),
    required: required<A.ChatLimits>()(['maxDurationSeconds', 'maxMessages', 'concurrencyLimit', 'dailyLimit']),
  },
  AgentSettings: {
    schema: 'V1AgentSettingsDto',
    fields: fields<A.AgentSettings>()(['recordCalls', 'normalizeNumbers', 'timeZone', 'workingHours', 'limits', 'chatLimits']),
    required: required<A.AgentSettings>()(['recordCalls', 'normalizeNumbers', 'timeZone', 'workingHours', 'limits', 'chatLimits']),
  },
  AgentRag: {
    schema: 'V1RagResponseDto',
    fields: fields<A.AgentRag>()(['enabled', 'topK', 'minSimilarity']),
    required: required<A.AgentRag>()(['enabled', 'topK', 'minSimilarity']),
  },
  AgentDbTools: {
    schema: 'V1DbToolsResponseDto',
    fields: fields<A.AgentDbTools>()(['enabled', 'topK', 'scoreThreshold', 'resourceIds']),
    required: required<A.AgentDbTools>()(['enabled', 'topK', 'scoreThreshold', 'resourceIds']),
  },
  AgentFillers: {
    schema: 'V1FillersResponseDto',
    fields: fields<A.AgentFillers>()(['enabled', 'ack', 'hold', 'think', 'thinkSympathy']),
    required: required<A.AgentFillers>()(['enabled', 'ack', 'hold', 'think', 'thinkSympathy']),
  },
  AgentInterruption: {
    schema: 'V1InterruptionResponseDto',
    fields: fields<A.AgentInterruption>()([
      'mode', 'minWords', 'minSpeechSeconds', 'resumeAfterSeconds', 'ignoreBackchannels', 'extraIgnoreWords',
    ]),
    required: required<A.AgentInterruption>()([
      'mode', 'minWords', 'minSpeechSeconds', 'resumeAfterSeconds', 'ignoreBackchannels', 'extraIgnoreWords',
    ]),
  },
  AgentAvatar: {
    schema: 'V1AvatarResponseDto',
    fields: fields<A.AgentAvatar>()(['provider', 'avatarId', 'avatarModel', 'videoQuality']),
    required: required<A.AgentAvatar>()(['provider', 'avatarId', 'avatarModel', 'videoQuality']),
  },
  AgentWorkflowSummary: {
    schema: 'V1AgentWorkflowSummaryDto',
    fields: fields<A.AgentWorkflowSummary>()(['published', 'needsAttention']),
    required: required<A.AgentWorkflowSummary>()(['published', 'needsAttention']),
  },
  UserRef: {
    schema: 'V1UserRefDto',
    fields: fields<A.UserRef>()(['id', 'name']),
    required: required<A.UserRef>()(['id', 'name']),
  },
  AgentSummary: {
    schema: 'V1AgentSummaryResponseDto',
    fields: fields<A.AgentSummary>()(AGENT_SUMMARY_FIELDS),
    required: required<A.AgentSummary>()(AGENT_SUMMARY_FIELDS),
  },
  Agent: {
    schema: 'V1AgentResponseDto',
    fields: fields<A.Agent>()(AGENT_FIELDS),
    required: required<A.Agent>()(AGENT_FIELDS),
  },
  AgentOverview: {
    schema: 'V1AgentOverviewDto',
    fields: fields<A.AgentOverview>()(AGENT_OVERVIEW_FIELDS),
    required: required<A.AgentOverview>()(AGENT_OVERVIEW_FIELDS),
  },
  AgentComparison: {
    schema: 'V1AgentComparisonResponseDto',
    fields: fields<A.AgentComparison>()(['agents', 'overview']),
    required: required<A.AgentComparison>()(['agents', 'overview']),
  },
  ConversationTag: {
    schema: 'V1ConversationTagDto',
    fields: fields<A.ConversationTag>()(['id', 'name']),
    required: required<A.ConversationTag>()(['id', 'name']),
  },
  ConversationWorkflow: {
    schema: 'V1ConversationWorkflowDto',
    fields: fields<A.ConversationWorkflow>()(['version', 'draft', 'summary']),
    required: required<A.ConversationWorkflow>()(['version', 'draft', 'summary']),
  },
  Conversation: {
    schema: 'V1ConversationSummaryResponseDto',
    fields: fields<A.Conversation>()(CONVERSATION_FIELDS),
    required: required<A.Conversation>()(CONVERSATION_FIELDS),
  },
  ConversationDetail: {
    schema: 'V1ConversationResponseDto',
    fields: fields<A.ConversationDetail>()(CONVERSATION_DETAIL_FIELDS),
    required: required<A.ConversationDetail>()(CONVERSATION_DETAIL_FIELDS),
  },
  MessageAudio: {
    schema: 'V1MessageAudioDto',
    fields: fields<A.MessageAudio>()(['startMs', 'endMs']),
    required: required<A.MessageAudio>()(['startMs', 'endMs']),
  },
  ClientToolCall: {
    schema: 'V1ClientToolCallDto',
    fields: fields<A.ClientToolCall>()(['name', 'outcome', 'durationMs', 'arguments', 'result']),
    required: required<A.ClientToolCall>()(['name', 'outcome']),
  },
  Message: {
    schema: 'V1MessageResponseDto',
    fields: fields<A.Message>()(MESSAGE_FIELDS),
    required: required<A.Message>()(MESSAGE_FIELDS),
  },
  RecordingLink: {
    schema: 'V1RecordingLinkResponseDto',
    fields: fields<A.RecordingLink>()(['url', 'expiresAt', 'format', 'durationMs']),
    required: required<A.RecordingLink>()(['url', 'expiresAt', 'format', 'durationMs']),
  },
  TestRun: {
    schema: 'V1TestRunResponseDto',
    fields: fields<A.TestRun>()(TEST_RUN_FIELDS),
    required: required<A.TestRun>()(TEST_RUN_REQUIRED),
  },
  TestRunDetail: {
    schema: 'V1TestRunDetailResponseDto',
    fields: fields<A.TestRunDetail>()([...TEST_RUN_FIELDS, 'messages']),
    required: required<A.TestRunDetail>()([...TEST_RUN_REQUIRED, 'messages']),
  },
  KnowledgeItem: {
    schema: 'V1KnowledgeItemResponseDto',
    fields: fields<A.KnowledgeItem>()(['id', 'name', 'kind', 'status']),
    required: required<A.KnowledgeItem>()(['id', 'name', 'kind', 'status']),
  },
  RagSettings: {
    schema: 'V1RagResponseDto',
    fields: fields<A.RagSettings>()(['enabled', 'topK', 'minSimilarity']),
    required: required<A.RagSettings>()(['enabled', 'topK', 'minSimilarity']),
  },
  SystemTool: {
    schema: 'V1SystemToolDto',
    fields: fields<A.SystemTool>()(['key', 'name', 'enabled']),
    required: required<A.SystemTool>()(['key', 'name', 'enabled']),
  },
  AttachedTool: {
    schema: 'V1AttachedToolDto',
    fields: fields<A.AttachedTool>()(['id', 'name', 'type', 'description', 'assignments']),
    required: required<A.AttachedTool>()(['id', 'name', 'type', 'description', 'assignments']),
  },
  AgentToolList: {
    schema: 'V1AgentToolsResponseDto',
    fields: fields<A.AgentToolList>()(['system', 'attached']),
    required: required<A.AgentToolList>()(['system', 'attached']),
  },
  ToolWebhookParam: {
    schema: 'V1WebhookParamResponseDto',
    fields: fields<A.ToolWebhookParam>()(['location', 'name', 'dataType', 'required', 'description', 'valueType', 'secretId']),
    required: required<A.ToolWebhookParam>()(['location', 'name', 'dataType', 'required', 'description', 'valueType', 'secretId']),
  },
  ToolWebhook: {
    schema: 'V1WebhookResponseDto',
    fields: fields<A.ToolWebhook>()(['url', 'method', 'timeoutMs', 'connectionId', 'parameters']),
    required: required<A.ToolWebhook>()(['url', 'method', 'timeoutMs', 'connectionId', 'parameters']),
  },
  ToolOpenApi: {
    schema: 'V1ToolOpenApiResponseDto',
    fields: fields<A.ToolOpenApi>()([
      'apiTitle', 'operationCount', 'status', 'baseUrl', 'includeOperations', 'authConnectionId', 'error',
    ]),
    required: required<A.ToolOpenApi>()([
      'apiTitle', 'operationCount', 'status', 'baseUrl', 'includeOperations', 'authConnectionId', 'error',
    ]),
  },
  ToolIntegration: {
    schema: 'V1ToolIntegrationResponseDto',
    fields: fields<A.ToolIntegration>()(['provider', 'key']),
    required: required<A.ToolIntegration>()(['provider', 'key']),
  },
  Tool: {
    schema: 'V1ToolResponseDto',
    fields: fields<A.Tool>()(TOOL_FIELDS),
    required: required<A.Tool>()(TOOL_FIELDS),
  },
  OpenApiPreviewParameter: {
    schema: 'V1OpenApiPreviewParameterDto',
    fields: fields<A.OpenApiPreviewParameter>()(['name', 'location', 'required', 'type']),
    required: required<A.OpenApiPreviewParameter>()(['name', 'location', 'required', 'type']),
  },
  OpenApiPreviewBodyField: {
    schema: 'V1OpenApiPreviewBodyFieldDto',
    fields: fields<A.OpenApiPreviewBodyField>()(['name', 'type', 'required']),
    required: required<A.OpenApiPreviewBodyField>()(['name', 'type', 'required']),
  },
  OpenApiPreviewOperation: {
    schema: 'V1OpenApiPreviewOperationDto',
    fields: fields<A.OpenApiPreviewOperation>()(['name', 'method', 'path', 'description', 'mutating', 'parameters', 'bodyFields']),
    required: required<A.OpenApiPreviewOperation>()(['name', 'method', 'path', 'description', 'mutating', 'parameters', 'bodyFields']),
  },
  OpenApiPreview: {
    schema: 'V1OpenApiPreviewResponseDto',
    fields: fields<A.OpenApiPreview>()(['apiTitle', 'operationCount', 'warnings', 'baseUrl', 'operations']),
    required: required<A.OpenApiPreview>()(['apiTitle', 'operationCount', 'warnings', 'baseUrl', 'operations']),
  },
  Secret: {
    schema: 'V1SecretRefResponseDto',
    fields: fields<A.Secret>()(['id', 'name', 'createdAt']),
    required: required<A.Secret>()(['id', 'name', 'createdAt']),
  },
  AuthConnection: {
    schema: 'V1AuthConnectionRefResponseDto',
    fields: fields<A.AuthConnection>()(['id', 'name', 'type', 'createdAt']),
    required: required<A.AuthConnection>()(['id', 'name', 'type', 'createdAt']),
  },
  WorkflowNeedsAttention: {
    schema: 'V1WorkflowNeedsAttentionDto',
    fields: fields<A.WorkflowNeedsAttention>()(['reason', 'at']),
    required: required<A.WorkflowNeedsAttention>()(['reason', 'at']),
  },
  Workflow: {
    schema: 'V1AgentWorkflowResponseDto',
    fields: fields<A.Workflow>()(WORKFLOW_FIELDS),
    required: required<A.Workflow>()(WORKFLOW_FIELDS),
  },
  WorkflowFinding: {
    schema: 'V1WorkflowFindingDto',
    fields: fields<A.WorkflowFinding>()(['level', 'code', 'message', 'nodeId', 'edgeId']),
    required: required<A.WorkflowFinding>()(['level', 'code', 'message', 'nodeId', 'edgeId']),
  },
  WorkflowPublishResult: {
    schema: 'V1WorkflowPublishResultDto',
    fields: fields<A.WorkflowPublishResult>()(['published', 'version', 'publishedAt', 'findings']),
    required: required<A.WorkflowPublishResult>()(['published', 'version', 'publishedAt', 'findings']),
  },
  WorkflowRemoved: {
    schema: 'V1WorkflowRemovedResponseDto',
    fields: fields<A.WorkflowRemoved>()(['removed']),
    required: required<A.WorkflowRemoved>()(['removed']),
  },
  ToolAssignment: {
    schema: 'ToolAssignmentDto',
    fields: fields<A.ToolAssignment>()(['path', 'variable']),
    required: required<A.ToolAssignment>()(['path', 'variable']),
  },
  ClientToolDefinitionParameter: {
    schema: 'ClientToolParameterDto',
    fields: fields<A.ClientToolDefinitionParameter>()(['name', 'type', 'description', 'required', 'enumValues', 'value']),
    required: required<A.ClientToolDefinitionParameter>()(['name', 'type']),
  },
  ClientToolDefinition: {
    schema: 'ClientToolResponseDto',
    fields: fields<A.ClientToolDefinition>()(['name', 'description', 'parameters', 'expectsResponse', 'timeoutSeconds', 'assignments']),
    required: required<A.ClientToolDefinition>()(['name', 'description', 'parameters']),
  },
  VariableUsage: {
    schema: 'V1VariableUsageResponseDto',
    fields: fields<A.VariableUsage>()(['name', 'usedIn']),
    required: required<A.VariableUsage>()(['name', 'usedIn']),
  },
  WidgetLook: {
    schema: 'V1WidgetLookDto',
    fields: fields<A.WidgetLook>()(['theme', 'position']),
    required: required<A.WidgetLook>()(['theme', 'position']),
  },
  AgentWidgetSettings: {
    schema: 'V1WidgetResponseDto',
    fields: fields<A.AgentWidgetSettings>()(['publicId', 'enabled', 'mode', 'allowedOrigins', 'look']),
    required: required<A.AgentWidgetSettings>()(['publicId', 'enabled', 'mode', 'allowedOrigins', 'look']),
  },
  VoiceDisplayName: {
    schema: 'V1VoiceDisplayNameDto',
    fields: fields<A.VoiceDisplayName>()(['en', 'ar']),
    required: required<A.VoiceDisplayName>()(['en', 'ar']),
  },
  AgentVoice: {
    schema: 'V1AgentVoiceResponseDto',
    fields: fields<A.AgentVoice>()(['id', 'name', 'displayName', 'dialect', 'gender', 'language', 'type']),
    required: required<A.AgentVoice>()(['id', 'name', 'displayName', 'dialect', 'gender', 'language', 'type']),
  },
  LlmModel: {
    schema: 'V1LlmModelResponseDto',
    fields: fields<A.LlmModel>()(['provider', 'model', 'label', 'deprecatesAt']),
    required: required<A.LlmModel>()(['provider', 'model', 'label', 'deprecatesAt']),
  },
  TokenPrices: {
    schema: 'V1TokenPricesDto',
    fields: fields<A.TokenPrices>()(['input', 'output', 'cachedInput', 'cacheWrite']),
    required: required<A.TokenPrices>()(['input', 'output', 'cachedInput', 'cacheWrite']),
  },
  LlmEstimate: {
    schema: 'V1LlmEstimateResponseDto',
    fields: fields<A.LlmEstimate>()(['model', 'creditsPerMinute', 'creditsPerMillionOnYourPlan', 'creditsPerMillionAtCurrentRate']),
    required: required<A.LlmEstimate>()([
      'model', 'creditsPerMinute', 'creditsPerMillionOnYourPlan', 'creditsPerMillionAtCurrentRate',
    ]),
  },
};

const LIST_FIELDS = fields<M.VoiceList>()(['items', 'total']);

/** Schemas only the operations spec/mapping.json leaves out (`excluded`, e.g. agent management) use. */
function excludedOnlySchemas(): Set<string> {
  const operations = loadSpec<{ operations: Record<string, { method: string; path: string; excluded?: string }> }>('mapping.json');
  const excluded = new Set(Object.values(operations.operations).filter((o) => o.excluded).map((o) => `${o.method} ${o.path}`));
  const reach = (value: unknown, into: Set<string>): void => {
    if (Array.isArray(value)) {
      for (const item of value) reach(item, into);
    } else if (value !== null && typeof value === 'object') {
      for (const [key, item] of Object.entries(value)) {
        const name = key === '$ref' && typeof item === 'string' ? item.split('/').pop()! : null;
        if (name === null) {
          reach(item, into);
        } else if (!into.has(name)) {
          into.add(name);
          reach(OPENAPI.components.schemas[name], into);
        }
      }
    }
  };
  const used = new Set<string>();
  const onlyExcluded = new Set<string>();
  for (const [path, item] of Object.entries(OPENAPI.paths)) {
    for (const [method, operation] of Object.entries(item)) {
      reach(operation, excluded.has(`${method.toUpperCase()} ${path}`) ? onlyExcluded : used);
    }
  }
  return new Set([...onlyExcluded].filter((name) => !used.has(name)));
}

describe('every response schema has a matching interface', () => {
  it.each(Object.entries(MODELS))('%s', (_name, model) => {
    const schema = OPENAPI.components.schemas[model.schema]!;
    expect([...model.fields].sort()).toEqual(Object.keys(schemaProperties(schema)).sort());
    expect([...model.required].sort()).toEqual([...(schema['required'] ?? [])].sort());
  });

  it('covers every schema in the spec except requests, envelopes, errors and excluded operations', () => {
    const covered = new Set([...Object.values(MODELS).map((m) => m.schema), ...excludedOnlySchemas()]);
    const requests = new RegExp(
      '^(V1GenerateSpeech|V1GenerateSpeechSync|MintWidgetTicket|MintWidgetTicketUser|V1StartSession|V1StartClientTool|' +
        'V1StartClientToolParameter|V1FirstMessage|V1CreateAgent|V1UpdateAgent|V1DuplicateAgent|V1AgentVoiceInput|' +
        'V1AgentVariableInput|V1AgentSettingsInput|V1WorkingHoursInput|V1CallLimitsInput|V1ChatLimitsInput|V1Rag|' +
        'V1DbToolsInput|Fillers|Interruption|Opening|V1AvatarInput|V1TextKnowledge|V1WebKnowledge|V1AgentToolIds|' +
        'V1ToolAssignments|V1ToolAssignment|V1CreateWebhookTool|V1Webhook|V1WebhookParam|V1WebhookTarget|' +
        'V1CreateOpenApiTool|V1OperationEdit|V1OperationEditAuth|V1OperationFieldValue|V1OpenApiSource|' +
        'V1SaveWorkflowDraft|V1PublishWorkflow|ClientTool|UpdateClientTool|GreetingPresetInput|V1RenameAgentVariable)Dto$',
    );
    const missing = Object.keys(OPENAPI.components.schemas).filter(
      (name) => !covered.has(name) && !requests.test(name) && !/^(GlobalResponseSwagger|V1ErrorResponse)Dto$/.test(name),
    );
    expect(missing).toEqual([]);
  });

  it('lists have items and total', () => {
    for (const path of ['/v1/text-to-speech/voices', '/v1/text-to-speech/jobs', '/v1/speech-to-text/jobs', '/v1/sound-cleaning/jobs']) {
      expect(Object.keys(schemaProperties(dataSchema(path, 'GET'))).sort()).toEqual([...LIST_FIELDS].sort());
    }
  });
});

// --- Every operation parses its synthesised example --------------------------------------------

const CALLS: Array<[string, string, (client: any) => PromiseLike<any>]> = [
  ['/v1/text-to-speech', 'POST', (c) => c.textToSpeech.jobs.create({ text: 'hi', voiceId: 'v' })],
  ['/v1/text-to-speech/sync', 'POST', (c) => c.textToSpeech.generate({ text: 'hi', voiceId: 'v' })],
  ['/v1/text-to-speech/jobs/{jobId}', 'GET', (c) => c.textToSpeech.jobs.get(JOB_ID)],
  ['/v1/text-to-speech/jobs/{jobId}', 'DELETE', (c) => c.textToSpeech.jobs.delete(JOB_ID)],
  ['/v1/speech-to-text', 'POST', (c) => c.speechToText.jobs.create({ file: WAV, language: 'en' })],
  ['/v1/speech-to-text/sync', 'POST', (c) => c.speechToText.transcribe({ file: WAV, language: 'en' })],
  ['/v1/speech-to-text/jobs/{jobId}', 'GET', (c) => c.speechToText.jobs.get(JOB_ID)],
  ['/v1/speech-to-text/jobs/{jobId}', 'DELETE', (c) => c.speechToText.jobs.delete(JOB_ID)],
  ['/v1/sound-cleaning', 'POST', (c) => c.soundCleaning.clean({ file: WAV })],
  ['/v1/sound-cleaning/jobs/{jobId}', 'GET', (c) => c.soundCleaning.jobs.get(JOB_ID)],
  ['/v1/sound-cleaning/jobs/{jobId}', 'DELETE', (c) => c.soundCleaning.jobs.delete(JOB_ID)],
  ['/v1/widgets/{publicId}/tickets', 'POST', (c) => c.widgets.createTicket('wdg_1')],
  ['/v1/agents/{agentId}/sessions', 'POST', (c) => c.agents.sessions.start('a1')],
  ['/v1/agents/{agentId}/sessions/{sessionId}', 'GET', (c) => c.agents.sessions.get('a1', 's1')],
  ['/v1/agents/{agentId}/sessions/{sessionId}/end', 'POST', (c) => c.agents.sessions.end('a1', 's1')],
  [
    '/v1/agents',
    'POST',
    (c) => c.agents.create({ name: 'Sales', systemPrompt: 'Be brief.', voices: [{ voiceId: 'v1', language: 'ar' }], llmModel: 'm1' }),
  ],
  ['/v1/agents/compare', 'GET', (c) => c.agents.compare(['a1', 'a2'])],
  ['/v1/agents/{agentId}', 'GET', (c) => c.agents.get('a1')],
  ['/v1/agents/{agentId}', 'PATCH', (c) => c.agents.update('a1', { name: 'Support' })],
  ['/v1/agents/{agentId}/duplicate', 'POST', (c) => c.agents.duplicate('a1')],
  ['/v1/agents/{agentId}/archive', 'POST', (c) => c.agents.archive('a1')],
  ['/v1/agents/{agentId}/restore', 'POST', (c) => c.agents.restore('a1')],
  ['/v1/agents/{agentId}/conversations/{sessionId}', 'GET', (c) => c.agents.conversations.get('a1', 's1')],
  ['/v1/agents/{agentId}/conversations/{sessionId}/recording', 'GET', (c) => c.agents.conversations.recording('a1', 's1')],
  ['/v1/agents/{agentId}/test-runs/{testRunId}', 'GET', (c) => c.agents.testRuns.get('a1', 'r1')],
  ['/v1/agents/{agentId}/knowledge/text', 'POST', (c) => c.agents.knowledge.addText('a1', { name: 'Prices', content: 'Plan A' })],
  ['/v1/agents/{agentId}/knowledge/web', 'POST', (c) => c.agents.knowledge.addWeb('a1', { url: 'https://example.com/docs' })],
  ['/v1/agents/{agentId}/rag', 'PATCH', (c) => c.agents.knowledge.setRag('a1', { enabled: true })],
  ['/v1/agents/{agentId}/tools', 'GET', (c) => c.agents.tools.list('a1')],
  ['/v1/agents/{agentId}/tools/attach', 'POST', (c) => c.agents.tools.attach('a1', ['tl_1'])],
  ['/v1/agents/{agentId}/tools/detach', 'POST', (c) => c.agents.tools.detach('a1', ['tl_1'])],
  ['/v1/agents/{agentId}/tools/{toolId}/assignments', 'PUT', (c) => c.agents.tools.setAssignments('a1', 'tl_1', [])],
  ['/v1/tools/{toolId}', 'GET', (c) => c.tools.get('tl_1')],
  [
    '/v1/tools/webhook',
    'POST',
    (c) => c.tools.createWebhook({ name: 'Ping', webhook: { target: { url: 'https://api.example.com/ping', method: 'POST' } } }),
  ],
  ['/v1/tools/openapi', 'POST', (c) => c.tools.createOpenApi({ name: 'Orders', url: 'https://api.example.com/o.json', baseUrlOverride: 'https://api.example.com' })],
  ['/v1/tools/openapi/preview', 'POST', (c) => c.tools.previewOpenApi({ url: 'https://api.example.com/o.json' })],
  ['/v1/agents/{agentId}/workflow', 'DELETE', (c) => c.agents.workflow.remove('a1')],
  ['/v1/agents/{agentId}/workflow/publish', 'POST', (c) => c.agents.workflow.publish('a1', { revision: 4 })],
  ['/v1/agents/{agentId}/variables/{name}/rename', 'POST', (c) => c.agents.variables.rename('a1', 'customer_name', { to: 'caller_name' })],
  ['/v1/agents/{agentId}/widget', 'GET', (c) => c.agents.widget.get('a1')],
  ['/v1/llm/estimate', 'GET', (c) => c.llm.estimate({ model: 'gpt-4o' })],
];

/** The calls that answer with a workflow: its JSON text `document` is parsed, and `raw` keeps the text. */
const WORKFLOW_CALLS: Array<[string, string, (client: any) => PromiseLike<any>]> = [
  ['/v1/agents/{agentId}/workflow', 'GET', (c) => c.agents.workflow.get('a1')],
  ['/v1/agents/{agentId}/workflow/draft', 'PUT', (c) => c.agents.workflow.saveDraft('a1', { workflow: {} }, { revision: 4 })],
  ['/v1/agents/{agentId}/workflow/discard', 'POST', (c) => c.agents.workflow.discard('a1')],
];

/** Changes that answer with the whole list, as their GET does. */
const ARRAY_CHANGES: Array<[string, string, (client: any) => PromiseLike<any>]> = [
  ['/v1/agents/{agentId}/client-tools', 'POST', (c) => c.agents.clientTools.create('a1', { name: 'open_cart', description: 'Opens it', parameters: [] })],
  ['/v1/agents/{agentId}/client-tools/{name}', 'PATCH', (c) => c.agents.clientTools.update('a1', 'open_cart', { description: 'x' })],
  ['/v1/agents/{agentId}/client-tools/{name}', 'DELETE', (c) => c.agents.clientTools.remove('a1', 'open_cart')],
  ['/v1/agents/{agentId}/greeting-presets/{key}', 'PUT', (c) => c.agents.greetingPresets.put('a1', 'vip', { texts: { en: 'Hi' } })],
  ['/v1/agents/{agentId}/greeting-presets/{key}', 'DELETE', (c) => c.agents.greetingPresets.remove('a1', 'vip')],
];

describe('every operation parses the example synthesised from its schema', () => {
  it.each(CALLS)('%s %s', async (path, method, call) => {
    const example = exampleFor(dataSchema(path, method));
    const { client } = makeClient(() => ok(example, {}, 'req-9'));
    const result = await call(client);
    const extra = method === 'DELETE' && path.endsWith('/jobs/{jobId}') ? { alreadyDeleted: false } : {};
    expect({ ...result }).toEqual({ ...example, ...extra, requestId: 'req-9' });
  });

  it.each(WORKFLOW_CALLS)('%s %s', async (path, method, call) => {
    const example = exampleFor(dataSchema(path, method));
    const { client } = makeClient(() => ok(example, {}, 'req-9'));
    const result = await call(client);
    expect({ ...result }).toEqual({ ...example, document: JSON.parse(example.document), requestId: 'req-9' });
    expect(result.raw).toEqual(example);
  });

  it.each(ARRAY_CHANGES)('%s %s answers with the whole list', async (path, method, call) => {
    const example = exampleFor(dataSchema(path, method));
    const { client } = makeClient(() => ok(example, {}, 'req-9'));
    const items = await call(client);
    expect(Array.isArray(items)).toBe(true);
    expect(items).toEqual(example.map((item: object) => ({ ...item, requestId: 'req-9' })));
  });

  it.each([
    ['/v1/text-to-speech/jobs', (c: any) => c.textToSpeech.jobs.list()],
    ['/v1/speech-to-text/jobs', (c: any) => c.speechToText.jobs.list()],
    ['/v1/sound-cleaning/jobs', (c: any) => c.soundCleaning.jobs.list()],
    ['/v1/agents', (c: any) => c.agents.list()],
    ['/v1/agents/{agentId}/conversations', (c: any) => c.agents.conversations.list('a1')],
    ['/v1/tools', (c: any) => c.tools.list()],
    ['/v1/secrets', (c: any) => c.secrets.list()],
    ['/v1/auth-connections', (c: any) => c.authConnections.list()],
    ['/v1/agent-voices', (c: any) => c.agentVoices.list()],
  ])('lists %s', async (path, call) => {
    const example = exampleFor(dataSchema(path, 'GET'));
    const { client } = makeClient(() => ok(example, {}, 'req-9'));
    const page = await call(client);
    expect(page.total).toBe(example.total);
    expect(page.items).toEqual(example.items.map((item: object) => ({ ...item, requestId: 'req-9' })));
    expect(page.requestId).toBe('req-9');
  });

  it.each([
    ['/v1/agents/{agentId}/conversations/{sessionId}/transcript', (c: any) => c.agents.conversations.transcript('a1', 's1')],
    ['/v1/agents/{agentId}/test-runs', (c: any) => c.agents.testRuns.list('a1')],
    ['/v1/agents/{agentId}/knowledge', (c: any) => c.agents.knowledge.list('a1')],
    ['/v1/agents/{agentId}/client-tools', (c: any) => c.agents.clientTools.list('a1')],
    ['/v1/agents/{agentId}/greeting-presets', (c: any) => c.agents.greetingPresets.list('a1')],
    ['/v1/agents/{agentId}/variable-usage', (c: any) => c.agents.variables.usage('a1')],
    ['/v1/llm/models', (c: any) => c.llm.models()],
  ])('arrays %s', async (path, call) => {
    const example = exampleFor(dataSchema(path, 'GET'));
    const { client } = makeClient(() => ok(example, {}, 'req-9'));
    const items = await call(client);
    expect(Array.isArray(items)).toBe(true);
    expect(items).toEqual(example.map((item: object) => ({ ...item, requestId: 'req-9' })));
  });

  it('voices', async () => {
    const example = exampleFor(dataSchema('/v1/text-to-speech/voices', 'GET'));
    const { client } = makeClient(() => ok(example, {}, 'req-9'));
    const voices = await client.textToSpeech.voices.list();
    expect(voices.items).toEqual(example.items);
    expect(voices.total).toBe(example.total);
    expect(voices.requestId).toBe('req-9');
    expect([...voices]).toEqual(example.items);
    expect(JSON.parse(JSON.stringify(voices))).toEqual({ ...example, requestId: 'req-9' });
  });

  it('the JSON transcript export matches the documented example', async () => {
    const content = OPENAPI.paths['/v1/speech-to-text/jobs/{jobId}/export']!['get']['responses']['200']['content'];
    const example = content['application/json']['example'];
    const { client } = makeClient(() => new Response(JSON.stringify(example), { headers: { 'X-Request-Id': 'r' } }));
    const exported = await client.speechToText.jobs.export(JOB_ID, { format: 'json' });
    expect({ ...exported }).toEqual({ ...example, requestId: 'r' });
    expect(exported.speakers?.[0]?.label).toBe('Speaker 1');
    expect(exported.segments?.[1]?.speakerLabel).toBe('Speaker 2');
    const exportFields = fields<M.TranscriptExport>()(['id', 'fileName', 'durationSeconds', 'language', 'text', 'speakers', 'segments']);
    expect(Object.keys(example).sort()).toEqual([...exportFields].sort());
    expect(Object.keys(example.speakers[0]).sort()).toEqual([...fields<M.TranscriptExportSpeaker>()(['id', 'label', 'talkTime'])].sort());
    expect(Object.keys(example.segments[0]).sort()).toEqual(
      [...fields<M.TranscriptExportSegment>()(['start', 'end', 'speaker', 'speakerLabel', 'text'])].sort(),
    );
  });

  it('values from the examples survive unchanged', async () => {
    const job = exampleFor(resolve({ $ref: '#/components/schemas/V1TtsJobResponseDto' }));
    const { client } = makeClient(() => ok(job));
    const parsed = await client.textToSpeech.jobs.get(JOB_ID);
    expect(parsed.createdAt).toBe(job.createdAt);
    expect(parsed.stream).toEqual(job.stream);
    expect(Number.isInteger(parsed.creditsConsumed)).toBe(true);
  });
});

describe('lenient parsing', () => {
  it('keeps unknown fields and leaves missing ones undefined', async () => {
    const { client } = makeClient(() => ok({ id: 'j1', status: 'processing', newField: { x: 1 } }));
    const job = await client.speechToText.jobs.get('j1');
    expect(job.transcription).toBeUndefined();
    expect(job.segments).toBeUndefined();
    expect((job as unknown as Record<string, unknown>)['newField']).toEqual({ x: 1 });
  });

  it('accepts unknown status values', async () => {
    const { client } = makeClient(() => ok({ id: 'j', status: 'queued' }));
    expect((await client.textToSpeech.jobs.get('j')).status).toBe('queued');
  });

  it.each([
    ['TtsJob', (c: any) => c.textToSpeech.jobs.get('j'), { status: 'completed' }, 'id'],
    ['SttJob', (c: any) => c.speechToText.jobs.get('j'), { id: 'j' }, 'status'],
    ['CleanJob', (c: any) => c.soundCleaning.jobs.get('j'), { status: 'completed' }, 'id'],
    ['JobInitiated', (c: any) => c.textToSpeech.jobs.create({ text: 't', voiceId: 'v' }), { status: 'pending' }, 'jobId'],
    ['StartedAgentSession', (c: any) => c.agents.sessions.start('a'), { id: 's', status: 'active' }, 'token'],
  ])('a %s without the fields the SDK needs is a protocol error', async (_name, call, data, field) => {
    const { client, requests } = makeClient(() => ok(data));
    const error = await call(client).then(
      () => null,
      (e: unknown) => e,
    );
    expect(error).toBeInstanceOf(errors.ProtocolError);
    expect(error.message).toContain(`missing '${field}'`);
    // A GET, or a POST with an Idempotency-Key, is retried once; a POST without a key that ran never.
    const retried = requests[0]!.method === 'GET' || requests[0]!.headers.has('idempotency-key');
    expect(requests.length).toBe(retried ? 2 : 1);
  });

  it('a list result that is not a list is a protocol error', async () => {
    const { client } = makeClient(() => ok(['not', 'a', 'page']));
    await expect(client.textToSpeech.jobs.list()).rejects.toBeInstanceOf(errors.ProtocolError);
  });

  it('never copies an agent session token into an error or a log', async () => {
    const logs: string[] = [];
    const logger = { error: () => {}, warn: () => {}, info: () => {}, debug: (m: string) => void logs.push(m) };
    const body = { status: 'active', token: 'eyJ-SECRET-ROOM-TOKEN', wsUrl: 'wss://rooms.example.com' };
    const { client } = makeClient(() => ok(body), { logLevel: 'debug', logger });
    const error = await client.agents.sessions.start('a1').then(
      () => null,
      (e: unknown) => e as errors.ProtocolError,
    );
    expect(error).toBeInstanceOf(errors.ProtocolError);
    expect(error!.mayHaveExecuted).toBe(true);
    expect(error!.rawBody).toBeNull();
    for (const text of [String(error), inspect(error, { depth: 5 }), JSON.stringify(error), logs.join('\n')]) {
      expect(text).not.toContain('SECRET-ROOM-TOKEN');
    }
  });

  it('shows a started session token as [secret] in inspect, but keeps it in JSON', async () => {
    const body = exampleFor(resolve({ $ref: '#/components/schemas/V1StartedSessionResponseDto' }));
    const { client } = makeClient(() => ok({ ...body, token: 'eyJ-SECRET-ROOM-TOKEN' }));
    const session = await client.agents.sessions.start('a1', { channel: 'voice' });
    expect(session.token).toBe('eyJ-SECRET-ROOM-TOKEN');
    expect(inspect(session)).not.toContain('SECRET');
    expect(inspect(session)).toContain('[secret]');
    expect(JSON.parse(JSON.stringify(session)).token).toBe('eyJ-SECRET-ROOM-TOKEN');
  });

  it.each(['textToSpeech', 'speechToText'] as const)('shows a %s stream token as [secret] in inspect, but keeps it in JSON', async (service) => {
    const { client } = makeClient(() => ok({ token: 'est_SECRET', expiresAt: '2026-12-28T10:00:00.000Z', expiresIn: 60 }));
    const created = await client[service].createStreamToken();
    expect(created.token).toBe('est_SECRET');
    expect(inspect(created)).not.toContain('SECRET');
    expect(inspect(created)).toContain('[secret]');
    expect(JSON.parse(JSON.stringify(created)).token).toBe('est_SECRET');
  });
});
