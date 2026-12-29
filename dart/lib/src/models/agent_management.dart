/// Response models for agent management: agents and their settings, their
/// conversations and test runs, their knowledge and tools, their workflow,
/// client tools and variables, their widget, the voices and language models
/// they can use, and the workspace's tools, secrets and auth connections.
///
/// Field names are the API's own. Every field reads as `null` when the API
/// leaves it out or sends something unexpected, and [ApiObject.raw] keeps
/// the JSON as received. Enum values (`status`, `greetingMode`, `kind`, ...)
/// are plain strings: expect values added later.
library;

import 'dart:convert';

import 'base.dart';

Object? _scalar(Object? value) =>
    value is String || value is num || value is bool ? value : null;

// --- Parts of an agent -------------------------------------------------------

/// The agent's default voice. [name] is `null` when the voice is gone.
final class AgentVoiceRef extends ApiObject {
  /// Parses the API's JSON.
  AgentVoiceRef.fromJson(super.raw)
      : id = readString(raw['id']),
        name = readString(raw['name']);

  /// The voice ID.
  final String? id;

  /// The voice name.
  final String? name;
}

/// The language model the agent thinks with.
final class AgentLlm extends ApiObject {
  /// Parses the API's JSON.
  AgentLlm.fromJson(super.raw)
      : provider = readString(raw['provider']),
        model = readString(raw['model']),
        temperature = readDouble(raw['temperature']),
        reasoningEffort = readString(raw['reasoningEffort']);

  /// The model's provider.
  final String? provider;

  /// The model, from `llm.models`.
  final String? model;

  /// The sampling temperature.
  final double? temperature;

  /// The reasoning effort, or `null` for the model's default.
  final String? reasoningEffort;
}

/// The first seconds of a call.
final class AgentOpening extends ApiObject {
  /// Parses the API's JSON.
  AgentOpening.fromJson(super.raw)
      : firstSpeaker = readString(raw['firstSpeaker']),
        speakAfterSeconds = readDouble(raw['speakAfterSeconds']),
        instructions = readString(raw['instructions']),
        interruptible = readBool(raw['interruptible']);

  /// `agent` or `caller`.
  final String? firstSpeaker;

  /// How long the agent waits before it speaks first.
  final double? speakAfterSeconds;

  /// How the opening plays.
  final String? instructions;

  /// Whether the caller can cut into the opening.
  final bool? interruptible;
}

/// A saved opening line, per language in [texts].
final class GreetingPreset extends ApiResult {
  /// Parses the API's JSON.
  GreetingPreset.fromJson(super.raw, {super.requestId})
      : key = readString(raw['key']),
        texts = readObject(raw['texts']),
        isDefault = readBool(raw['isDefault']);

  /// The key a session start names it by.
  final String? key;

  /// The opening line per language.
  final Map<String, Object?>? texts;

  /// Whether the agent opens with it when a start names no opening.
  final bool? isDefault;
}

/// A dynamic variable. A `secret` variable never has a default.
final class AgentVariable extends ApiObject {
  /// Parses the API's JSON.
  AgentVariable.fromJson(super.raw)
      : name = readString(raw['name']),
        kind = readString(raw['kind']),
        type = readString(raw['type']),
        enumValues = readStrings(raw['enumValues']),
        required = readBool(raw['required']),
        defaultValue = _scalar(raw['default']),
        description = readString(raw['description']);

  /// The name used as `{{ name }}`.
  final String? name;

  /// `input`, `state` or `secret`.
  final String? kind;

  /// `string`, `number`, `boolean` or `enum`.
  final String? type;

  /// The allowed values, for type `enum`.
  final List<String>? enumValues;

  /// Whether a session must give this value.
  final bool? required;

  /// The API's `default`: a string, number or boolean used when a session
  /// gives none.
  final Object? defaultValue;

  /// A note for people who edit the agent.
  final String? description;
}

/// Something worth a look, never an error, such as a `{{ name }}` that
/// isn't declared.
final class VariableWarning extends ApiObject {
  /// Parses the API's JSON.
  VariableWarning.fromJson(super.raw)
      : code = readString(raw['code']),
        variable = readString(raw['variable']),
        where = readString(raw['where']);

  /// Such as `undefined_variable`.
  final String? code;

  /// The variable's name.
  final String? variable;

  /// Where it was found.
  final String? where;
}

/// A voice the agent speaks with, and its tuning.
final class AgentVoiceSettings extends ApiObject {
  /// Parses the API's JSON.
  AgentVoiceSettings.fromJson(super.raw)
      : voiceId = readString(raw['voiceId']),
        language = readString(raw['language']),
        isDefault = readBool(raw['isDefault']),
        speed = readDouble(raw['speed']),
        cfg = readDouble(raw['cfg']),
        numSteps = readInt(raw['numSteps']),
        tashkeel = readBool(raw['tashkeel']),
        expressiveness = readInt(raw['expressiveness']);

  /// The voice ID.
  final String? voiceId;

  /// The language the agent replies in with this voice.
  final String? language;

  /// Whether this is the default voice.
  final bool? isDefault;

  /// The speaking speed.
  final double? speed;

  /// How closely the voice follows the text.
  final double? cfg;

  /// The synthesis steps.
  final int? numSteps;

  /// Whether Arabic text gets diacritics before it is spoken.
  final bool? tashkeel;

  /// How expressive the voice is.
  final int? expressiveness;
}

/// When the agent answers, in minutes after local midnight.
final class WorkingHours extends ApiObject {
  /// Parses the API's JSON.
  WorkingHours.fromJson(super.raw)
      : enabled = readBool(raw['enabled']),
        startMinute = readInt(raw['startMinute']),
        endMinute = readInt(raw['endMinute']);

  /// Whether working hours apply.
  final bool? enabled;

  /// The first minute the agent answers.
  final int? startMinute;

  /// The minute it stops answering.
  final int? endMinute;
}

/// Limits on voice calls. A `null` limit is no cap.
final class CallLimits extends ApiObject {
  /// Parses the API's JSON.
  CallLimits.fromJson(super.raw)
      : maxDurationSeconds = readInt(raw['maxDurationSeconds']),
        idleTimeoutSeconds = readInt(raw['idleTimeoutSeconds']),
        concurrencyLimit = readInt(raw['concurrencyLimit']),
        dailyLimit = readInt(raw['dailyLimit']);

  /// The longest call.
  final int? maxDurationSeconds;

  /// Silence before the agent ends the call.
  final int? idleTimeoutSeconds;

  /// Calls at the same time, or `null` for no cap.
  final int? concurrencyLimit;

  /// Calls a day, or `null` for no cap.
  final int? dailyLimit;
}

/// Limits on chats. A `null` limit is no cap.
final class ChatLimits extends ApiObject {
  /// Parses the API's JSON.
  ChatLimits.fromJson(super.raw)
      : maxDurationSeconds = readInt(raw['maxDurationSeconds']),
        maxMessages = readInt(raw['maxMessages']),
        concurrencyLimit = readInt(raw['concurrencyLimit']),
        dailyLimit = readInt(raw['dailyLimit']);

  /// The longest chat.
  final int? maxDurationSeconds;

  /// The most messages in one chat.
  final int? maxMessages;

  /// Chats at the same time, or `null` for no cap.
  final int? concurrencyLimit;

  /// Chats a day, or `null` for no cap.
  final int? dailyLimit;
}

