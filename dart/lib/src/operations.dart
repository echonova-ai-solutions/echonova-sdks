/// Every REST operation the SDK calls, with its default timeout.
///
/// [Operation.name] is the SDK method (as in `spec/mapping.json`). It also
/// names the operation's rate-limit bucket: the API counts requests per key
/// per endpoint.
library;

import 'errors.dart';
import 'transport/http_transport.dart' show TimeoutProfile;

/// One REST endpoint.
final class Operation {
  /// Creates an operation.
  const Operation(
    this.name,
    this.method,
    this.path, {
    this.profile = TimeoutProfile.standard,
    this.envelope = true,
    this.secretResponse = false,
    this.acceptsIdempotencyKey = false,
  });

  /// The SDK method, such as `textToSpeech.jobs.get`.
  final String name;

  /// The HTTP method.
  final String method;

  /// The path template, such as `/v1/text-to-speech/jobs/{jobId}`.
  final String path;

  /// The default per-attempt deadline.
  final TimeoutProfile profile;

  /// `false` when a 2xx body is the raw file (transcript export).
  final bool envelope;

  /// The 2xx body carries a secret (a room token, a widget ticket or a
  /// signed recording link): it is never copied into an exception.
  final bool secretResponse;

  /// The operation accepts an `Idempotency-Key` (`"idempotency_key": true`
  /// in `spec/mapping.json`): every call sends one, and retries use the
  /// `POST_IDEMPOTENT` column. For a synchronous call, a `202 Processing`
  /// answer is waited out by polling the job (ADR 0014).
  final bool acceptsIdempotencyKey;

  /// [path] with each `{name}` replaced by its percent-encoded value.
  /// Throws [UsageException] for an empty value, `.` or `..`.
  String expand([Map<String, String> params = const {}]) {
    var result = path;
    for (final MapEntry(:key, :value) in params.entries) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) {
        throw UsageException('$key must not be empty');
      }
      // Percent-encoding leaves dots alone, and Uri removes dot segments,
      // so `..` would send the request to the parent path.
      if (trimmed == '.' || trimmed == '..') {
        throw UsageException('$key must not be "$trimmed"');
      }
      result = result.replaceAll('{$key}', Uri.encodeComponent(trimmed));
    }
    return result;
  }

  @override
  String toString() => '$name ($method $path)';
}

/// `textToSpeech.generate`.
const ttsGenerate = Operation(
  'textToSpeech.generate',
  'POST',
  '/v1/text-to-speech/sync',
  profile: TimeoutProfile.textToSpeechSync,
  acceptsIdempotencyKey: true,
);

/// `textToSpeech.jobs.create`.
const ttsJobsCreate = Operation(
  'textToSpeech.jobs.create',
  'POST',
  '/v1/text-to-speech',
  acceptsIdempotencyKey: true,
);

/// `textToSpeech.voices.list`.
const ttsVoicesList =
    Operation('textToSpeech.voices.list', 'GET', '/v1/text-to-speech/voices');

/// `textToSpeech.jobs.list`.
const ttsJobsList =
    Operation('textToSpeech.jobs.list', 'GET', '/v1/text-to-speech/jobs');

/// `textToSpeech.jobs.get`.
const ttsJobsGet = Operation(
    'textToSpeech.jobs.get', 'GET', '/v1/text-to-speech/jobs/{jobId}');

/// `textToSpeech.jobs.delete`.
const ttsJobsDelete = Operation(
    'textToSpeech.jobs.delete', 'DELETE', '/v1/text-to-speech/jobs/{jobId}');

/// `textToSpeech.createStreamToken`.
const ttsCreateStreamToken = Operation(
  'textToSpeech.createStreamToken',
  'POST',
  '/v1/text-to-speech/stream-tokens',
  secretResponse: true,
);

/// `speechToText.transcribe`.
const sttTranscribe = Operation(
  'speechToText.transcribe',
  'POST',
  '/v1/speech-to-text/sync',
  profile: TimeoutProfile.longRunning,
  acceptsIdempotencyKey: true,
);

/// `speechToText.jobs.create`.
const sttJobsCreate = Operation(
  'speechToText.jobs.create',
  'POST',
  '/v1/speech-to-text',
  profile: TimeoutProfile.upload,
  acceptsIdempotencyKey: true,
);

