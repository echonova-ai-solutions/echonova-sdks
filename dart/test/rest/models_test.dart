// Response models: every documented field is modelled and parses the
// examples synthesised from openapi.json; parsing is lenient.
import 'package:echonova_ai/echonova_ai.dart';
import 'package:echonova_ai/src/models/base.dart';
import 'package:test/test.dart';

import '../support/rest.dart';

/// A model field: its API name, how to read it, and the shape of a nested
/// object (or of each item of a nested list).
final class Field<T> {
  const Field(this.api, this.read, [this.nested]);

  final String api;
  final Object? Function(T model) read;
  final Shape<Object>? nested;
}

/// How to parse a model, and its fields.
final class Shape<T extends Object> {
  const Shape(this.name, this.fromJson, this.fields);

  final String name;
  final T Function(Map<String, Object?> json) fromJson;
  final List<Field<T>> fields;

  /// Checks that every property of [schema] is modelled, and that the
  /// example parses into non-null fields, recursively.
  void verify(Map<String, Object?> schema, {String where = ''}) {
    final props = schemaProperties(schema);
    expect({for (final f in fields) f.api}, props.keys.toSet(),
        reason: '$name$where models every documented field');
    final example = exampleFor(schema)! as Map<String, Object?>;
    final model = fromJson(example);
    if (model is ApiObject) expect(model.raw, example);
    for (final field in fields) {
      if (example[field.api] != null) {
        expect(field.read(model), isNotNull,
            reason: '$name.${field.api} parses ${example[field.api]}');
      }
      final nested = field.nested;
      if (nested != null) {
        var sub = resolveSchema(props[field.api]!);
        if (sub['type'] == 'array') {
          sub = (sub['items']! as Map).cast();
        }
        nested.verify(sub, where: '$where.${field.api}');
      }
    }
  }
}

Shape<Object> erase<T extends Object>(Shape<T> shape) => Shape<Object>(
      shape.name,
      shape.fromJson,
      [
        for (final field in shape.fields)
          Field<Object>(field.api, (m) => field.read(m as T), field.nested),
      ],
    );

final jobInitiated =
    Shape<JobInitiated>('JobInitiated', JobInitiated.fromJson, [
  Field('jobId', (m) => m.jobId),
  Field('status', (m) => m.status),
]);

final deleteResult =
    Shape<DeleteResult>('DeleteResult', DeleteResult.fromJson, [
  Field('deleted', (m) => m.deleted),
]);

final ttsResult = Shape<TtsResult>('TtsResult', TtsResult.fromJson, [
  Field('jobId', (m) => m.jobId),
  Field('status', (m) => m.status),
  Field('audioUrl', (m) => m.audioUrl),
  Field('durationSeconds', (m) => m.durationSeconds),
  Field('creditsConsumed', (m) => m.creditsConsumed),
]);

final voice = Shape<Voice>('Voice', Voice.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
  Field('displayName', (m) => m.displayName),
  Field('language', (m) => m.language),
  Field('gender', (m) => m.gender),
  Field('previewUrl', (m) => m.previewUrl),
]);

final voiceList = Shape<VoiceList>('VoiceList', VoiceList.fromJson, [
  Field('items', (m) => m.items, erase(voice)),
  Field('total', (m) => m.total),
]);

final ttsJobStream =
    Shape<TtsJobStream>('TtsJobStream', TtsJobStream.fromJson, [
  Field('sessionId', (m) => m.sessionId),
  Field('requestId', (m) => m.synthesisRequestId),
  Field('cancelled', (m) => m.cancelled),
  Field('audioDropped', (m) => m.audioDropped),
]);

final ttsJob = Shape<TtsJob>('TtsJob', TtsJob.fromJson, [
  Field('id', (m) => m.id),
  Field('status', (m) => m.status),
  Field('text', (m) => m.text),
  Field('voiceId', (m) => m.voiceId),
  Field('audioUrl', (m) => m.audioUrl),
  Field('durationSeconds', (m) => m.durationSeconds),
  Field('creditsConsumed', (m) => m.creditsConsumed),
  Field('error', (m) => m.error),
  Field('stream', (m) => m.stream, erase(ttsJobStream)),
  Field('createdAt', (m) => m.createdAt),
]);

final segment = Shape<SttSegment>('SttSegment', SttSegment.fromJson, [
  Field('start', (m) => m.start),
  Field('end', (m) => m.end),
  Field('text', (m) => m.text),
  Field('speaker', (m) => m.speaker),
]);

final speaker = Shape<SttSpeaker>('SttSpeaker', SttSpeaker.fromJson, [
  Field('id', (m) => m.id),
  Field('talkTime', (m) => m.talkTime),
]);

final edit =
    Shape<TerminologyEdit>('TerminologyEdit', TerminologyEdit.fromJson, [
  Field('start', (m) => m.start),
  Field('end', (m) => m.end),
  Field('original', (m) => m.original),
  Field('replacement', (m) => m.replacement),
  Field('stage', (m) => m.stage),
  Field('score', (m) => m.score),
]);

final nearMiss = Shape<TerminologyNearMiss>(
    'TerminologyNearMiss', TerminologyNearMiss.fromJson, [
  Field('start', (m) => m.start),
  Field('end', (m) => m.end),
  Field('original', (m) => m.original),
  Field('candidate', (m) => m.candidate),
  Field('score', (m) => m.score),
]);

final warning = Shape<TerminologyWarning>(
    'TerminologyWarning', TerminologyWarning.fromJson, [
  Field('code', (m) => m.code),
  Field('detail', (m) => m.detail),
]);

final terminologyResult =
    Shape<TerminologyResult>('TerminologyResult', TerminologyResult.fromJson, [
  Field('raw', (m) => m.rawText),
  Field('corrected', (m) => m.corrected),
  Field('edits', (m) => m.edits, erase(edit)),
  Field('nearMisses', (m) => m.nearMisses, erase(nearMiss)),
  Field('warnings', (m) => m.warnings, erase(warning)),
  Field('mapperStatus', (m) => m.mapperStatus),
  Field('mapperVersion', (m) => m.mapperVersion),
]);

final sttResult = Shape<SttResult>('SttResult', SttResult.fromJson, [
  Field('jobId', (m) => m.jobId),
  Field('status', (m) => m.status),
  Field('transcription', (m) => m.transcription),
  Field('durationSeconds', (m) => m.durationSeconds),
  Field('language', (m) => m.language),
  Field('numbersAsDigits', (m) => m.numbersAsDigits),
  Field('identifySpeakers', (m) => m.identifySpeakers),
  Field('segments', (m) => m.segments, erase(segment)),
  Field('speakers', (m) => m.speakers, erase(speaker)),
  Field('terminology', (m) => m.terminology, erase(terminologyResult)),
  Field('creditsConsumed', (m) => m.creditsConsumed),
]);