/// Call settings: recording, number reading, working hours and limits.
final class AgentSettings extends ApiObject {
  /// Parses the API's JSON.
  AgentSettings.fromJson(super.raw)
      : recordCalls = readBool(raw['recordCalls']),
        normalizeNumbers = readBool(raw['normalizeNumbers']),
        timeZone = readString(raw['timeZone']),
        workingHours = readModel(raw['workingHours'], WorkingHours.fromJson),
        limits = readModel(raw['limits'], CallLimits.fromJson),
        chatLimits = readModel(raw['chatLimits'], ChatLimits.fromJson);

  /// Whether calls are recorded.
  final bool? recordCalls;

  /// Whether numbers are read out as words.
  final bool? normalizeNumbers;

  /// The time zone of [workingHours].
  final String? timeZone;

  /// When the agent answers.
  final WorkingHours? workingHours;

  /// Limits on voice calls.
  final CallLimits? limits;

  /// Limits on chats.
  final ChatLimits? chatLimits;
}

/// How the agent answers from its knowledge.
final class AgentRag extends ApiObject {
  /// Parses the API's JSON.
  AgentRag.fromJson(super.raw)
      : enabled = readBool(raw['enabled']),
        topK = readInt(raw['topK']),
        minSimilarity = readDouble(raw['minSimilarity']);

  /// Whether the agent answers from its knowledge.
  final bool? enabled;

  /// How many passages it reads per answer.
  final int? topK;

  /// The lowest similarity a passage needs.
  final double? minSimilarity;
}

/// How the agent looks things up in your databases.
final class AgentDbTools extends ApiObject {
  /// Parses the API's JSON.
  AgentDbTools.fromJson(super.raw)
      : enabled = readBool(raw['enabled']),
        topK = readInt(raw['topK']),
        scoreThreshold = readDouble(raw['scoreThreshold']),
        resourceIds = readStrings(raw['resourceIds']);

  /// Whether lookups are on.
  final bool? enabled;

  /// How many rows a lookup returns.
  final int? topK;

  /// The lowest score a row needs.
  final double? scoreThreshold;

  /// The linked databases; empty means none.
  final List<String>? resourceIds;
}

/// What the agent says while a lookup runs or a reply is slow. An empty
/// list uses the default lines.
final class AgentFillers extends ApiObject {
  /// Parses the API's JSON.
  AgentFillers.fromJson(super.raw)
      : enabled = readBool(raw['enabled']),
        ack = readStrings(raw['ack']),
        hold = readStrings(raw['hold']),
        think = readStrings(raw['think']),
        thinkSympathy = readStrings(raw['thinkSympathy']);

  /// Whether fillers are on.
  final bool? enabled;

  /// Short acknowledgements.
  final List<String>? ack;

  /// Lines while the caller waits.
  final List<String>? hold;

  /// Lines while the agent thinks.
  final List<String>? think;

  /// Lines while the agent thinks, for an upset caller.
  final List<String>? thinkSympathy;
}

/// How callers can cut in while the agent speaks.
final class AgentInterruption extends ApiObject {
  /// Parses the API's JSON.
  AgentInterruption.fromJson(super.raw)
      : mode = readString(raw['mode']),
        minWords = readInt(raw['minWords']),
        minSpeechSeconds = readDouble(raw['minSpeechSeconds']),
        resumeAfterSeconds = readDouble(raw['resumeAfterSeconds']),
        ignoreBackchannels = readBool(raw['ignoreBackchannels']),
        extraIgnoreWords = readStrings(raw['extraIgnoreWords']);

  /// `off`, `smart` or `fast`.
  final String? mode;

  /// The fewest words that interrupt.
  final int? minWords;

  /// The shortest speech that interrupts.
  final double? minSpeechSeconds;

  /// When the agent goes on after a false interruption.
  final double? resumeAfterSeconds;

  /// Whether "mm-hm" and the like are ignored.
  final bool? ignoreBackchannels;

  /// More words that never interrupt.
  final List<String>? extraIgnoreWords;
}

/// The face for avatar calls.
final class AgentAvatar extends ApiObject {
  /// Parses the API's JSON.
  AgentAvatar.fromJson(super.raw)
      : provider = readString(raw['provider']),
        avatarId = readString(raw['avatarId']),
        avatarModel = readString(raw['avatarModel']),
        videoQuality = readString(raw['videoQuality']);

  /// `anam`, `tavus` or `liveavatar`.
  final String? provider;

  /// The avatar at the provider.
  final String? avatarId;

  /// The provider's model, or `null` for its default.
  final String? avatarModel;

  /// The video quality, or `null` for the provider's default.
  final String? videoQuality;
}

/// The workflow state. `agents.workflow.get` has the document.
final class AgentWorkflowSummary extends ApiObject {
  /// Parses the API's JSON.
  AgentWorkflowSummary.fromJson(super.raw)
      : published = readBool(raw['published']),
        needsAttention = readBool(raw['needsAttention']);

  /// Whether a workflow is published.
  final bool? published;

  /// Whether the workflow needs a fix.
  final bool? needsAttention;
}

/// A workspace member. A change made with an API key names the member who
/// created the key.
final class UserRef extends ApiObject {
  /// Parses the API's JSON.
  UserRef.fromJson(super.raw)
      : id = readString(raw['id']),
        name = readString(raw['name']);

  /// The member's ID.
  final String? id;

  /// The member's name.
  final String? name;
}

// --- Agents ------------------------------------------------------------------

/// An agent in `agents.list`. `agents.get` returns the full [Agent].
base class AgentSummary extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  AgentSummary.fromJson(Map<String, Object?> json, {String? requestId})
      : this._(json, requestId, 'AgentSummary');

  AgentSummary._(super.raw, String? requestId, String model)
      : id = requireString(raw, 'id', model),
        name = readString(raw['name']),
        description = readString(raw['description']),
        status = readString(raw['status']),
        voice = readModel(raw['voice'], AgentVoiceRef.fromJson),
        dialect = readString(raw['dialect']),
        llm = readModel(raw['llm'], AgentLlm.fromJson),
        channelsCount = readInt(raw['channelsCount']),
        sessionsCount = readInt(raw['sessionsCount']),
        updatedAt = readDateTime(raw['updatedAt']),
        super(requestId: requestId);

  /// The agent ID.
  final String id;

  /// The agent name.
  final String? name;

  /// What the agent is for.
  final String? description;

  /// `active` or `archived`.
  final String? status;

  /// The default voice, or `null` when it has none.
  final AgentVoiceRef? voice;

  /// The default voice's dialect.
  final String? dialect;

  /// The language model.
  final AgentLlm? llm;

  /// How many channels the agent is connected to.
  final int? channelsCount;

  /// How many conversations the agent has had.
  final int? sessionsCount;

  /// When the agent last changed, in UTC.
  final DateTime? updatedAt;

  @override
  String toString() => 'AgentSummary(id: $id, name: $name, status: $status)';
}