/// `speechToText.jobs.list`.
const sttJobsList =
    Operation('speechToText.jobs.list', 'GET', '/v1/speech-to-text/jobs');

/// `speechToText.jobs.get`.
const sttJobsGet = Operation(
    'speechToText.jobs.get', 'GET', '/v1/speech-to-text/jobs/{jobId}');

/// `speechToText.jobs.delete`.
const sttJobsDelete = Operation(
    'speechToText.jobs.delete', 'DELETE', '/v1/speech-to-text/jobs/{jobId}');

/// `speechToText.jobs.export`.
const sttJobsExport = Operation(
  'speechToText.jobs.export',
  'GET',
  '/v1/speech-to-text/jobs/{jobId}/export',
  profile: TimeoutProfile.export,
  envelope: false,
);

/// `speechToText.createStreamToken`.
const sttCreateStreamToken = Operation(
  'speechToText.createStreamToken',
  'POST',
  '/v1/speech-to-text/stream-tokens',
  secretResponse: true,
);

/// `soundCleaning.clean`.
const cleanClean = Operation(
  'soundCleaning.clean',
  'POST',
  '/v1/sound-cleaning',
  profile: TimeoutProfile.longRunning,
  acceptsIdempotencyKey: true,
);

/// `soundCleaning.jobs.list`.
const cleanJobsList =
    Operation('soundCleaning.jobs.list', 'GET', '/v1/sound-cleaning/jobs');

/// `soundCleaning.jobs.get`.
const cleanJobsGet = Operation(
    'soundCleaning.jobs.get', 'GET', '/v1/sound-cleaning/jobs/{jobId}');

/// `soundCleaning.jobs.delete`.
const cleanJobsDelete = Operation(
    'soundCleaning.jobs.delete', 'DELETE', '/v1/sound-cleaning/jobs/{jobId}');

/// `widgets.createTicket`.
const widgetsCreateTicket = Operation(
  'widgets.createTicket',
  'POST',
  '/v1/widgets/{publicId}/tickets',
  secretResponse: true,
);

/// `agents.sessions.start`.
const agentSessionsStart = Operation(
  'agents.sessions.start',
  'POST',
  '/v1/agents/{agentId}/sessions',
  secretResponse: true,
  acceptsIdempotencyKey: true,
);

/// `agents.sessions.list`.
const agentSessionsList =
    Operation('agents.sessions.list', 'GET', '/v1/agents/{agentId}/sessions');

/// `agents.sessions.get`.
const agentSessionsGet = Operation(
    'agents.sessions.get', 'GET', '/v1/agents/{agentId}/sessions/{sessionId}');

/// `agents.sessions.end`.
const agentSessionsEnd = Operation('agents.sessions.end', 'POST',
    '/v1/agents/{agentId}/sessions/{sessionId}/end');

/// `agents.list`.
const agentsList = Operation('agents.list', 'GET', '/v1/agents');

/// `agents.create`.
const agentsCreate = Operation(
  'agents.create',
  'POST',
  '/v1/agents',
  acceptsIdempotencyKey: true,
);

/// `agents.compare`.
const agentsCompare = Operation('agents.compare', 'GET', '/v1/agents/compare');

/// `agents.get`.
const agentsGet = Operation('agents.get', 'GET', '/v1/agents/{agentId}');

/// `agents.update`.
const agentsUpdate =
    Operation('agents.update', 'PATCH', '/v1/agents/{agentId}');

/// `agents.duplicate`.
const agentsDuplicate = Operation(
  'agents.duplicate',
  'POST',
  '/v1/agents/{agentId}/duplicate',
  acceptsIdempotencyKey: true,
);

/// `agents.archive`.
const agentsArchive =
    Operation('agents.archive', 'POST', '/v1/agents/{agentId}/archive');

/// `agents.restore`.
const agentsRestore =
    Operation('agents.restore', 'POST', '/v1/agents/{agentId}/restore');

/// `agents.conversations.list`.
const agentConversationsList = Operation(
    'agents.conversations.list', 'GET', '/v1/agents/{agentId}/conversations');

/// `agents.conversations.get`.
const agentConversationsGet = Operation('agents.conversations.get', 'GET',
    '/v1/agents/{agentId}/conversations/{sessionId}');