final sttJobStream =
    Shape<SttJobStream>('SttJobStream', SttJobStream.fromJson, [
  Field('sessionId', (m) => m.sessionId),
]);

final sttJob = Shape<SttJob>('SttJob', SttJob.fromJson, [
  Field('id', (m) => m.id),
  Field('status', (m) => m.status),
  Field('transcription', (m) => m.transcription),
  Field('durationSeconds', (m) => m.durationSeconds),
  Field('language', (m) => m.language),
  Field('numbersAsDigits', (m) => m.numbersAsDigits),
  Field('identifySpeakers', (m) => m.identifySpeakers),
  Field('segments', (m) => m.segments, erase(segment)),
  Field('speakers', (m) => m.speakers, erase(speaker)),
  Field('terminology', (m) => m.terminology, erase(terminologyResult)),
  Field('stream', (m) => m.stream, erase(sttJobStream)),
  Field('audioUrl', (m) => m.audioUrl),
  Field('creditsConsumed', (m) => m.creditsConsumed),
  Field('error', (m) => m.error),
  Field('createdAt', (m) => m.createdAt),
]);

final cleanOptions =
    Shape<CleanJobOptions>('CleanJobOptions', CleanJobOptions.fromJson, [
  Field('cutoffFreq', (m) => m.cutoffFreq),
  Field('qFactor', (m) => m.qFactor),
  Field('targetLufs', (m) => m.targetLufs),
  Field('truePeakDbfs', (m) => m.truePeakDbfs),
  Field('compThreshDb', (m) => m.compThreshDb),
  Field('compRatio', (m) => m.compRatio),
  Field('compAttackMs', (m) => m.compAttackMs),
  Field('compReleaseMs', (m) => m.compReleaseMs),
]);

final cleanMetrics =
    Shape<CleanMetrics>('CleanMetrics', CleanMetrics.fromJson, [
  Field('sampleRate', (m) => m.sampleRate),
  Field('bitDepth', (m) => m.bitDepth),
  Field('integratedLufs', (m) => m.integratedLufs),
  Field('truePeakDbfs', (m) => m.truePeakDbfs),
]);

final cleanJob = Shape<CleanJob>('CleanJob', CleanJob.fromJson, [
  Field('id', (m) => m.id),
  Field('status', (m) => m.status),
  Field('fileName', (m) => m.fileName),
  Field('outputUrl', (m) => m.outputUrl),
  Field('durationSeconds', (m) => m.durationSeconds),
  Field('creditsConsumed', (m) => m.creditsConsumed),
  Field('options', (m) => m.options, erase(cleanOptions)),
  Field('metrics', (m) => m.metrics, erase(cleanMetrics)),
  Field('error', (m) => m.error),
  Field('createdAt', (m) => m.createdAt),
]);

final widgetTicket =
    Shape<WidgetTicket>('WidgetTicket', WidgetTicket.fromJson, [
  Field('ticket', (m) => m.ticket),
  Field('expiresAt', (m) => m.expiresAt),
]);

final startedAgentSession = Shape<StartedAgentSession>(
    'StartedAgentSession', StartedAgentSession.fromJson, [
  Field('id', (m) => m.id),
  Field('agentId', (m) => m.agentId),
  Field('channel', (m) => m.channel),
  Field('status', (m) => m.status),
  Field('startedAt', (m) => m.startedAt),
  Field('endedAt', (m) => m.endedAt),
  Field('token', (m) => m.token),
  Field('wsUrl', (m) => m.wsUrl),
  Field('greeting', (m) => m.greeting),
  Field('callType', (m) => m.callType),
  Field('avatarUnavailable', (m) => m.avatarUnavailable),
]);

final agentSessionDetail = Shape<AgentSessionDetail>(
    'AgentSessionDetail', AgentSessionDetail.fromJson, [
  Field('id', (m) => m.id),
  Field('agentId', (m) => m.agentId),
  Field('channel', (m) => m.channel),
  Field('status', (m) => m.status),
  Field('startedAt', (m) => m.startedAt),
  Field('endedAt', (m) => m.endedAt),
  Field('language', (m) => m.language),
  Field('variables', (m) => m.variables),
  Field('endReason', (m) => m.endReason),
]);

final activeAgentSession = Shape<ActiveAgentSession>(
    'ActiveAgentSession', ActiveAgentSession.fromJson, [
  Field('id', (m) => m.id),
  Field('status', (m) => m.status),
  Field('startedAt', (m) => m.startedAt),
  Field('channel', (m) => m.channel),
]);

final agentVoiceRef =
    Shape<AgentVoiceRef>('AgentVoiceRef', AgentVoiceRef.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
]);

final agentLlm = Shape<AgentLlm>('AgentLlm', AgentLlm.fromJson, [
  Field('provider', (m) => m.provider),
  Field('model', (m) => m.model),
  Field('temperature', (m) => m.temperature),
  Field('reasoningEffort', (m) => m.reasoningEffort),
]);

final agentOpening =
    Shape<AgentOpening>('AgentOpening', AgentOpening.fromJson, [
  Field('firstSpeaker', (m) => m.firstSpeaker),
  Field('speakAfterSeconds', (m) => m.speakAfterSeconds),
  Field('instructions', (m) => m.instructions),
  Field('interruptible', (m) => m.interruptible),
]);

final greetingPreset =
    Shape<GreetingPreset>('GreetingPreset', GreetingPreset.fromJson, [
  Field('key', (m) => m.key),
  Field('texts', (m) => m.texts),
  Field('isDefault', (m) => m.isDefault),
]);

final agentVariable =
    Shape<AgentVariable>('AgentVariable', AgentVariable.fromJson, [
  Field('name', (m) => m.name),
  Field('kind', (m) => m.kind),
  Field('type', (m) => m.type),
  Field('enumValues', (m) => m.enumValues),
  Field('required', (m) => m.required),
  Field('default', (m) => m.defaultValue),
  Field('description', (m) => m.description),
]);

final variableWarning =
    Shape<VariableWarning>('VariableWarning', VariableWarning.fromJson, [
  Field('code', (m) => m.code),
  Field('variable', (m) => m.variable),
  Field('where', (m) => m.where),
]);

final agentVoiceSettings = Shape<AgentVoiceSettings>(
    'AgentVoiceSettings', AgentVoiceSettings.fromJson, [
  Field('voiceId', (m) => m.voiceId),
  Field('language', (m) => m.language),
  Field('isDefault', (m) => m.isDefault),
  Field('speed', (m) => m.speed),
  Field('cfg', (m) => m.cfg),
  Field('numSteps', (m) => m.numSteps),
  Field('tashkeel', (m) => m.tashkeel),
  Field('expressiveness', (m) => m.expressiveness),
]);