/// An agent with all its settings: `agents.get`, `create`, `update`,
/// `duplicate`, `archive` and `restore`.
final class Agent extends AgentSummary {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  Agent.fromJson(Map<String, Object?> json, {String? requestId})
      : firstMessage = readString(json['firstMessage']),
        greetingMode = readString(json['greetingMode']),
        opening = readModel(json['opening'], AgentOpening.fromJson),
        greetingPresets =
            readModels(json['greetingPresets'], GreetingPreset.fromJson),
        systemPrompt = readString(json['systemPrompt']),
        variables = readModels(json['variables'], AgentVariable.fromJson),
        variablesOnMissing = readString(json['variablesOnMissing']),
        variableWarnings =
            readModels(json['variableWarnings'], VariableWarning.fromJson),
        voices = readModels(json['voices'], AgentVoiceSettings.fromJson),
        settings = readModel(json['settings'], AgentSettings.fromJson),
        rag = readModel(json['rag'], AgentRag.fromJson),
        dbTools = readModel(json['dbTools'], AgentDbTools.fromJson),
        soundTags = readBool(json['soundTags']),
        fillers = readModel(json['fillers'], AgentFillers.fromJson),
        interruption =
            readModel(json['interruption'], AgentInterruption.fromJson),
        callsOffered = readString(json['callsOffered']),
        avatar = readModel(json['avatar'], AgentAvatar.fromJson),
        workflow = readModel(json['workflow'], AgentWorkflowSummary.fromJson),
        knowledgeCount = readInt(json['knowledgeCount']),
        toolsCount = readInt(json['toolsCount']),
        createdBy = readModel(json['createdBy'], UserRef.fromJson),
        lastModifiedBy = readModel(json['lastModifiedBy'], UserRef.fromJson),
        createdAt = readDateTime(json['createdAt']),
        super._(json, requestId, 'Agent');

  /// The opening line, or `null` when the agent writes its own.
  final String? firstMessage;

  /// `text`, `generated` or `none`.
  final String? greetingMode;

  /// The first seconds of a call.
  final AgentOpening? opening;

  /// The saved opening lines.
  final List<GreetingPreset>? greetingPresets;

  /// The instructions.
  final String? systemPrompt;

  /// The dynamic variables.
  final List<AgentVariable>? variables;

  /// What happens when a session leaves out a variable: `keep`, `empty` or
  /// `reject`.
  final String? variablesOnMissing;

  /// Things worth a look in the variables.
  final List<VariableWarning>? variableWarnings;

  /// The voices and their tuning.
  final List<AgentVoiceSettings>? voices;

  /// Recording, number reading, working hours and limits.
  final AgentSettings? settings;

  /// Answering from knowledge.
  final AgentRag? rag;

  /// Looking things up in your databases.
  final AgentDbTools? dbTools;

  /// Whether sound tags are on.
  final bool? soundTags;

  /// What the agent says while it waits.
  final AgentFillers? fillers;

  /// How callers can cut in.
  final AgentInterruption? interruption;

  /// `voice`, `avatar` or `both`.
  final String? callsOffered;

  /// The face for avatar calls, or `null` when there is none.
  final AgentAvatar? avatar;

  /// The workflow state, or `null` when there is none.
  final AgentWorkflowSummary? workflow;

  /// How many knowledge sources the agent has.
  final int? knowledgeCount;

  /// How many tools the agent has.
  final int? toolsCount;

  /// Who created the agent.
  final UserRef? createdBy;

  /// Who changed it last.
  final UserRef? lastModifiedBy;

  /// When the agent was created, in UTC.
  final DateTime? createdAt;

  @override
  String toString() => 'Agent(id: $id, name: $name, status: $status)';
}

/// An agent's numbers for the last 30 days.
final class AgentOverview extends ApiObject {
  /// Parses the API's JSON.
  AgentOverview.fromJson(super.raw)
      : voiceCalls = readInt(raw['voiceCalls']),
        textConversations = readInt(raw['textConversations']),
        uniqueCustomers = readInt(raw['uniqueCustomers']),
        resolvedPct = readDouble(raw['resolvedPct']),
        avgCallDurationSeconds = readDouble(raw['avgCallDurationSeconds']),
        creditsUsedThisMonth = readInt(raw['creditsUsedThisMonth']),
        replyP50Ms = readDouble(raw['replyP50Ms']),
        replyP95Ms = readDouble(raw['replyP95Ms']);

  /// Voice calls.
  final int? voiceCalls;

  /// Text conversations.
  final int? textConversations;

  /// Different customers.
  final int? uniqueCustomers;

  /// Resolved conversations, 0 to 100, or `null` with none.
  final double? resolvedPct;

  /// The average call length.
  final double? avgCallDurationSeconds;

  /// Credits used this month.
  final int? creditsUsedThisMonth;

  /// The median reply time.
  final double? replyP50Ms;

  /// The 95th percentile reply time.
  final double? replyP95Ms;
}

/// The result of `agents.compare`: the agents in the order you sent, and
/// [overview] keyed by agent ID (the API keys it by the ID in lower case).
final class AgentComparison extends ApiResult {
  /// Parses the API's JSON.
  AgentComparison.fromJson(super.raw, {super.requestId})
      : agents = readModels(raw['agents'], Agent.fromJson),
        overview = switch (readObject(raw['overview'])) {
          final map? => Map.unmodifiable({
              for (final MapEntry(:key, :value) in map.entries)
                if (readObject(value) case final item?)
                  key: AgentOverview.fromJson(item),
            }),
          null => null,
        };

  /// The agents compared.
  final List<Agent>? agents;

  /// Each agent's numbers, keyed by agent ID.
  final Map<String, AgentOverview>? overview;
}

// --- Conversations and test runs ---------------------------------------------

/// A tag a conversation carries.
final class ConversationTag extends ApiObject {
  /// Parses the API's JSON.
  ConversationTag.fromJson(super.raw)
      : id = readString(raw['id']),
        name = readString(raw['name']);

  /// The tag ID.
  final String? id;

  /// The tag name.
  final String? name;
}

/// The workflow a conversation ran. [draft] is `true` for the unpublished
/// draft.
final class ConversationWorkflow extends ApiObject {
  /// Parses the API's JSON.
  ConversationWorkflow.fromJson(super.raw)
      : version = readInt(raw['version']),
        draft = readBool(raw['draft']),
        summary = readObject(raw['summary']);

  /// The workflow version it ran.
  final int? version;

  /// Whether it ran the unpublished draft.
  final bool? draft;

  /// The path it took; `null` until the call ends.
  final Map<String, Object?>? summary;
}

/// A conversation in `agents.conversations.list`. `get` returns the full
/// [ConversationDetail].
///
/// [status] is `open`, `resolved` or `failed`. [channel] is where it
/// happened, such as `web_chat` or `sip_trunk`. Enum values are open:
/// expect new ones.
base class Conversation extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  Conversation.fromJson(Map<String, Object?> json, {String? requestId})
      : this._(json, requestId, 'Conversation');

  Conversation._(super.raw, String? requestId, String model)
      : id = requireString(raw, 'id', model),
        channel = readString(raw['channel']),
        status = readString(raw['status']),
        startedAt = readDateTime(raw['startedAt']),
        durationMs = readDouble(raw['durationMs']),
        rating = readDouble(raw['rating']),
        summary = readString(raw['summary']),
        super(requestId: requestId);

  /// The conversation ID.
  final String id;

  /// Where it happened, such as `web_chat` or `sip_trunk`.
  final String? channel;

  /// `open`, `resolved` or `failed`.
  final String? status;

  /// When it started, in UTC.
  final DateTime? startedAt;

  /// How long it lasted, in milliseconds; `null` while it is open.
  final double? durationMs;

  /// The customer's rating.
  final double? rating;

  /// A short summary.
  final String? summary;

  @override
  String toString() =>
      'Conversation(id: $id, channel: $channel, status: $status)';
}