/// `agents.conversations.transcript`.
const agentConversationsTranscript = Operation(
    'agents.conversations.transcript',
    'GET',
    '/v1/agents/{agentId}/conversations/{sessionId}/transcript');

/// `agents.conversations.recording`. The signed link is a credential.
const agentConversationsRecording = Operation(
  'agents.conversations.recording',
  'GET',
  '/v1/agents/{agentId}/conversations/{sessionId}/recording',
  secretResponse: true,
);

/// `agents.testRuns.list`.
const agentTestRunsList =
    Operation('agents.testRuns.list', 'GET', '/v1/agents/{agentId}/test-runs');

/// `agents.testRuns.get`.
const agentTestRunsGet = Operation(
    'agents.testRuns.get', 'GET', '/v1/agents/{agentId}/test-runs/{testRunId}');

/// `agents.knowledge.list`.
const agentKnowledgeList =
    Operation('agents.knowledge.list', 'GET', '/v1/agents/{agentId}/knowledge');

/// `agents.knowledge.addText`.
const agentKnowledgeAddText = Operation(
    'agents.knowledge.addText', 'POST', '/v1/agents/{agentId}/knowledge/text');

/// `agents.knowledge.addWeb`.
const agentKnowledgeAddWeb = Operation(
    'agents.knowledge.addWeb', 'POST', '/v1/agents/{agentId}/knowledge/web');

/// `agents.knowledge.setRag`.
const agentKnowledgeSetRag =
    Operation('agents.knowledge.setRag', 'PATCH', '/v1/agents/{agentId}/rag');

/// `agents.tools.list`.
const agentToolsList =
    Operation('agents.tools.list', 'GET', '/v1/agents/{agentId}/tools');

/// `agents.tools.attach`.
const agentToolsAttach = Operation(
    'agents.tools.attach', 'POST', '/v1/agents/{agentId}/tools/attach');

/// `agents.tools.detach`.
const agentToolsDetach = Operation(
    'agents.tools.detach', 'POST', '/v1/agents/{agentId}/tools/detach');

/// `agents.tools.setAssignments`.
const agentToolsSetAssignments = Operation('agents.tools.setAssignments', 'PUT',
    '/v1/agents/{agentId}/tools/{toolId}/assignments');

/// `agents.workflow.get`.
const agentWorkflowGet =
    Operation('agents.workflow.get', 'GET', '/v1/agents/{agentId}/workflow');

/// `agents.workflow.saveDraft`.
const agentWorkflowSaveDraft = Operation(
    'agents.workflow.saveDraft', 'PUT', '/v1/agents/{agentId}/workflow/draft');

/// `agents.workflow.publish`.
const agentWorkflowPublish = Operation(
    'agents.workflow.publish', 'POST', '/v1/agents/{agentId}/workflow/publish');

/// `agents.workflow.discard`.
const agentWorkflowDiscard = Operation(
    'agents.workflow.discard', 'POST', '/v1/agents/{agentId}/workflow/discard');

/// `agents.workflow.remove`.
const agentWorkflowRemove = Operation(
    'agents.workflow.remove', 'DELETE', '/v1/agents/{agentId}/workflow');

/// `agents.clientTools.list`.
const agentClientToolsList = Operation(
    'agents.clientTools.list', 'GET', '/v1/agents/{agentId}/client-tools');

/// `agents.clientTools.create`.
const agentClientToolsCreate = Operation(
    'agents.clientTools.create', 'POST', '/v1/agents/{agentId}/client-tools');

/// `agents.clientTools.update`.
const agentClientToolsUpdate = Operation('agents.clientTools.update', 'PATCH',
    '/v1/agents/{agentId}/client-tools/{name}');

/// `agents.clientTools.remove`.
const agentClientToolsRemove = Operation('agents.clientTools.remove', 'DELETE',
    '/v1/agents/{agentId}/client-tools/{name}');

/// `agents.greetingPresets.list`.
const agentGreetingPresetsList = Operation('agents.greetingPresets.list', 'GET',
    '/v1/agents/{agentId}/greeting-presets');

/// `agents.greetingPresets.put`.
const agentGreetingPresetsPut = Operation('agents.greetingPresets.put', 'PUT',
    '/v1/agents/{agentId}/greeting-presets/{key}');