final workingHours =
    Shape<WorkingHours>('WorkingHours', WorkingHours.fromJson, [
  Field('enabled', (m) => m.enabled),
  Field('startMinute', (m) => m.startMinute),
  Field('endMinute', (m) => m.endMinute),
]);

final callLimits = Shape<CallLimits>('CallLimits', CallLimits.fromJson, [
  Field('maxDurationSeconds', (m) => m.maxDurationSeconds),
  Field('idleTimeoutSeconds', (m) => m.idleTimeoutSeconds),
  Field('concurrencyLimit', (m) => m.concurrencyLimit),
  Field('dailyLimit', (m) => m.dailyLimit),
]);

final chatLimits = Shape<ChatLimits>('ChatLimits', ChatLimits.fromJson, [
  Field('maxDurationSeconds', (m) => m.maxDurationSeconds),
  Field('maxMessages', (m) => m.maxMessages),
  Field('concurrencyLimit', (m) => m.concurrencyLimit),
  Field('dailyLimit', (m) => m.dailyLimit),
]);

final agentSettings =
    Shape<AgentSettings>('AgentSettings', AgentSettings.fromJson, [
  Field('recordCalls', (m) => m.recordCalls),
  Field('normalizeNumbers', (m) => m.normalizeNumbers),
  Field('timeZone', (m) => m.timeZone),
  Field('workingHours', (m) => m.workingHours, erase(workingHours)),
  Field('limits', (m) => m.limits, erase(callLimits)),
  Field('chatLimits', (m) => m.chatLimits, erase(chatLimits)),
]);

final agentRag = Shape<AgentRag>('AgentRag', AgentRag.fromJson, [
  Field('enabled', (m) => m.enabled),
  Field('topK', (m) => m.topK),
  Field('minSimilarity', (m) => m.minSimilarity),
]);

final agentDbTools =
    Shape<AgentDbTools>('AgentDbTools', AgentDbTools.fromJson, [
  Field('enabled', (m) => m.enabled),
  Field('topK', (m) => m.topK),
  Field('scoreThreshold', (m) => m.scoreThreshold),
  Field('resourceIds', (m) => m.resourceIds),
]);

final agentFillers =
    Shape<AgentFillers>('AgentFillers', AgentFillers.fromJson, [
  Field('enabled', (m) => m.enabled),
  Field('ack', (m) => m.ack),
  Field('hold', (m) => m.hold),
  Field('think', (m) => m.think),
  Field('thinkSympathy', (m) => m.thinkSympathy),
]);

final agentInterruption =
    Shape<AgentInterruption>('AgentInterruption', AgentInterruption.fromJson, [
  Field('mode', (m) => m.mode),
  Field('minWords', (m) => m.minWords),
  Field('minSpeechSeconds', (m) => m.minSpeechSeconds),
  Field('resumeAfterSeconds', (m) => m.resumeAfterSeconds),
  Field('ignoreBackchannels', (m) => m.ignoreBackchannels),
  Field('extraIgnoreWords', (m) => m.extraIgnoreWords),
]);

final agentAvatar = Shape<AgentAvatar>('AgentAvatar', AgentAvatar.fromJson, [
  Field('provider', (m) => m.provider),
  Field('avatarId', (m) => m.avatarId),
  Field('avatarModel', (m) => m.avatarModel),
  Field('videoQuality', (m) => m.videoQuality),
]);

final agentWorkflowSummary = Shape<AgentWorkflowSummary>(
    'AgentWorkflowSummary', AgentWorkflowSummary.fromJson, [
  Field('published', (m) => m.published),
  Field('needsAttention', (m) => m.needsAttention),
]);

final userRef = Shape<UserRef>('UserRef', UserRef.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
]);

List<Field<T>> agentSummaryFields<T extends AgentSummary>() => [
      Field('id', (m) => m.id),
      Field('name', (m) => m.name),
      Field('description', (m) => m.description),
      Field('status', (m) => m.status),
      Field('voice', (m) => m.voice, erase(agentVoiceRef)),
      Field('dialect', (m) => m.dialect),
      Field('llm', (m) => m.llm, erase(agentLlm)),
      Field('channelsCount', (m) => m.channelsCount),
      Field('sessionsCount', (m) => m.sessionsCount),
      Field('updatedAt', (m) => m.updatedAt),
    ];

final agentSummary = Shape<AgentSummary>(
    'AgentSummary', AgentSummary.fromJson, agentSummaryFields());

final agent = Shape<Agent>('Agent', Agent.fromJson, [
  ...agentSummaryFields<Agent>(),
  Field('firstMessage', (m) => m.firstMessage),
  Field('greetingMode', (m) => m.greetingMode),
  Field('opening', (m) => m.opening, erase(agentOpening)),
  Field('greetingPresets', (m) => m.greetingPresets, erase(greetingPreset)),
  Field('systemPrompt', (m) => m.systemPrompt),
  Field('variables', (m) => m.variables, erase(agentVariable)),
  Field('variablesOnMissing', (m) => m.variablesOnMissing),
  Field('variableWarnings', (m) => m.variableWarnings, erase(variableWarning)),
  Field('voices', (m) => m.voices, erase(agentVoiceSettings)),
  Field('settings', (m) => m.settings, erase(agentSettings)),
  Field('rag', (m) => m.rag, erase(agentRag)),
  Field('dbTools', (m) => m.dbTools, erase(agentDbTools)),
  Field('soundTags', (m) => m.soundTags),
  Field('fillers', (m) => m.fillers, erase(agentFillers)),
  Field('interruption', (m) => m.interruption, erase(agentInterruption)),
  Field('callsOffered', (m) => m.callsOffered),
  Field('avatar', (m) => m.avatar, erase(agentAvatar)),
  Field('workflow', (m) => m.workflow, erase(agentWorkflowSummary)),
  Field('knowledgeCount', (m) => m.knowledgeCount),
  Field('toolsCount', (m) => m.toolsCount),
  Field('createdBy', (m) => m.createdBy, erase(userRef)),
  Field('lastModifiedBy', (m) => m.lastModifiedBy, erase(userRef)),
  Field('createdAt', (m) => m.createdAt),
]);

final agentOverview =
    Shape<AgentOverview>('AgentOverview', AgentOverview.fromJson, [
  Field('voiceCalls', (m) => m.voiceCalls),
  Field('textConversations', (m) => m.textConversations),
  Field('uniqueCustomers', (m) => m.uniqueCustomers),
  Field('resolvedPct', (m) => m.resolvedPct),
  Field('avgCallDurationSeconds', (m) => m.avgCallDurationSeconds),
  Field('creditsUsedThisMonth', (m) => m.creditsUsedThisMonth),
  Field('replyP50Ms', (m) => m.replyP50Ms),
  Field('replyP95Ms', (m) => m.replyP95Ms),
]);