/// A conversation with its numbers, variables and tags.
///
/// [startVariables] and [finalVariables] never show `secret__` values.
/// [endReason] is open (`end_call`, `user_left`, `idle_timeout`, ...) and
/// `null` while the conversation is open. [credits] and [llmCredits] are
/// `null` when not measured.
final class ConversationDetail extends Conversation {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  ConversationDetail.fromJson(Map<String, Object?> json, {String? requestId})
      : startVariables = readObject(json['startVariables']),
        finalVariables = readObject(json['finalVariables']),
        closeReason = readString(json['closeReason']),
        turns = readInt(json['turns']),
        toolsUsed = readStrings(json['toolsUsed']),
        credits = readDouble(json['credits']),
        endedAt = readDateTime(json['endedAt']),
        endReason = readString(json['endReason']),
        messageCount = readInt(json['messageCount']),
        avgResponseMs = readDouble(json['avgResponseMs']),
        toolCalls = readInt(json['toolCalls']),
        llmCredits = readDouble(json['llmCredits']),
        language = readString(json['language']),
        dialect = readString(json['dialect']),
        tags = readModels(json['tags'], ConversationTag.fromJson),
        workflow = readModel(json['workflow'], ConversationWorkflow.fromJson),
        ratingComment = readString(json['ratingComment']),
        widgetOrigin = readString(json['widgetOrigin']),
        customerName = readString(json['customerName']),
        contactId = readString(json['contactId']),
        super._(json, requestId, 'ConversationDetail');

  /// The variable values it started with.
  final Map<String, Object?>? startVariables;

  /// The variable values when it ended.
  final Map<String, Object?>? finalVariables;

  /// Why it closed; `null` while it is open.
  final String? closeReason;

  /// How many turns it took.
  final int? turns;

  /// The tools the agent used.
  final List<String>? toolsUsed;

  /// The credits it was charged.
  final double? credits;

  /// When it ended, in UTC; `null` while it is open.
  final DateTime? endedAt;

  /// Why it ended; `null` while it is open.
  final String? endReason;

  /// How many messages it had, from both sides.
  final int? messageCount;

  /// The agent's average reply time, in milliseconds.
  final double? avgResponseMs;

  /// How many tool calls the agent made.
  final int? toolCalls;

  /// The part of [credits] that paid for the language model.
  final double? llmCredits;

  /// The language the agent spoke on a voice call.
  final String? language;

  /// The dialect of the voice on a voice call.
  final String? dialect;

  /// The tags it carries.
  final List<ConversationTag>? tags;

  /// The workflow it ran, or `null` when the agent ran without one.
  final ConversationWorkflow? workflow;

  /// The customer's comment with their rating.
  final String? ratingComment;

  /// The site the website widget ran on.
  final String? widgetOrigin;

  /// The customer's name, where the channel gives one.
  final String? customerName;

  /// The customer's address on the channel, such as a phone number.
  final String? contactId;

  @override
  String toString() =>
      'ConversationDetail(id: $id, channel: $channel, status: $status)';
}

/// Where a message sits in the call recording, in milliseconds.
final class MessageAudio extends ApiObject {
  /// Parses the API's JSON.
  MessageAudio.fromJson(super.raw)
      : startMs = readDouble(raw['startMs']),
        endMs = readDouble(raw['endMs']);

  /// Where the message starts.
  final double? startMs;

  /// Where the message ends.
  final double? endMs;
}

/// A client tool the agent called on a turn.
///
/// [outcome] is open: `ok`, `sent`, `timeout`, `unavailable`, `error`.
/// [arguments] and [result] are text, cut to 1 KiB.
final class ClientToolCall extends ApiObject {
  /// Parses the API's JSON.
  ClientToolCall.fromJson(super.raw)
      : name = readString(raw['name']),
        outcome = readString(raw['outcome']),
        durationMs = readDouble(raw['durationMs']),
        arguments = readString(raw['arguments']),
        result = readString(raw['result']);

  /// The client tool.
  final String? name;

  /// How the call went.
  final String? outcome;

  /// How long it took, in milliseconds.
  final double? durationMs;

  /// The arguments the agent sent, as JSON text.
  final String? arguments;

  /// What your app answered, or its error.
  final String? result;
}

/// One message of a conversation or test run.
///
/// [direction] is `inbound` (customer) or `outbound` (agent); [sender] is
/// `customer` or `bot`. [type] is open (`text`, `card`, ...). [audio] is
/// `null` without a recording; [workflow] is `null` when the agent ran
/// without one; [variables] never show `secret__` values. [toString]
/// doesn't show the text.
final class Message extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  Message.fromJson(super.raw, {super.requestId})
      : id = requireString(raw, 'id', 'Message'),
        direction = readString(raw['direction']),
        sender = readString(raw['sender']),
        text = readString(raw['text']),
        createdAt = readDateTime(raw['createdAt']),
        type = readString(raw['type']),
        status = readString(raw['status']),
        latencyMs = readDouble(raw['latencyMs']),
        brainMs = readDouble(raw['brainMs']),
        credits = readDouble(raw['credits']),
        llmCredits = readDouble(raw['llmCredits']),
        tag = readString(raw['tag']),
        audio = readModel(raw['audio'], MessageAudio.fromJson),
        workflow = readObject(raw['workflow']),
        variables = readObject(raw['variables']),
        clientTools = readModels(raw['clientTools'], ClientToolCall.fromJson);

  /// The message ID.
  final String id;

  /// `inbound` or `outbound`.
  final String? direction;

  /// `customer` or `bot`.
  final String? sender;

  /// The message text.
  final String? text;

  /// When it was sent, in UTC. Pass the oldest one you have as the
  /// transcript's `before`.
  final DateTime? createdAt;

  /// What kind of message it is; `text` for spoken or typed turns.
  final String? type;

  /// `received` for the customer, `sent` or a later state for the agent.
  final String? status;

  /// How long the agent took to start its reply, in milliseconds.
  final double? latencyMs;

  /// How long the language model took, in milliseconds.
  final double? brainMs;

  /// The credits this turn cost.
  final double? credits;

  /// The part of [credits] that paid for the language model.
  final double? llmCredits;

  /// A short label of what the turn was about.
  final String? tag;

  /// Where it is in the call recording.
  final MessageAudio? audio;

  /// The workflow step and connections this turn used.
  final Map<String, Object?>? workflow;

  /// The variable values this turn changed.
  final Map<String, Object?>? variables;

  /// The client tools the agent called on this turn, oldest first.
  final List<ClientToolCall>? clientTools;

  @override
  String toString() => 'Message(id: $id, sender: $sender, type: $type)';
}

/// A signed link to a call recording. It stops working at [expiresAt], 15
/// minutes after you asked.
///
/// [url] is a credential: [toString] doesn't show it, so don't log or store
/// it.
final class RecordingLink extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `url`.
  RecordingLink.fromJson(super.raw, {super.requestId})
      : url = requireString(raw, 'url', 'RecordingLink'),
        expiresAt = readDateTime(raw['expiresAt']),
        format = readString(raw['format']),
        durationMs = readDouble(raw['durationMs']);

  /// The signed link. Secret: don't log or store it.
  final String url;

  /// When the link stops working, in UTC.
  final DateTime? expiresAt;

  /// The audio format.
  final String? format;

  /// The recording length, in milliseconds.
  final double? durationMs;

  @override
  String toString() => 'RecordingLink(expiresAt: $expiresAt, format: $format)';
}