/// `agents.greetingPresets.remove`.
const agentGreetingPresetsRemove = Operation('agents.greetingPresets.remove',
    'DELETE', '/v1/agents/{agentId}/greeting-presets/{key}');

/// `agents.variables.usage`.
const agentVariablesUsage = Operation(
    'agents.variables.usage', 'GET', '/v1/agents/{agentId}/variable-usage');

/// `agents.variables.rename`.
const agentVariablesRename = Operation('agents.variables.rename', 'POST',
    '/v1/agents/{agentId}/variables/{name}/rename');

/// `agents.widget.get`.
const agentWidgetGet =
    Operation('agents.widget.get', 'GET', '/v1/agents/{agentId}/widget');

/// `agentVoices.list`.
const agentVoicesList =
    Operation('agentVoices.list', 'GET', '/v1/agent-voices');

/// `llm.models`.
const llmModels = Operation('llm.models', 'GET', '/v1/llm/models');

/// `llm.estimate`.
const llmEstimate = Operation('llm.estimate', 'GET', '/v1/llm/estimate');

/// `tools.list`.
const toolsList = Operation('tools.list', 'GET', '/v1/tools');

/// `tools.get`.
const toolsGet = Operation('tools.get', 'GET', '/v1/tools/{toolId}');

/// `tools.createWebhook`.
const toolsCreateWebhook = Operation(
  'tools.createWebhook',
  'POST',
  '/v1/tools/webhook',
  acceptsIdempotencyKey: true,
);

/// `tools.createOpenApi`.
const toolsCreateOpenApi = Operation(
  'tools.createOpenApi',
  'POST',
  '/v1/tools/openapi',
  acceptsIdempotencyKey: true,
);

/// `tools.previewOpenApi`.
const toolsPreviewOpenApi =
    Operation('tools.previewOpenApi', 'POST', '/v1/tools/openapi/preview');

/// `secrets.list`.
const secretsList = Operation('secrets.list', 'GET', '/v1/secrets');

/// `authConnections.list`.
const authConnectionsList =
    Operation('authConnections.list', 'GET', '/v1/auth-connections');

/// Every operation, in the order of the API reference.
const List<Operation> allOperations = [
  ttsJobsCreate,
  ttsGenerate,
  ttsVoicesList,
  ttsJobsList,
  ttsJobsGet,
  ttsJobsDelete,
  ttsCreateStreamToken,
  sttJobsCreate,
  sttTranscribe,
  sttJobsList,
  sttJobsGet,
  sttJobsDelete,
  sttJobsExport,
  sttCreateStreamToken,
  cleanClean,
  cleanJobsList,
  cleanJobsGet,
  cleanJobsDelete,
  widgetsCreateTicket,
  agentSessionsStart,
  agentSessionsList,
  agentSessionsGet,
  agentSessionsEnd,
  agentsList,
  agentsCreate,
  agentsCompare,
  agentsGet,
  agentsUpdate,
  agentsDuplicate,
  agentsArchive,
  agentsRestore,
  agentConversationsList,
  agentConversationsGet,
  agentConversationsTranscript,
  agentConversationsRecording,
  agentTestRunsList,
  agentTestRunsGet,
  agentKnowledgeList,
  agentKnowledgeAddText,
  agentKnowledgeAddWeb,
  agentKnowledgeSetRag,
  agentToolsList,
  agentToolsAttach,
  agentToolsDetach,
  agentToolsSetAssignments,
  agentWorkflowGet,
  agentWorkflowSaveDraft,
  agentWorkflowPublish,
  agentWorkflowDiscard,
  agentWorkflowRemove,
  agentClientToolsList,
  agentClientToolsCreate,
  agentClientToolsUpdate,
  agentClientToolsRemove,
  agentGreetingPresetsList,
  agentGreetingPresetsPut,
  agentGreetingPresetsRemove,
  agentVariablesUsage,
  agentVariablesRename,
  agentWidgetGet,
  agentVoicesList,
  llmModels,
  llmEstimate,
  toolsList,
  toolsGet,
  toolsCreateWebhook,
  toolsCreateOpenApi,
  toolsPreviewOpenApi,
  secretsList,
  authConnectionsList,
];