final agentComparison =
    Shape<AgentComparison>('AgentComparison', AgentComparison.fromJson, [
  Field('agents', (m) => m.agents, erase(agent)),
  Field('overview', (m) => m.overview),
]);

final conversationTag =
    Shape<ConversationTag>('ConversationTag', ConversationTag.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
]);

final conversationWorkflow = Shape<ConversationWorkflow>(
    'ConversationWorkflow', ConversationWorkflow.fromJson, [
  Field('version', (m) => m.version),
  Field('draft', (m) => m.draft),
  Field('summary', (m) => m.summary),
]);

List<Field<T>> conversationFields<T extends Conversation>() => [
      Field('id', (m) => m.id),
      Field('channel', (m) => m.channel),
      Field('status', (m) => m.status),
      Field('startedAt', (m) => m.startedAt),
      Field('durationMs', (m) => m.durationMs),
      Field('rating', (m) => m.rating),
      Field('summary', (m) => m.summary),
    ];

final conversation = Shape<Conversation>(
    'Conversation', Conversation.fromJson, conversationFields());

final conversationDetail = Shape<ConversationDetail>(
    'ConversationDetail', ConversationDetail.fromJson, [
  ...conversationFields<ConversationDetail>(),
  Field('startVariables', (m) => m.startVariables),
  Field('finalVariables', (m) => m.finalVariables),
  Field('closeReason', (m) => m.closeReason),
  Field('turns', (m) => m.turns),
  Field('toolsUsed', (m) => m.toolsUsed),
  Field('credits', (m) => m.credits),
  Field('endedAt', (m) => m.endedAt),
  Field('endReason', (m) => m.endReason),
  Field('messageCount', (m) => m.messageCount),
  Field('avgResponseMs', (m) => m.avgResponseMs),
  Field('toolCalls', (m) => m.toolCalls),
  Field('llmCredits', (m) => m.llmCredits),
  Field('language', (m) => m.language),
  Field('dialect', (m) => m.dialect),
  Field('tags', (m) => m.tags, erase(conversationTag)),
  Field('workflow', (m) => m.workflow, erase(conversationWorkflow)),
  Field('ratingComment', (m) => m.ratingComment),
  Field('widgetOrigin', (m) => m.widgetOrigin),
  Field('customerName', (m) => m.customerName),
  Field('contactId', (m) => m.contactId),
]);

final messageAudio =
    Shape<MessageAudio>('MessageAudio', MessageAudio.fromJson, [
  Field('startMs', (m) => m.startMs),
  Field('endMs', (m) => m.endMs),
]);

final clientToolCall =
    Shape<ClientToolCall>('ClientToolCall', ClientToolCall.fromJson, [
  Field('name', (m) => m.name),
  Field('outcome', (m) => m.outcome),
  Field('durationMs', (m) => m.durationMs),
  Field('arguments', (m) => m.arguments),
  Field('result', (m) => m.result),
]);

final message = Shape<Message>('Message', Message.fromJson, [
  Field('id', (m) => m.id),
  Field('direction', (m) => m.direction),
  Field('sender', (m) => m.sender),
  Field('text', (m) => m.text),
  Field('createdAt', (m) => m.createdAt),
  Field('type', (m) => m.type),
  Field('status', (m) => m.status),
  Field('latencyMs', (m) => m.latencyMs),
  Field('brainMs', (m) => m.brainMs),
  Field('credits', (m) => m.credits),
  Field('llmCredits', (m) => m.llmCredits),
  Field('tag', (m) => m.tag),
  Field('audio', (m) => m.audio, erase(messageAudio)),
  Field('workflow', (m) => m.workflow),
  Field('variables', (m) => m.variables),
  Field('clientTools', (m) => m.clientTools, erase(clientToolCall)),
]);

final recordingLink =
    Shape<RecordingLink>('RecordingLink', RecordingLink.fromJson, [
  Field('url', (m) => m.url),
  Field('expiresAt', (m) => m.expiresAt),
  Field('format', (m) => m.format),
  Field('durationMs', (m) => m.durationMs),
]);

List<Field<T>> testRunFields<T extends TestRun>() => [
      Field('id', (m) => m.id),
      Field('kind', (m) => m.kind),
      Field('status', (m) => m.status),
      Field('startedAt', (m) => m.startedAt),
      Field('endedAt', (m) => m.endedAt),
      Field('latencyMs', (m) => m.latencyMs),
      Field('replyP50Ms', (m) => m.replyP50Ms),
      Field('replyP95Ms', (m) => m.replyP95Ms),
      Field('turns', (m) => m.turns),
      Field('toolsTriggered', (m) => m.toolsTriggered),
      Field('toolsTotal', (m) => m.toolsTotal),
      Field('plannedTurns', (m) => m.plannedTurns),
    ];

final testRun = Shape<TestRun>('TestRun', TestRun.fromJson, testRunFields());

final testRunDetail =
    Shape<TestRunDetail>('TestRunDetail', TestRunDetail.fromJson, [
  ...testRunFields<TestRunDetail>(),
  Field('messages', (m) => m.messages, erase(message)),
]);

final knowledgeItem =
    Shape<KnowledgeItem>('KnowledgeItem', KnowledgeItem.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
  Field('kind', (m) => m.kind),
  Field('status', (m) => m.status),
]);

final ragSettings = Shape<RagSettings>('RagSettings', RagSettings.fromJson, [
  Field('enabled', (m) => m.enabled),
  Field('topK', (m) => m.topK),
  Field('minSimilarity', (m) => m.minSimilarity),
]);

final systemTool = Shape<SystemTool>('SystemTool', SystemTool.fromJson, [
  Field('key', (m) => m.key),
  Field('name', (m) => m.name),
  Field('enabled', (m) => m.enabled),
]);

final toolAssignment =
    Shape<ToolAssignment>('ToolAssignment', ToolAssignment.fromJson, [
  Field('path', (m) => m.path),
  Field('variable', (m) => m.variable),
]);

final attachedTool =
    Shape<AttachedTool>('AttachedTool', AttachedTool.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
  Field('type', (m) => m.type),
  Field('description', (m) => m.description),
  Field('assignments', (m) => m.assignments, erase(toolAssignment)),
]);

final agentToolList =
    Shape<AgentToolList>('AgentToolList', AgentToolList.fromJson, [
  Field('system', (m) => m.system, erase(systemTool)),
  Field('attached', (m) => m.attached, erase(attachedTool)),
]);

final toolWebhookParam =
    Shape<ToolWebhookParam>('ToolWebhookParam', ToolWebhookParam.fromJson, [
  Field('location', (m) => m.location),
  Field('name', (m) => m.name),
  Field('dataType', (m) => m.dataType),
  Field('required', (m) => m.required),
  Field('description', (m) => m.description),
  Field('valueType', (m) => m.valueType),
  Field('secretId', (m) => m.secretId),
]);