/// A test run of an agent. [kind] is `chat` or `voice`; [status] is
/// `running`, `passed`, `failed` or `incomplete` (open: expect new ones).
///
/// [endedAt], the reply times and [plannedTurns] are `null` until they
/// apply.
base class TestRun extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  TestRun.fromJson(Map<String, Object?> json, {String? requestId})
      : this._(json, requestId, 'TestRun');

  TestRun._(super.raw, String? requestId, String model)
      : id = requireString(raw, 'id', model),
        kind = readString(raw['kind']),
        status = readString(raw['status']),
        startedAt = readDateTime(raw['startedAt']),
        endedAt = readDateTime(raw['endedAt']),
        latencyMs = readDouble(raw['latencyMs']),
        replyP50Ms = readDouble(raw['replyP50Ms']),
        replyP95Ms = readDouble(raw['replyP95Ms']),
        turns = readInt(raw['turns']),
        toolsTriggered = readInt(raw['toolsTriggered']),
        toolsTotal = readInt(raw['toolsTotal']),
        plannedTurns = readInt(raw['plannedTurns']),
        super(requestId: requestId);

  /// The test run ID.
  final String id;

  /// `chat` or `voice`.
  final String? kind;

  /// `running`, `passed`, `failed` or `incomplete`.
  final String? status;

  /// When it started, in UTC.
  final DateTime? startedAt;

  /// When it ended, in UTC; `null` while it runs.
  final DateTime? endedAt;

  /// The average reply time, in milliseconds.
  final double? latencyMs;

  /// The median reply time, in milliseconds.
  final double? replyP50Ms;

  /// The 95th percentile reply time, in milliseconds.
  final double? replyP95Ms;

  /// How many turns it took.
  final int? turns;

  /// How many tool calls the agent made.
  final int? toolsTriggered;

  /// How many tools the agent had on.
  final int? toolsTotal;

  /// How many messages a scripted test run was asked to send.
  final int? plannedTurns;

  @override
  String toString() => 'TestRun(id: $id, kind: $kind, status: $status)';
}

/// A test run with its [messages], oldest first.
final class TestRunDetail extends TestRun {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  TestRunDetail.fromJson(Map<String, Object?> json, {String? requestId})
      : messages = readModels(json['messages'], Message.fromJson),
        super._(json, requestId, 'TestRunDetail');

  /// The chat so far, oldest first.
  final List<Message>? messages;

  @override
  String toString() => 'TestRunDetail(id: $id, kind: $kind, status: $status)';
}

// --- Knowledge ---------------------------------------------------------------

/// A knowledge folder or source the agent answers from.
///
/// [kind] is `folder`, `file` or `web`; a web source's [name] shows its host
/// and path only. [status] is the source's indexing status (`pending`,
/// `crawling`, `processing`, `ready`, `failed`, ...; open: expect new ones),
/// and `null` for a folder.
final class KnowledgeItem extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  KnowledgeItem.fromJson(super.raw, {super.requestId})
      : id = requireString(raw, 'id', 'KnowledgeItem'),
        name = readString(raw['name']),
        kind = readString(raw['kind']),
        status = readString(raw['status']);

  /// The folder or source ID.
  final String id;

  /// Its name.
  final String? name;

  /// `folder`, `file` or `web`.
  final String? kind;

  /// The indexing status; `null` for a folder.
  final String? status;

  @override
  String toString() => 'KnowledgeItem(id: $id, kind: $kind, status: $status)';
}

/// How the agent answers from its knowledge, as `agents.knowledge.setRag`
/// saved it.
final class RagSettings extends ApiResult {
  /// Parses the API's JSON.
  RagSettings.fromJson(super.raw, {super.requestId})
      : enabled = readBool(raw['enabled']),
        topK = readInt(raw['topK']),
        minSimilarity = readDouble(raw['minSimilarity']);

  /// Whether the agent answers from its knowledge.
  final bool? enabled;

  /// How many passages it reads per answer.
  final int? topK;

  /// The lowest similarity a passage needs.
  final double? minSimilarity;
}

// --- Tools on an agent -------------------------------------------------------

/// A built-in tool and whether the agent can use it.
///
/// [key] is open: `web_search`, `dialect_detection`, `end_conversation`,
/// `transfer_to_human`, ...
final class SystemTool extends ApiObject {
  /// Parses the API's JSON.
  SystemTool.fromJson(super.raw)
      : key = readString(raw['key']),
        name = readString(raw['name']),
        enabled = readBool(raw['enabled']);

  /// The tool's key, such as `web_search`.
  final String? key;

  /// The tool's name.
  final String? name;

  /// Whether the agent can use it.
  final bool? enabled;
}

/// A response field ([path], such as `order.status`) saved into the state
/// variable [variable].
final class ToolAssignment extends ApiObject {
  /// Parses the API's JSON.
  ToolAssignment.fromJson(super.raw)
      : path = readString(raw['path']),
        variable = readString(raw['variable']);

  /// Where the value sits in the tool's JSON answer.
  final String? path;

  /// The state variable that receives it.
  final String? variable;
}

/// A workspace tool attached to the agent. Its URL and credentials are never
/// shown here.
///
/// [type] is `webhook`, `openapi` or `integration`. [assignments] are the
/// response fields this agent saves into its state variables after the
/// tool's successful call.
final class AttachedTool extends ApiObject {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  AttachedTool.fromJson(super.raw)
      : id = requireString(raw, 'id', 'AttachedTool'),
        name = readString(raw['name']),
        type = readString(raw['type']),
        description = readString(raw['description']),
        assignments = readModels(raw['assignments'], ToolAssignment.fromJson);

  /// The tool ID.
  final String id;

  /// The tool's name.
  final String? name;

  /// `webhook`, `openapi` or `integration`.
  final String? type;

  /// What the tool does.
  final String? description;

  /// What this agent saves from the tool's answer.
  final List<ToolAssignment>? assignments;
}

/// The agent's tools: the built-in ones ([system]) and the workspace tools
/// attached to it ([attached]).
final class AgentToolList extends ApiResult {
  /// Parses the API's JSON.
  AgentToolList.fromJson(super.raw, {super.requestId})
      : system = readModels(raw['system'], SystemTool.fromJson),
        attached = readModels(raw['attached'], AttachedTool.fromJson);

  /// The built-in tools, with whether each is on.
  final List<SystemTool>? system;

  /// The workspace tools attached to the agent.
  final List<AttachedTool>? attached;
}

// --- Workspace tools, secrets and auth connections ---------------------------

/// A value a webhook tool sends. [valueType] is `llm`, `constant` or
/// `secret`.
///
/// Constant values are never returned. [secretId] is set when [valueType]
/// is `secret`.
final class ToolWebhookParam extends ApiObject {
  /// Parses the API's JSON.
  ToolWebhookParam.fromJson(super.raw)
      : location = readString(raw['location']),
        name = readString(raw['name']),
        dataType = readString(raw['dataType']),
        required = readBool(raw['required']),
        description = readString(raw['description']),
        valueType = readString(raw['valueType']),
        secretId = readString(raw['secretId']);