final toolWebhook = Shape<ToolWebhook>('ToolWebhook', ToolWebhook.fromJson, [
  Field('url', (m) => m.url),
  Field('method', (m) => m.method),
  Field('timeoutMs', (m) => m.timeoutMs),
  Field('connectionId', (m) => m.connectionId),
  Field('parameters', (m) => m.parameters, erase(toolWebhookParam)),
]);

final toolOpenApi = Shape<ToolOpenApi>('ToolOpenApi', ToolOpenApi.fromJson, [
  Field('apiTitle', (m) => m.apiTitle),
  Field('operationCount', (m) => m.operationCount),
  Field('status', (m) => m.status),
  Field('baseUrl', (m) => m.baseUrl),
  Field('includeOperations', (m) => m.includeOperations),
  Field('authConnectionId', (m) => m.authConnectionId),
  Field('error', (m) => m.error),
]);

final toolIntegration =
    Shape<ToolIntegration>('ToolIntegration', ToolIntegration.fromJson, [
  Field('provider', (m) => m.provider),
  Field('key', (m) => m.key),
]);

final tool = Shape<Tool>('Tool', Tool.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
  Field('type', (m) => m.type),
  Field('description', (m) => m.description),
  Field('createdAt', (m) => m.createdAt),
  Field('updatedAt', (m) => m.updatedAt),
  Field('webhook', (m) => m.webhook, erase(toolWebhook)),
  Field('openapi', (m) => m.openapi, erase(toolOpenApi)),
  Field('integration', (m) => m.integration, erase(toolIntegration)),
]);

final previewParameter = Shape<OpenApiPreviewParameter>(
    'OpenApiPreviewParameter', OpenApiPreviewParameter.fromJson, [
  Field('name', (m) => m.name),
  Field('location', (m) => m.location),
  Field('required', (m) => m.required),
  Field('type', (m) => m.type),
]);

final previewBodyField = Shape<OpenApiPreviewBodyField>(
    'OpenApiPreviewBodyField', OpenApiPreviewBodyField.fromJson, [
  Field('name', (m) => m.name),
  Field('type', (m) => m.type),
  Field('required', (m) => m.required),
]);

final previewOperation = Shape<OpenApiPreviewOperation>(
    'OpenApiPreviewOperation', OpenApiPreviewOperation.fromJson, [
  Field('name', (m) => m.name),
  Field('method', (m) => m.method),
  Field('path', (m) => m.path),
  Field('description', (m) => m.description),
  Field('mutating', (m) => m.mutating),
  Field('parameters', (m) => m.parameters, erase(previewParameter)),
  Field('bodyFields', (m) => m.bodyFields, erase(previewBodyField)),
]);

final openApiPreview =
    Shape<OpenApiPreview>('OpenApiPreview', OpenApiPreview.fromJson, [
  Field('apiTitle', (m) => m.apiTitle),
  Field('operationCount', (m) => m.operationCount),
  Field('warnings', (m) => m.warnings),
  Field('baseUrl', (m) => m.baseUrl),
  Field('operations', (m) => m.operations, erase(previewOperation)),
]);

final secret = Shape<Secret>('Secret', Secret.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
  Field('createdAt', (m) => m.createdAt),
]);

final authConnection =
    Shape<AuthConnection>('AuthConnection', AuthConnection.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
  Field('type', (m) => m.type),
  Field('createdAt', (m) => m.createdAt),
]);

final workflowNeedsAttention = Shape<WorkflowNeedsAttention>(
    'WorkflowNeedsAttention', WorkflowNeedsAttention.fromJson, [
  Field('reason', (m) => m.reason),
  Field('at', (m) => m.at),
]);

final workflow = Shape<Workflow>('Workflow', Workflow.fromJson, [
  Field('document', (m) => m.document),
  Field('revision', (m) => m.revision),
  Field('updatedAt', (m) => m.updatedAt),
  Field('publishedVersion', (m) => m.publishedVersion),
  Field('publishedAt', (m) => m.publishedAt),
  Field('hasUnpublishedChanges', (m) => m.hasUnpublishedChanges),
  Field(
      'needsAttention', (m) => m.needsAttention, erase(workflowNeedsAttention)),
]);

final workflowFinding =
    Shape<WorkflowFinding>('WorkflowFinding', WorkflowFinding.fromJson, [
  Field('level', (m) => m.level),
  Field('code', (m) => m.code),
  Field('message', (m) => m.message),
  Field('nodeId', (m) => m.nodeId),
  Field('edgeId', (m) => m.edgeId),
]);

final workflowPublishResult = Shape<WorkflowPublishResult>(
    'WorkflowPublishResult', WorkflowPublishResult.fromJson, [
  Field('published', (m) => m.published),
  Field('version', (m) => m.version),
  Field('publishedAt', (m) => m.publishedAt),
  Field('findings', (m) => m.findings, erase(workflowFinding)),
]);

final workflowRemoved =
    Shape<WorkflowRemoved>('WorkflowRemoved', WorkflowRemoved.fromJson, [
  Field('removed', (m) => m.removed),
]);

final clientToolParameter = Shape<ClientToolDefinitionParameter>(
    'ClientToolDefinitionParameter', ClientToolDefinitionParameter.fromJson, [
  Field('name', (m) => m.name),
  Field('type', (m) => m.type),
  Field('description', (m) => m.description),
  Field('required', (m) => m.required),
  Field('enumValues', (m) => m.enumValues),
  Field('value', (m) => m.value),
]);

final clientTool = Shape<ClientToolDefinition>(
    'ClientToolDefinition', ClientToolDefinition.fromJson, [
  Field('name', (m) => m.name),
  Field('description', (m) => m.description),
  Field('parameters', (m) => m.parameters, erase(clientToolParameter)),
  Field('expectsResponse', (m) => m.expectsResponse),
  Field('timeoutSeconds', (m) => m.timeoutSeconds),
  Field('assignments', (m) => m.assignments, erase(toolAssignment)),
]);

final variableUsage =
    Shape<VariableUsage>('VariableUsage', VariableUsage.fromJson, [
  Field('name', (m) => m.name),
  Field('usedIn', (m) => m.usedIn),
]);

final widgetLook = Shape<WidgetLook>('WidgetLook', WidgetLook.fromJson, [
  Field('theme', (m) => m.theme),
  Field('position', (m) => m.position),
]);

final agentWidgetSettings = Shape<AgentWidgetSettings>(
    'AgentWidgetSettings', AgentWidgetSettings.fromJson, [
  Field('publicId', (m) => m.publicId),
  Field('enabled', (m) => m.enabled),
  Field('mode', (m) => m.mode),
  Field('allowedOrigins', (m) => m.allowedOrigins),
  Field('look', (m) => m.look, erase(widgetLook)),
]);