  /// `path`, `query`, `body` or `header`.
  final String? location;

  /// The parameter's name.
  final String? name;

  /// `string`, `number` or `boolean`.
  final String? dataType;

  /// Whether the call needs it.
  final bool? required;

  /// What the model is told about it.
  final String? description;

  /// `llm`, `constant` or `secret`.
  final String? valueType;

  /// The vault secret it sends, for a `secret` value.
  final String? secretId;
}

/// The call a webhook tool makes. [timeoutMs] is `null` for the default;
/// [connectionId] `null` for no auth.
final class ToolWebhook extends ApiObject {
  /// Parses the API's JSON.
  ToolWebhook.fromJson(super.raw)
      : url = readString(raw['url']),
        method = readString(raw['method']),
        timeoutMs = readInt(raw['timeoutMs']),
        connectionId = readString(raw['connectionId']),
        parameters = readModels(raw['parameters'], ToolWebhookParam.fromJson);

  /// The URL it calls, with `{curly}` path placeholders.
  final String? url;

  /// The HTTP method.
  final String? method;

  /// How long it waits for an answer, in milliseconds.
  final int? timeoutMs;

  /// The auth connection it uses.
  final String? connectionId;

  /// The values it sends.
  final List<ToolWebhookParam>? parameters;
}

/// An OpenAPI tool's import. [status] is `importing`, `ready` or `failed`;
/// [error] says why it failed.
///
/// An empty [includeOperations] means every operation.
final class ToolOpenApi extends ApiObject {
  /// Parses the API's JSON.
  ToolOpenApi.fromJson(super.raw)
      : apiTitle = readString(raw['apiTitle']),
        operationCount = readInt(raw['operationCount']),
        status = readString(raw['status']),
        baseUrl = readString(raw['baseUrl']),
        includeOperations = readStrings(raw['includeOperations']),
        authConnectionId = readString(raw['authConnectionId']),
        error = readString(raw['error']);

  /// The document's title.
  final String? apiTitle;

  /// How many operations were imported.
  final int? operationCount;

  /// `importing`, `ready` or `failed`.
  final String? status;

  /// The server the tool calls.
  final String? baseUrl;

  /// The operations imported, by name; empty for all.
  final List<String>? includeOperations;

  /// The auth connection the tool uses.
  final String? authConnectionId;

  /// Why the import failed.
  final String? error;
}

/// An integration tool, such as [provider] `slack` with [key]
/// `add_reaction`.
final class ToolIntegration extends ApiObject {
  /// Parses the API's JSON.
  ToolIntegration.fromJson(super.raw)
      : provider = readString(raw['provider']),
        key = readString(raw['key']);

  /// The integration, such as `slack`.
  final String? provider;

  /// The action, such as `add_reaction`.
  final String? key;
}

/// A workspace tool. [type] is `webhook`, `openapi` or `integration` (open:
/// expect new ones).
///
/// Only the part for its type is set: [webhook], [openapi] or
/// [integration]; the others are `null`.
final class Tool extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  Tool.fromJson(super.raw, {super.requestId})
      : id = requireString(raw, 'id', 'Tool'),
        name = readString(raw['name']),
        type = readString(raw['type']),
        description = readString(raw['description']),
        createdAt = readDateTime(raw['createdAt']),
        updatedAt = readDateTime(raw['updatedAt']),
        webhook = readModel(raw['webhook'], ToolWebhook.fromJson),
        openapi = readModel(raw['openapi'], ToolOpenApi.fromJson),
        integration = readModel(raw['integration'], ToolIntegration.fromJson);

  /// The tool ID.
  final String id;

  /// The tool's name, unique in the workspace.
  final String? name;

  /// `webhook`, `openapi` or `integration`.
  final String? type;

  /// What the tool does.
  final String? description;

  /// When it was created, in UTC.
  final DateTime? createdAt;

  /// When it last changed, in UTC.
  final DateTime? updatedAt;

  /// The call a webhook tool makes.
  final ToolWebhook? webhook;

  /// An OpenAPI tool's import.
  final ToolOpenApi? openapi;

  /// An integration tool's provider and action.
  final ToolIntegration? integration;

  @override
  String toString() => 'Tool(id: $id, name: $name, type: $type)';
}

/// A parameter of a previewed operation. [location] is `path`, `query`,
/// `header` or `cookie`.
final class OpenApiPreviewParameter extends ApiObject {
  /// Parses the API's JSON.
  OpenApiPreviewParameter.fromJson(super.raw)
      : name = readString(raw['name']),
        location = readString(raw['location']),
        required = readBool(raw['required']),
        type = readString(raw['type']);

  /// The parameter's name.
  final String? name;

  /// `path`, `query`, `header` or `cookie`.
  final String? location;

  /// Whether the operation needs it.
  final bool? required;

  /// Its JSON type.
  final String? type;
}

/// A top-level request body field of a previewed operation.
final class OpenApiPreviewBodyField extends ApiObject {
  /// Parses the API's JSON.
  OpenApiPreviewBodyField.fromJson(super.raw)
      : name = readString(raw['name']),
        type = readString(raw['type']),
        required = readBool(raw['required']);

  /// The field's name.
  final String? name;

  /// Its JSON type.
  final String? type;

  /// Whether the operation needs it.
  final bool? required;
}

/// An operation a tool would import. [name] is the one `operationEdits`
/// uses.
final class OpenApiPreviewOperation extends ApiObject {
  /// Parses the API's JSON.
  OpenApiPreviewOperation.fromJson(super.raw)
      : name = readString(raw['name']),
        method = readString(raw['method']),
        path = readString(raw['path']),
        description = readString(raw['description']),
        mutating = readBool(raw['mutating']),
        parameters =
            readModels(raw['parameters'], OpenApiPreviewParameter.fromJson),
        bodyFields =
            readModels(raw['bodyFields'], OpenApiPreviewBodyField.fromJson);

  /// The operation's name.
  final String? name;

  /// The HTTP method.
  final String? method;

  /// The path, with `{curly}` placeholders.
  final String? path;

  /// What the operation does.
  final String? description;

  /// Whether it changes data.
  final bool? mutating;

  /// Its parameters.
  final List<OpenApiPreviewParameter>? parameters;

  /// Its top-level request body fields.
  final List<OpenApiPreviewBodyField>? bodyFields;
}

/// What `tools.createOpenApi` would import from a document. Nothing is
/// saved.
///
/// [warnings] are things the import would skip or change. [baseUrl] is the
/// server the document declares, or an empty string.
final class OpenApiPreview extends ApiResult {
  /// Parses the API's JSON.
  OpenApiPreview.fromJson(super.raw, {super.requestId})
      : apiTitle = readString(raw['apiTitle']),
        operationCount = readInt(raw['operationCount']),
        warnings = readStrings(raw['warnings']),
        baseUrl = readString(raw['baseUrl']),
        operations =
            readModels(raw['operations'], OpenApiPreviewOperation.fromJson);

  /// The document's title.
  final String? apiTitle;

  /// How many operations it would import.
  final int? operationCount;

  /// What the import would skip or change.
  final List<String>? warnings;

  /// The server the document declares, or an empty string.
  final String? baseUrl;

  /// The operations it would import.
  final List<OpenApiPreviewOperation>? operations;
}

/// A secret in the workspace vault: its ID (for a `secretId`) and name. The
/// value is never returned.
final class Secret extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  Secret.fromJson(super.raw, {super.requestId})
      : id = requireString(raw, 'id', 'Secret'),
        name = readString(raw['name']),
        createdAt = readDateTime(raw['createdAt']);

  /// The secret ID.
  final String id;

  /// The secret's name.
  final String? name;

  /// When it was created, in UTC.
  final DateTime? createdAt;

  @override
  String toString() => 'Secret(id: $id, name: $name)';
}

/// An auth connection in the workspace vault, for a `connectionId` or
/// `authConnectionId`.
///
/// [type] is open, such as `bearer`. Credentials are never returned.
final class AuthConnection extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  AuthConnection.fromJson(super.raw, {super.requestId})
      : id = requireString(raw, 'id', 'AuthConnection'),
        name = readString(raw['name']),
        type = readString(raw['type']),
        createdAt = readDateTime(raw['createdAt']);

  /// The connection ID.
  final String id;

  /// The connection's name.
  final String? name;

  /// The kind of auth, such as `bearer`.
  final String? type;

  /// When it was created, in UTC.
  final DateTime? createdAt;

  @override
  String toString() => 'AuthConnection(id: $id, name: $name, type: $type)';
}

// --- Workflow ----------------------------------------------------------------

/// A JSON object sent as JSON text, parsed. Text that isn't a JSON object
/// gives an empty map: [ApiObject.raw] keeps it.
Map<String, Object?>? _jsonObject(Object? value) {
  if (value == null) return null;
  if (value is String) {
    try {
      return readObject(jsonDecode(value)) ?? <String, Object?>{};
    } on FormatException {
      return <String, Object?>{};
    }
  }
  return readObject(value) ?? <String, Object?>{};
}

/// The published workflow uses something that is gone. [reason] is open,
/// such as `tool_removed`.
final class WorkflowNeedsAttention extends ApiObject {
  /// Parses the API's JSON.
  WorkflowNeedsAttention.fromJson(super.raw)
      : reason = readString(raw['reason']),
        at = readDateTime(raw['at']);

  /// What is gone, such as `tool_removed`.
  final String? reason;

  /// When it was noticed.
  final DateTime? at;
}

/// An agent's workflow: the draft document with its revision, and the
/// published version.
///
/// [document] is the draft (`workflow.nodes`, `workflow.edges` and
/// `dynamic_variables`) as a map, parsed from the JSON text the API sends;
/// `raw['document']` keeps that text. It is `null` when the agent has no
/// workflow, and an empty map when the stored text isn't a JSON object.
/// Pass [revision] back to `saveDraft` and `publish`; it is 0 when there is
/// no draft. [publishedVersion] is `null` when nothing is published.
/// [needsAttention] is set when the published workflow uses something that
/// is gone.
final class Workflow extends ApiResult {
  /// Parses the API's JSON.
  Workflow.fromJson(super.raw, {super.requestId})
      : document = _jsonObject(raw['document']),
        revision = readInt(raw['revision']),
        updatedAt = readDateTime(raw['updatedAt']),
        publishedVersion = readInt(raw['publishedVersion']),
        publishedAt = readDateTime(raw['publishedAt']),
        hasUnpublishedChanges = readBool(raw['hasUnpublishedChanges']),
        needsAttention =
            readModel(raw['needsAttention'], WorkflowNeedsAttention.fromJson);

  /// The draft document, parsed.
  final Map<String, Object?>? document;

  /// The draft revision.
  final int? revision;

  /// When the draft last changed.
  final DateTime? updatedAt;

  /// The published version number.
  final int? publishedVersion;

  /// When it was last published.
  final DateTime? publishedAt;

  /// Whether the draft differs from the published version.
  final bool? hasUnpublishedChanges;

  /// Set when the published workflow uses something that is gone.
  final WorkflowNeedsAttention? needsAttention;

  @override
  String toString() => 'Workflow(revision: $revision, '
      'publishedVersion: $publishedVersion)';
}

/// A check that found something at publish. [level] `error` stops the
/// publish; `warning` does not.
///
/// [code] is a stable code for the problem, such as `unknown_tool`. [nodeId]
/// and [edgeId] name the step or connection it is about, or are `null`.
final class WorkflowFinding extends ApiObject {
  /// Parses the API's JSON.
  WorkflowFinding.fromJson(super.raw)
      : level = readString(raw['level']),
        code = readString(raw['code']),
        message = readString(raw['message']),
        nodeId = readString(raw['nodeId']),
        edgeId = readString(raw['edgeId']);

  /// `error` or `warning`.
  final String? level;

  /// A stable code, such as `unknown_tool`.
  final String? code;

  /// What is wrong, in words.
  final String? message;

  /// The step it is about.
  final String? nodeId;

  /// The connection it is about.
  final String? edgeId;
}

/// What `agents.workflow.publish` did.
///
/// [published] is `false` when a finding has level `error`; nothing changed
/// then, and [version] and [publishedAt] are `null`. [findings] is empty
/// when every check passed.
final class WorkflowPublishResult extends ApiResult {
  /// Parses the API's JSON.
  WorkflowPublishResult.fromJson(super.raw, {super.requestId})
      : published = readBool(raw['published']),
        version = readInt(raw['version']),
        publishedAt = readDateTime(raw['publishedAt']),
        findings = readModels(raw['findings'], WorkflowFinding.fromJson);

  /// Whether the draft was published.
  final bool? published;

  /// The new version number.
  final int? version;

  /// When it was published.
  final DateTime? publishedAt;

  /// The checks that found something.
  final List<WorkflowFinding>? findings;
}

/// The answer of `agents.workflow.remove`: [removed] is `true`, also when
/// there was no workflow.
final class WorkflowRemoved extends ApiResult {
  /// Parses the API's JSON.
  WorkflowRemoved.fromJson(super.raw, {super.requestId})
      : removed = readBool(raw['removed']);

  /// Always `true`.
  final bool? removed;
}

// --- Client tools and variables ----------------------------------------------

/// One argument of a client tool. [type] is open: `string`, `number`,
/// `boolean` or `enum`.
///
/// [enumValues] are the allowed values for `enum`. [value] is a fixed value
/// the model never chooses; it may use `{{ variable }}`.
final class ClientToolDefinitionParameter extends ApiObject {
  /// Parses the API's JSON.
  ClientToolDefinitionParameter.fromJson(super.raw)
      : name = readString(raw['name']),
        type = readString(raw['type']),
        description = readString(raw['description']),
        required = readBool(raw['required']),
        enumValues = readStrings(raw['enumValues']),
        value = readString(raw['value']);

  /// The argument name the app receives.
  final String? name;

  /// `string`, `number`, `boolean` or `enum`.
  final String? type;

  /// Tells the model what to put here.
  final String? description;

  /// Whether the model must fill it.
  final bool? required;

  /// The allowed values, for type `enum`.
  final List<String>? enumValues;

  /// The fixed value, or `null` when the model chooses.
  final String? value;
}

/// A tool your app runs during a call: the agent asks your app over the
/// call's room and uses its answer.
///
/// With [expectsResponse] `false` the agent goes on at once; otherwise it
/// waits up to [timeoutSeconds]. [assignments] are the answer fields saved
/// into the agent's state variables after a successful call.
final class ClientToolDefinition extends ApiResult {
  /// Parses the API's JSON.
  ClientToolDefinition.fromJson(super.raw, {super.requestId})
      : name = readString(raw['name']),
        description = readString(raw['description']),
        parameters = readModels(
            raw['parameters'], ClientToolDefinitionParameter.fromJson),
        expectsResponse = readBool(raw['expectsResponse']),
        timeoutSeconds = readDouble(raw['timeoutSeconds']),
        assignments = readModels(raw['assignments'], ToolAssignment.fromJson);