final voiceDisplayName =
    Shape<VoiceDisplayName>('VoiceDisplayName', VoiceDisplayName.fromJson, [
  Field('en', (m) => m.en),
  Field('ar', (m) => m.ar),
]);

final agentVoice = Shape<AgentVoice>('AgentVoice', AgentVoice.fromJson, [
  Field('id', (m) => m.id),
  Field('name', (m) => m.name),
  Field('displayName', (m) => m.displayName, erase(voiceDisplayName)),
  Field('dialect', (m) => m.dialect),
  Field('gender', (m) => m.gender),
  Field('language', (m) => m.language),
  Field('type', (m) => m.type),
]);

final llmModel = Shape<LlmModel>('LlmModel', LlmModel.fromJson, [
  Field('provider', (m) => m.provider),
  Field('model', (m) => m.model),
  Field('label', (m) => m.label),
  Field('deprecatesAt', (m) => m.deprecatesAt),
]);

final tokenPrices = Shape<TokenPrices>('TokenPrices', TokenPrices.fromJson, [
  Field('input', (m) => m.input),
  Field('output', (m) => m.output),
  Field('cachedInput', (m) => m.cachedInput),
  Field('cacheWrite', (m) => m.cacheWrite),
]);

final llmEstimate = Shape<LlmEstimate>('LlmEstimate', LlmEstimate.fromJson, [
  Field('model', (m) => m.model),
  Field('creditsPerMinute', (m) => m.creditsPerMinute),
  Field('creditsPerMillionOnYourPlan', (m) => m.creditsPerMillionOnYourPlan,
      erase(tokenPrices)),
  Field('creditsPerMillionAtCurrentRate',
      (m) => m.creditsPerMillionAtCurrentRate, erase(tokenPrices)),
]);

/// Each 200 response's `data`, and the model the SDK parses it into.
final responses = <(String, String, Shape<Object>)>[
  ('/v1/text-to-speech', 'post', erase(jobInitiated)),
  ('/v1/text-to-speech/sync', 'post', erase(ttsResult)),
  ('/v1/text-to-speech/voices', 'get', erase(voiceList)),
  ('/v1/text-to-speech/jobs/{jobId}', 'get', erase(ttsJob)),
  ('/v1/text-to-speech/jobs/{jobId}', 'delete', erase(deleteResult)),
  ('/v1/speech-to-text', 'post', erase(jobInitiated)),
  ('/v1/speech-to-text/sync', 'post', erase(sttResult)),
  ('/v1/speech-to-text/jobs/{jobId}', 'get', erase(sttJob)),
  ('/v1/speech-to-text/jobs/{jobId}', 'delete', erase(deleteResult)),
  ('/v1/sound-cleaning', 'post', erase(cleanJob)),
  ('/v1/sound-cleaning/jobs/{jobId}', 'get', erase(cleanJob)),
  ('/v1/sound-cleaning/jobs/{jobId}', 'delete', erase(deleteResult)),
  ('/v1/widgets/{publicId}/tickets', 'post', erase(widgetTicket)),
  ('/v1/agents/{agentId}/sessions', 'post', erase(startedAgentSession)),
  (
    '/v1/agents/{agentId}/sessions/{sessionId}',
    'get',
    erase(agentSessionDetail)
  ),
  (
    '/v1/agents/{agentId}/sessions/{sessionId}/end',
    'post',
    erase(agentSessionDetail)
  ),
  ('/v1/agents', 'post', erase(agent)),
  ('/v1/agents/compare', 'get', erase(agentComparison)),
  ('/v1/agents/{agentId}', 'get', erase(agent)),
  ('/v1/agents/{agentId}', 'patch', erase(agent)),
  ('/v1/agents/{agentId}/duplicate', 'post', erase(agent)),
  ('/v1/agents/{agentId}/archive', 'post', erase(agent)),
  ('/v1/agents/{agentId}/restore', 'post', erase(agent)),
  (
    '/v1/agents/{agentId}/conversations/{sessionId}',
    'get',
    erase(conversationDetail)
  ),
  (
    '/v1/agents/{agentId}/conversations/{sessionId}/recording',
    'get',
    erase(recordingLink)
  ),
  ('/v1/agents/{agentId}/test-runs/{testRunId}', 'get', erase(testRunDetail)),
  ('/v1/agents/{agentId}/knowledge/text', 'post', erase(knowledgeItem)),
  ('/v1/agents/{agentId}/knowledge/web', 'post', erase(knowledgeItem)),
  ('/v1/agents/{agentId}/rag', 'patch', erase(ragSettings)),
  ('/v1/agents/{agentId}/tools', 'get', erase(agentToolList)),
  ('/v1/agents/{agentId}/tools/attach', 'post', erase(agentToolList)),
  ('/v1/agents/{agentId}/tools/detach', 'post', erase(agentToolList)),
  (
    '/v1/agents/{agentId}/tools/{toolId}/assignments',
    'put',
    erase(agentToolList)
  ),
  ('/v1/tools/{toolId}', 'get', erase(tool)),
  ('/v1/tools/webhook', 'post', erase(tool)),
  ('/v1/tools/openapi', 'post', erase(tool)),
  ('/v1/tools/openapi/preview', 'post', erase(openApiPreview)),
  ('/v1/agents/{agentId}/workflow', 'get', erase(workflow)),
  ('/v1/agents/{agentId}/workflow', 'delete', erase(workflowRemoved)),
  ('/v1/agents/{agentId}/workflow/draft', 'put', erase(workflow)),
  (
    '/v1/agents/{agentId}/workflow/publish',
    'post',
    erase(workflowPublishResult)
  ),
  ('/v1/agents/{agentId}/workflow/discard', 'post', erase(workflow)),
  ('/v1/agents/{agentId}/variables/{name}/rename', 'post', erase(agent)),
  ('/v1/agents/{agentId}/widget', 'get', erase(agentWidgetSettings)),
  ('/v1/llm/estimate', 'get', erase(llmEstimate)),
];

final lists = <(String, Shape<Object>)>[
  ('/v1/text-to-speech/jobs', erase(ttsJob)),
  ('/v1/speech-to-text/jobs', erase(sttJob)),
  ('/v1/sound-cleaning/jobs', erase(cleanJob)),
  ('/v1/agents', erase(agentSummary)),
  ('/v1/agents/{agentId}/conversations', erase(conversation)),
  ('/v1/tools', erase(tool)),
  ('/v1/secrets', erase(secret)),
  ('/v1/auth-connections', erase(authConnection)),
  ('/v1/agent-voices', erase(agentVoice)),
];

/// Each JSON-array response's `data`, and the model of its items.
final arrays = <(String, Shape<Object>)>[
  ('/v1/agents/{agentId}/sessions', erase(activeAgentSession)),
  ('/v1/agents/{agentId}/conversations/{sessionId}/transcript', erase(message)),
  ('/v1/agents/{agentId}/test-runs', erase(testRun)),
  ('/v1/agents/{agentId}/knowledge', erase(knowledgeItem)),
  ('/v1/agents/{agentId}/client-tools', erase(clientTool)),
  ('/v1/agents/{agentId}/greeting-presets', erase(greetingPreset)),
  ('/v1/agents/{agentId}/variable-usage', erase(variableUsage)),
  ('/v1/llm/models', erase(llmModel)),
];

/// Changes that answer with the whole list, as their GET does.
final arrayChanges = <(String, String, Shape<Object>)>[
  ('/v1/agents/{agentId}/client-tools', 'post', erase(clientTool)),
  ('/v1/agents/{agentId}/client-tools/{name}', 'patch', erase(clientTool)),
  ('/v1/agents/{agentId}/client-tools/{name}', 'delete', erase(clientTool)),
  ('/v1/agents/{agentId}/greeting-presets/{key}', 'put', erase(greetingPreset)),
  (
    '/v1/agents/{agentId}/greeting-presets/{key}',
    'delete',
    erase(greetingPreset)
  ),
];