  /// The name the app registers the tool by.
  final String? name;

  /// Tells the model when to use the tool.
  final String? description;

  /// Its arguments.
  final List<ClientToolDefinitionParameter>? parameters;

  /// Whether the agent waits for the app's answer.
  final bool? expectsResponse;

  /// How long the agent waits for the answer.
  final double? timeoutSeconds;

  /// What the agent saves from the answer.
  final List<ToolAssignment>? assignments;

  @override
  String toString() => 'ClientToolDefinition($name)';
}

/// A declared variable and every place that uses it; [usedIn] is empty when
/// nothing does.
///
/// Places are open, such as `systemPrompt`, `firstMessage`,
/// `openingInstructions`, `greetingPreset:<key>:<language>`,
/// `clientTool:<name>`, `workflow` or `tool:<name>` (a workspace tool
/// attached to the agent).
final class VariableUsage extends ApiResult {
  /// Parses the API's JSON.
  VariableUsage.fromJson(super.raw, {super.requestId})
      : name = readString(raw['name']),
        usedIn = readStrings(raw['usedIn']);

  /// The variable name.
  final String? name;

  /// Every place that uses it.
  final List<String>? usedIn;
}

// --- Widget, agent voices and language models --------------------------------

/// How the widget looks. [theme] is `light`, `dark` or `auto`; [position]
/// is `end` or `start`.
final class WidgetLook extends ApiObject {
  /// Parses the API's JSON.
  WidgetLook.fromJson(super.raw)
      : theme = readString(raw['theme']),
        position = readString(raw['position']);

  /// `light`, `dark` or `auto`.
  final String? theme;

  /// Which side of the page the launcher sits on: `end` or `start`.
  final String? position;
}

/// An agent's website widget settings (`agents.widget.get`).
///
/// [publicId] is not a secret: it goes in the embed snippet and in
/// `widgets.createTicket`. [mode] is `public` (anyone on an allowed site) or
/// `private` (visitors with a ticket). Enum values are open: expect new ones.
final class AgentWidgetSettings extends ApiResult {
  /// Parses the API's JSON.
  AgentWidgetSettings.fromJson(super.raw, {super.requestId})
      : publicId = readString(raw['publicId']),
        enabled = readBool(raw['enabled']),
        mode = readString(raw['mode']),
        allowedOrigins = readStrings(raw['allowedOrigins']),
        look = readModel(raw['look'], WidgetLook.fromJson);

  /// The widget ID, for the embed snippet and `widgets.createTicket`.
  final String? publicId;

  /// Whether the widget is on.
  final bool? enabled;

  /// `public` or `private`.
  final String? mode;

  /// The sites the widget may run on.
  final List<String>? allowedOrigins;

  /// How the widget looks.
  final WidgetLook? look;

  @override
  String toString() =>
      'AgentWidgetSettings(publicId: $publicId, enabled: $enabled, '
      'mode: $mode)';
}

/// A voice's name to show, in English and Arabic.
final class VoiceDisplayName extends ApiObject {
  /// Parses the API's JSON.
  VoiceDisplayName.fromJson(super.raw)
      : en = readString(raw['en']),
        ar = readString(raw['ar']);

  /// The name in English.
  final String? en;

  /// The name in Arabic.
  final String? ar;
}

/// A voice an agent can speak with. Pass [id] as `voiceId` in the agent's
/// `voices`.
///
/// [type] is `public` for EchoNova voices and `cloned` for this workspace's
/// clones. Enum values are open: expect new ones.
final class AgentVoice extends ApiResult {
  /// Parses the API's JSON. Throws [FormatException] without `id`.
  AgentVoice.fromJson(super.raw, {super.requestId})
      : id = requireString(raw, 'id', 'AgentVoice'),
        name = readString(raw['name']),
        displayName = readModel(raw['displayName'], VoiceDisplayName.fromJson),
        dialect = readString(raw['dialect']),
        gender = readString(raw['gender']),
        language = readString(raw['language']),
        type = readString(raw['type']);

  /// The voice ID.
  final String id;

  /// The voice's key name.
  final String? name;

  /// The name to show, in English and Arabic.
  final VoiceDisplayName? displayName;

  /// The dialect it speaks.
  final String? dialect;

  /// The voice's gender.
  final String? gender;

  /// The voice's language.
  final String? language;

  /// `public` or `cloned`.
  final String? type;

  @override
  String toString() => 'AgentVoice(id: $id, name: $name, dialect: $dialect)';
}

/// A language model an agent can think with. Pass [model] as `llmModel`.
final class LlmModel extends ApiResult {
  /// Parses the API's JSON.
  LlmModel.fromJson(super.raw, {super.requestId})
      : provider = readString(raw['provider']),
        model = readString(raw['model']),
        label = readString(raw['label']),
        deprecatesAt = readDouble(raw['deprecatesAt']);

  /// Who serves the model.
  final String? provider;

  /// The model ID, for `llmModel` and `llm.estimate`.
  final String? model;

  /// The model name to show.
  final String? label;

  /// The planned retirement time as the API sent it (a number), or `null`
  /// when no date is set.
  final double? deprecatesAt;

  @override
  String toString() => 'LlmModel($model)';
}

/// Credits per million tokens. [cachedInput] and [cacheWrite] are `null`
/// when the model has no such price.
final class TokenPrices extends ApiObject {
  /// Parses the API's JSON.
  TokenPrices.fromJson(super.raw)
      : input = readDouble(raw['input']),
        output = readDouble(raw['output']),
        cachedInput = readDouble(raw['cachedInput']),
        cacheWrite = readDouble(raw['cacheWrite']);

  /// Credits per million input tokens.
  final double? input;

  /// Credits per million output tokens.
  final double? output;

  /// Credits per million cached input tokens.
  final double? cachedInput;

  /// Credits per million cache-write tokens.
  final double? cacheWrite;
}

/// What one model costs this workspace in credits.
///
/// Every price is `null` when the workspace has no usable rate card.
/// [creditsPerMinute] is per minute of a voice call.
final class LlmEstimate extends ApiResult {
  /// Parses the API's JSON.
  LlmEstimate.fromJson(super.raw, {super.requestId})
      : model = readString(raw['model']),
        creditsPerMinute = readDouble(raw['creditsPerMinute']),
        creditsPerMillionOnYourPlan =
            readModel(raw['creditsPerMillionOnYourPlan'], TokenPrices.fromJson),
        creditsPerMillionAtCurrentRate = readModel(
            raw['creditsPerMillionAtCurrentRate'], TokenPrices.fromJson);

  /// The model ID.
  final String? model;

  /// Credits per minute of a voice call on this model.
  final double? creditsPerMinute;

  /// Token prices on the workspace's plan.
  final TokenPrices? creditsPerMillionOnYourPlan;

  /// Token prices at the current rate.
  final TokenPrices? creditsPerMillionAtCurrentRate;

  @override
  String toString() =>
      'LlmEstimate(model: $model, creditsPerMinute: $creditsPerMinute)';
}