void main() {
  group('every documented field is modelled and parsed', () {
    for (final (path, method, shape) in responses) {
      test('${method.toUpperCase()} $path → ${shape.name}', () {
        shape.verify(dataSchema(path, method));
      });
    }
    for (final (path, shape) in lists) {
      test('GET $path items → ${shape.name}', () {
        final schema = dataSchema(path, 'get');
        final props = schemaProperties(schema);
        expect(props.keys.toSet(), {'items', 'total'});
        shape.verify((props['items']!['items']! as Map).cast());
      });
    }
  });

  group('every documented array item is modelled and parsed', () {
    for (final (path, shape) in arrays) {
      test('GET $path items → ${shape.name}', () {
        final schema = dataSchema(path, 'get');
        expect(schema['type'], 'array');
        shape.verify((schema['items']! as Map).cast());
      });
    }
    for (final (path, method, shape) in arrayChanges) {
      test('${method.toUpperCase()} $path items → ${shape.name}', () {
        final schema = dataSchema(path, method);
        expect(schema['type'], 'array');
        shape.verify((schema['items']! as Map).cast());
      });
    }
  });

  test('GET /v1/agents/compare overview values → AgentOverview', () {
    final overview =
        schemaProperties(dataSchema('/v1/agents/compare', 'get'))['overview']!;
    agentOverview.verify((overview['additionalProperties']! as Map).cast());
  });

  test('a nested agent is an Agent, and a list item an AgentSummary', () {
    final comparison = AgentComparison.fromJson(
        exampleData('/v1/agents/compare', 'get')! as Map<String, Object?>,
        requestId: 'req-c');
    expect(comparison.requestId, 'req-c');
    expect(comparison.agents!.first, isA<Agent>());
    expect(Agent.fromJson({'id': 'a1'}), isA<AgentSummary>());
    expect(() => Agent.fromJson({'name': 'x'}), throwsFormatException);
    expect(() => AgentSummary.fromJson({}), throwsFormatException);
  });

  test('results carry the request ID', () {
    final example =
        exampleFor(dataSchema('/v1/text-to-speech/jobs/{jobId}', 'get'))!
            as Map<String, Object?>;
    final job = TtsJob.fromJson(example, requestId: 'req-9');
    expect(job.requestId, 'req-9');
    expect(job.toJson(), example);
    final voices = VoiceList.fromJson(
      exampleFor(dataSchema('/v1/text-to-speech/voices', 'get'))!
          as Map<String, Object?>,
      requestId: 'req-v',
    );
    expect(voices.requestId, 'req-v');
    expect(voices.first.requestId, 'req-v');
    expect(voices, hasLength(1));
    expect(voices[0].id, isNotEmpty);
  });

  test('values from the examples', () {
    final job = TtsJob.fromJson(
        exampleFor(dataSchema('/v1/text-to-speech/jobs/{jobId}', 'get'))!
            as Map<String, Object?>);
    expect(job.createdAt, DateTime.utc(2026, 9, 15, 10, 21, 4, 512));
    expect(job.creditsConsumed, 41);
    expect(job.status, JobStatus.completed);
    expect(job.stream!.synthesisRequestId, 'reply-1');
    expect(job.stream!.cancelled, isTrue);

    final stt = SttResult.fromJson(
        exampleFor(dataSchema('/v1/speech-to-text/sync', 'post'))!
            as Map<String, Object?>);
    expect(stt.terminology!.rawText, isNotNull);
    expect(stt.terminology!.edits!.first.replacement, 'Emirates NBD');
    expect(stt.terminology!.edits!.first.start, 32);
    expect(stt.segments!.first.speaker, 'spk0');
    expect(stt.id, stt.jobId);

    final sttJob = SttJob.fromJson(
        exampleFor(dataSchema('/v1/speech-to-text/jobs/{jobId}', 'get'))!
            as Map<String, Object?>);
    expect(sttJob.audioUrl, startsWith('https://'));
    expect(sttJob.stream!.sessionId, isNotEmpty);

    final started = StartedAgentSession.fromJson(
        exampleFor(dataSchema('/v1/agents/{agentId}/sessions', 'post'))!
            as Map<String, Object?>);
    expect(started.channel, AgentChannel.voice);
    expect(started.status, AgentSessionStatus.active);
    expect(started.endedAt, DateTime.utc(2026, 11, 7, 10, 30));
    expect(started.startedAt, DateTime.utc(2026, 11, 7, 10));
    expect(started, isA<AgentSession>());
  });

  test('the JSON transcript export matches the documented example', () {
    final content = (((((openapi['paths']!
            as Map)['/v1/speech-to-text/jobs/{jobId}/export'] as Map)['get']
        as Map)['responses'] as Map)['200'] as Map)['content'] as Map;
    final example = ((content['application/json'] as Map)['example'] as Map)
        .cast<String, Object?>();
    final export = TranscriptExport.fromJson(example);
    expect(export.speakers!.first.label, 'Speaker 1');
    expect(export.segments![1].speakerLabel, 'Speaker 2');
    expect(export.text, isNotEmpty);
    expect(export.durationSeconds, 312.4);
    expect(example.keys.toSet(), {
      'id',
      'fileName',
      'durationSeconds',
      'language',
      'text',
      'speakers',
      'segments',
    });
    expect(
        (example['speakers']! as List)
            .cast<Map<Object?, Object?>>()
            .first
            .keys
            .toSet(),
        {'id', 'label', 'talkTime'});
    expect(
        (example['segments']! as List)
            .cast<Map<Object?, Object?>>()
            .first
            .keys
            .toSet(),
        {'start', 'end', 'speaker', 'speakerLabel', 'text'});
  });

  group('lenient parsing', () {
    test('missing fields are null and unknown fields are kept', () {
      final job = SttJob.fromJson({
        'id': 'j1',
        'status': 'processing',
        'newField': {'x': 1}
      });
      expect(job.transcription, isNull);
      expect(job.segments, isNull);
      expect(job.stream, isNull);
      expect(job.raw['newField'], {'x': 1});
    });

    test('unknown enum values are kept', () {
      final job = TtsJob.fromJson({'id': 'j', 'status': 'queued'});
      expect(job.status.value, 'queued');
      expect(job.status.isKnown, isFalse);
      expect(job.status.isTerminal, isFalse);
      expect(job.status, JobStatus('queued'));
      expect(identical(JobStatus('failed'), JobStatus.failed), isTrue);
      final session = AgentSession.fromJson(
          {'id': 's', 'status': 'paused', 'channel': 'video'});
      expect(session.status.value, 'paused');
      expect(session.status.isOver, isTrue);
      expect(session.channel!.value, 'video');
      expect(session.channel!.isKnown, isFalse);
      expect(AgentSessionStatus('out_of_credits'),
          AgentSessionStatus.outOfCredits);
    });

    test('a missing ID or status is a FormatException', () {
      expect(() => TtsJob.fromJson({'status': 'completed'}),
          throwsFormatException);
      expect(() => SttJob.fromJson({'id': 'x'}), throwsFormatException);
      expect(() => CleanJob.fromJson({}), throwsFormatException);
      expect(() => Voice.fromJson({'name': 'x'}), throwsFormatException);
      expect(
          () => StartedAgentSession.fromJson({'id': 's', 'status': 'active'}),
          throwsFormatException);
      expect(() => ConversationDetail.fromJson({'status': 'open'}),
          throwsFormatException);
      expect(() => Message.fromJson({'text': 'x'}), throwsFormatException);
      expect(() => RecordingLink.fromJson({'format': 'wav'}),
          throwsFormatException);
      expect(() => TestRunDetail.fromJson({}), throwsFormatException);
    });

    test('numbers', () {
      expect(readDouble(3), 3.0);
      expect(readDouble('4.25'), 4.25);
      expect(readDouble(' 7 '), 7.0);
      expect(readDouble('x'), isNull);
      expect(readDouble(true), isNull);
      expect(readInt(41), 41);
      expect(readInt(41.0), 41);
      expect(readInt('26'), 26);
      expect(readInt('26.0'), 26);
      expect(readInt(1.5), isNull); // never silently rounded
      expect(readInt(double.nan), isNull);
      expect(readBool(true), isTrue);
      expect(readBool('false'), isFalse);
      expect(readBool(1), isTrue);
      expect(readBool('yes'), isNull);
    });

    test('timestamps', () {
      expect(readDateTime('2026-09-15T10:21:04.512Z'),
          DateTime.utc(2026, 9, 15, 10, 21, 4, 512));
      expect(readDateTime('2026-09-15T10:21:04Z'),
          DateTime.utc(2026, 9, 15, 10, 21, 4));
      expect(readDateTime('2026-09-15T10:21:04.1+02:00'),
          DateTime.utc(2026, 9, 15, 8, 21, 4, 100));
      expect(readDateTime('2026-09-15T10:21:04-0130'),
          DateTime.utc(2026, 9, 15, 11, 51, 4));
      expect(readDateTime('2026-09-15T10:21:04.123456789Z'),
          DateTime.utc(2026, 9, 15, 10, 21, 4, 123, 456));
      expect(
          readDateTime('2026-09-15 10:21'), DateTime.utc(2026, 9, 15, 10, 21));
      expect(readDateTime('2026-09-15'), DateTime.utc(2026, 9, 15));
      expect(readDateTime('2026-09-15T10:21:04'),
          DateTime.utc(2026, 9, 15, 10, 21, 4));
      expect(readDateTime('yesterday'), isNull);
      expect(readDateTime('2026-13-45T00:00:00Z'), isNull);
      expect(readDateTime('2026-02-30'), isNull);
      expect(readDateTime(12), isNull);
    });

    test('unparseable values stay in raw', () {
      final job = TtsJob.fromJson({
        'id': 'j',
        'status': 'completed',
        'createdAt': 'soon',
        'creditsConsumed': 'n/a',
      });
      expect(job.createdAt, isNull);
      expect(job.creditsConsumed, isNull);
      expect(job.raw['createdAt'], 'soon');
    });

    test('lists skip entries that are not objects', () {
      final result = SttResult.fromJson({
        'jobId': 'j',
        'status': 'completed',
        'segments': [
          {'start': 1, 'end': 2, 'text': 'hi', 'speaker': null},
          'junk',
        ],
      });
      expect(result.segments, hasLength(1));
      expect(result.segments!.first.speaker, isNull);
    });

    test('raw is read-only', () {
      final job = TtsJob.fromJson({'id': 'j', 'status': 'completed'});
      expect(() => job.raw['id'] = 'x', throwsUnsupportedError);
    });
  });

  test('toString shows no secrets, links or content', () {
    final started = StartedAgentSession.fromJson({
      'id': 'session-1',
      'agentId': 'agent-1',
      'channel': 'voice',
      'status': 'active',
      'startedAt': '2026-11-07T10:00:00.000Z',
      'endedAt': null,
      'token': 'room-token-secret-value',
      'wsUrl': 'wss://rooms.example.com',
      'greeting': null,
    });
    expect(started.token, 'room-token-secret-value');
    expect(started.toString(), isNot(contains('room-token')));
    expect(started.toString(), contains('session-1'));
    final ticket = WidgetTicket.fromJson(
        {'ticket': 'wtk_secret_ticket', 'expiresAt': '2026-10-19T09:30:00Z'});
    expect(ticket.toString(), isNot(contains('wtk_secret_ticket')));
    final job = TtsJob.fromJson({
      'id': 'j',
      'status': 'completed',
      'text': 'private words',
      'audioUrl': signedUrl,
    });
    expect(job.toString(), isNot(contains('private words')));
    expect(job.toString(), isNot(contains('sig=')));
    final link = RecordingLink.fromJson({
      'url': 'https://storage.example.com/r.wav?sig=do-not-print',
      'expiresAt': '2026-11-02T10:15:00Z',
    });
    expect(link.toString(), isNot(contains('do-not-print')));
    final message = Message.fromJson(
        {'id': 'm1', 'text': 'private words', 'sender': 'bot'});
    expect(message.toString(), isNot(contains('private words')));
    final conversation = ConversationDetail.fromJson(
        {'id': 'c1', 'summary': 'private words', 'contactId': '+971500000000'});
    expect(conversation.toString(), isNot(contains('private words')));
    expect(conversation.toString(), isNot(contains('+971')));
  });
}
