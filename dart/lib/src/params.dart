/// Request parameters with structure: terminology, widget visitors, what
/// an agent session starts with, and agent settings.
library;

import 'dart:convert';

/// Terms the transcript should spell your way: names, products and
/// acronyms. Nothing is stored between requests, so send the full list
/// every time.
///
/// ```dart
/// final terms = Terminology([
///   Keyword('KYC'),
///   Keyword('Emirates NBD', variants: ['امريتس ان بي دي']),
///   Keyword('SWIFT', contextWords: ['transfer', 'تحويل']),
/// ]);
/// ```
final class Terminology {
  /// Creates a terminology from [keywords].
  const Terminology(this.keywords) : _json = null;

  /// A terminology given as the API's JSON (`{"keywords": [...]}`), for
  /// options this SDK version doesn't model yet.
  const Terminology.fromJson(Map<String, Object?> json)
      : keywords = const [],
        _json = json;

  /// The keywords.
  final List<Keyword> keywords;

  final Map<String, Object?>? _json;

  /// The API's JSON: `{"keywords": [...]}`.
  Map<String, Object?> toJson() =>
      _json ??
      {
        'keywords': [for (final keyword in keywords) keyword.toJson()]
      };

  /// The JSON text sent as the `terminology` form field.
  String encode() => jsonEncode(toJson());

  @override
  String toString() => 'Terminology(${_json == null ? keywords.length : '?'} '
      'keywords)';
}

/// One terminology entry. With no options it is sent as a plain string.
final class Keyword {
  /// Creates a keyword.
  ///
  /// * [variants]: other spellings or pronunciations that mean this term.
  /// * [blocked]: phrases that must never become this term.
  /// * [contextWords]: words that must appear nearby for the term to apply
  ///   (with [needsContext]).
  const Keyword(
    this.term, {
    this.variants,
    this.blocked,
    this.contextWords,
    this.needsContext,
  });

  /// The term, written exactly as the transcript should spell it.
  final String term;

  /// Other spellings that mean this term.
  final List<String>? variants;

  /// Phrases that must never be replaced by this term.
  final List<String>? blocked;

  /// Words that signal the term is meant.
  final List<String>? contextWords;

  /// Whether the term applies only near one of [contextWords].
  final bool? needsContext;

  /// The API's JSON: the term itself, or an object with its options.
  Object toJson() {
    if (variants == null &&
        blocked == null &&
        contextWords == null &&
        needsContext == null) {
      return term;
    }
    return {
      'term': term,
      if (variants case final variants?) 'variants': variants,
      if (blocked case final blocked?) 'blocked': blocked,
      if (contextWords case final words?) 'context_words': words,
      if (needsContext case final needsContext?) 'needs_context': needsContext,
    };
  }

  @override
  String toString() => 'Keyword($term)';
}

/// The signed-in visitor a widget ticket is for.
final class WidgetUser {
  /// Creates a visitor.
  const WidgetUser({this.id, this.name});

  /// Your own ID for the visitor, 1 to 128 characters. The widget's
  /// per-visitor daily limit counts by it.
  final String? id;

  /// The name shown in Conversations, up to 80 characters.
  final String? name;

  /// The API's JSON.
  Map<String, Object?> toJson() => {
        if (id case final id?) 'id': id,
        if (name case final name?) 'name': name,
      };

  @override
  String toString() => 'WidgetUser(id: $id)';
}

/// How the agent opens a session.
final class FirstMessage {
  /// The agent says [text], with `{{ variables }}` filled in. Up to 500
  /// characters.
  const FirstMessage.text(String this.text)
      : type = 'text',
        key = null;

  /// The agent uses its saved opening [key].
  const FirstMessage.preset(String this.key)
      : type = 'preset',
        text = null;

  /// The agent waits for the caller to speak first.
  const FirstMessage.none()
      : type = 'none',
        text = null,
        key = null;

  /// `text`, `preset` or `none`.
  final String type;

  /// The opening line, for type `text`.
  final String? text;

  /// The saved opening's key, for type `preset`.
  final String? key;

  /// The API's JSON.
  Map<String, Object?> toJson() => {
        'type': type,
        if (text case final text?) 'text': text,
        if (key case final key?) 'key': key,
      };

  @override
  String toString() => 'FirstMessage($type)';
}

/// The type of a [ClientToolParameter].
enum ClientToolParameterType {
  /// Text.
  string,

  /// A number.
  number,

  /// `true` or `false`.
  boolean,

  /// One of [ClientToolParameter.enumValues].
  oneOf('enum');

  const ClientToolParameterType([this._value]);

  final String? _value;

  /// The API's name for it.
  String get value => _value ?? name;
}

/// One argument of a client tool.
final class ClientToolParameter {
  /// Creates an argument the model fills in.
  const ClientToolParameter(
    this.name, {
    this.type = ClientToolParameterType.string,
    this.description,
    this.required = false,
    this.enumValues,
  }) : value = null;

  /// Creates an argument whose [value] is fixed: the model never chooses it.
  /// It may use `{{ variable }}`. The app receives it with the other
  /// arguments, so don't put anything private in it.
  const ClientToolParameter.fixed(
    this.name,
    String this.value, {
    this.type = ClientToolParameterType.string,
  })  : description = null,
        required = false,
        enumValues = null;

  /// The argument's name.
  final String name;

  /// The argument's type.
  final ClientToolParameterType type;

  /// Tells the model what to put here.
  final String? description;

  /// Whether the model must fill it in.
  final bool required;

  /// The allowed values, for [ClientToolParameterType.oneOf].
  final List<String>? enumValues;

  /// The fixed value, or `null` when the model chooses.
  final String? value;

  /// The API's JSON.
  Map<String, Object?> toJson() => {
        'name': name,
        'type': type.value,
        if (description case final description?) 'description': description,
        if (required) 'required': true,
        if (enumValues case final values?) 'enum_values': values,
        if (value case final value?) 'value': value,
      };

  @override
  String toString() => 'ClientToolParameter($name)';
}

/// A tool the app that joins a session runs when the agent calls it.
final class ClientToolSpec {
  /// Creates a tool.
  const ClientToolSpec(
    this.name, {
    required this.description,
    this.parameters = const [],
    this.expectsResponse,
    this.timeoutSeconds,
  });

  /// The name the model calls it by: 1 to 64 letters, digits, `_` and `-`.
  final String name;

  /// Tells the model when to use the tool.
  final String description;

  /// Its arguments, at most 20.
  final List<ClientToolParameter> parameters;

  /// `false`: the agent goes on without waiting for an answer. The API's
  /// default is `true`.
  final bool? expectsResponse;

  /// How long the agent waits for an answer, 1 to 60. The API's default is
  /// 10.
  final int? timeoutSeconds;

  /// The API's JSON.
  Map<String, Object?> toJson() => {
        'name': name,
        'description': description,
        if (parameters.isNotEmpty)
          'parameters': [for (final p in parameters) p.toJson()],
        if (expectsResponse case final expects?) 'expects_response': expects,
        if (timeoutSeconds case final seconds?) 'timeout_seconds': seconds,
      };

  @override
  String toString() => 'ClientToolSpec($name)';
}

// --- Agent management ---------------------------------------------------------

/// A voice the agent speaks with, as the API's JSON: `voiceId` (from
/// `agentVoices.list`) and `language` (`ar` or `en`), and optionally
/// `isDefault`, `speed`, `cfg`, `numSteps`, `tashkeel` and `expressiveness`.
/// Mark at most one `isDefault`; with none marked, the first voice is the
/// default.
typedef AgentVoiceInput = Map<String, Object?>;

/// A dynamic variable, as the API's JSON: `name`, `kind` (`input`, `state`
/// or `secret`) and `type` (`string`, `number`, `boolean` or `enum`), and
/// optionally `enumValues`, `required`, `default` and `description`.
typedef AgentVariableInput = Map<String, Object?>;

/// When the agent answers: `enabled`, `startMinute` and `endMinute`
/// (minutes after local midnight). Send all three.
typedef WorkingHoursInput = Map<String, Object?>;

/// Limits on voice calls: `maxDurationSeconds`, `idleTimeoutSeconds`,
/// `concurrencyLimit` and `dailyLimit`. A `null` limit removes that cap.
typedef CallLimitsInput = Map<String, Object?>;

/// Limits on chats: `maxDurationSeconds`, `maxMessages`, `concurrencyLimit`
/// and `dailyLimit`. A `null` limit removes that cap.
typedef ChatLimitsInput = Map<String, Object?>;

/// Call settings: `recordCalls`, `normalizeNumbers`, `timeZone`,
/// `workingHours` ([WorkingHoursInput]), `limits` ([CallLimitsInput]) and
/// `chatLimits` ([ChatLimitsInput]).
typedef AgentSettingsInput = Map<String, Object?>;

/// Answering from knowledge: `enabled`, and optionally `topK` and
/// `minSimilarity`.
typedef AgentRagInput = Map<String, Object?>;

/// Looking things up in your databases: `enabled`, `topK`,
/// `scoreThreshold` and `resourceIds` (the whole list; empty means none).
/// Linking databases also needs Manage tools for the key's creator.
typedef AgentDbToolsInput = Map<String, Object?>;

/// What the agent says while it waits: `enabled`, `ack`, `hold`, `think`
/// and `thinkSympathy`. An empty list uses the default lines.
typedef AgentFillersInput = Map<String, Object?>;

/// How callers can cut in: `mode` (`off`, `smart` or `fast`), `minWords`,
/// `minSpeechSeconds`, `resumeAfterSeconds`, `ignoreBackchannels` and
/// `extraIgnoreWords`.
typedef AgentInterruptionInput = Map<String, Object?>;

/// The first seconds of a call: `firstSpeaker` (`agent` or `caller`),
/// `speakAfterSeconds`, `instructions` and `interruptible`.
typedef AgentOpeningInput = Map<String, Object?>;

/// The face for avatar calls: `provider` (`anam`, `tavus` or
/// `liveavatar`) and `avatarId`, and optionally `avatarModel` and
/// `videoQuality`. It replaces the stored one.
typedef AgentAvatarInput = Map<String, Object?>;

/// What `agents.create` sends. Nested values use the API's camelCase keys
/// and are sent as given.
final class CreateAgentParams {
  /// The fields of a new agent. [voices] come from `agentVoices.list` and
  /// [llmModel] from `llm.models`.
  const CreateAgentParams({
    required this.name,
    required this.systemPrompt,
    required this.voices,
    required this.llmModel,
    this.description,
    this.firstMessage,
    this.variables,
  });

  /// The agent name.
  final String name;

  /// The instructions.
  final String systemPrompt;

  /// The voices the agent speaks with.
  final List<AgentVoiceInput> voices;

  /// The language model.
  final String llmModel;

  /// What the agent is for.
  final String? description;

  /// The opening line; `{{ variables }}` are filled in.
  final String? firstMessage;

  /// The dynamic variables.
  final List<AgentVariableInput>? variables;

  /// The API's JSON: only the fields that are set.
  Map<String, Object?> toJson() => {
        'name': name,
        if (description case final value?) 'description': value,
        'systemPrompt': systemPrompt,
        if (firstMessage case final value?) 'firstMessage': value,
        if (variables case final value?) 'variables': value,
        'voices': voices,
        'llmModel': llmModel,
      };

  @override
  String toString() => 'CreateAgentParams($name)';
}

/// What `agents.update` sends: only the fields you set, the rest keep their
/// value. An empty [description] or [firstMessage] clears it. [variables]
/// and [voices] replace the whole list. Nested values use the API's
/// camelCase keys and are sent as given, so a `null` inside [settings]
/// (such as `{'limits': {'concurrencyLimit': null}}`) is sent as JSON null
/// and removes that cap.
final class UpdateAgentParams {
  /// The fields to change.
  const UpdateAgentParams({
    this.name,
    this.description,
    this.systemPrompt,
    this.firstMessage,
    this.greetingMode,
    this.variables,
    this.voices,
    this.llmModel,
    this.llmTemperature,
    this.llmReasoningEffort,
    this.settings,
    this.rag,
    this.dbTools,
    this.soundTags,
    this.fillers,
    this.interruption,
    this.opening,
    this.variablesOnMissing,
    this.callsOffered,
    this.avatar,
  });

  /// The agent name.
  final String? name;

  /// What the agent is for; empty clears it.
  final String? description;

  /// The instructions.
  final String? systemPrompt;

  /// The opening line; empty clears it.
  final String? firstMessage;

  /// `text`, `generated` or `none`.
  final String? greetingMode;

  /// The dynamic variables: the whole list.
  final List<AgentVariableInput>? variables;

  /// The voices: the whole list.
  final List<AgentVoiceInput>? voices;

  /// The language model, from `llm.models`.
  final String? llmModel;

  /// The sampling temperature.
  final double? llmTemperature;

  /// `none`, `minimal`, `low`, `medium`, `high` or `xhigh`; empty for the
  /// model's default.
  final String? llmReasoningEffort;

  /// Recording, number reading, working hours and limits.
  final AgentSettingsInput? settings;

  /// Answering from knowledge.
  final AgentRagInput? rag;

  /// Looking things up in your databases. Linking databases also needs
  /// Manage tools for the key's creator.
  final AgentDbToolsInput? dbTools;

  /// Whether sound tags are on.
  final bool? soundTags;

  /// What the agent says while it waits.
  final AgentFillersInput? fillers;

  /// How callers can cut in.
  final AgentInterruptionInput? interruption;

  /// The first seconds of a call.
  final AgentOpeningInput? opening;

  /// `keep`, `empty` or `reject`.
  final String? variablesOnMissing;

  /// `voice`, `avatar` or `both`.
  final String? callsOffered;

  /// The face for avatar calls.
  final AgentAvatarInput? avatar;

  /// The API's JSON: only the fields that are set.
  Map<String, Object?> toJson() => {
        for (final MapEntry(:key, :value) in {
          'name': name,
          'description': description,
          'systemPrompt': systemPrompt,
          'firstMessage': firstMessage,
          'greetingMode': greetingMode,
          'variables': variables,
          'voices': voices,
          'llmModel': llmModel,
          'llmTemperature': llmTemperature,
          'llmReasoningEffort': llmReasoningEffort,
          'settings': settings,
          'rag': rag,
          'dbTools': dbTools,
          'soundTags': soundTags,
          'fillers': fillers,
          'interruption': interruption,
          'opening': opening,
          'variablesOnMissing': variablesOnMissing,
          'callsOffered': callsOffered,
          'avatar': avatar,
        }.entries)
          if (value != null) key: value,
      };

  @override
  String toString() => 'UpdateAgentParams()';
}

// --- Tools -----------------------------------------------------------------------

/// Save the response field `path` (such as `order.status`) into the agent's
/// state variable `variable`, as the API's JSON: `{'path': ..., 'variable':
/// ...}`.
typedef ToolAssignmentInput = Map<String, Object?>;

/// Where a webhook tool calls: a public https `url` with `{curly}` path
/// placeholders, its `method` (`GET`, `POST`, `PUT`, `PATCH` or `DELETE`),
/// and optionally `timeoutMs`.
typedef WebhookTargetInput = Map<String, Object?>;

/// A value a webhook tool sends: `location` (`path`, `query`, `body` or
/// `header`), `name`, `dataType` (`string`, `number` or `boolean`),
/// `required` and `valueType`, and optionally `description`,
/// `constantValue` and `secretId`. `valueType` is `llm` (the model fills
/// it, guided by `description`), `constant` (a fixed, non-secret
/// `constantValue`) or `secret` (a vault `secretId` from `secrets.list`,
/// header parameters only).
typedef WebhookParamInput = Map<String, Object?>;

/// The call a webhook tool makes: `target` ([WebhookTargetInput]), and
/// optionally `parameters` ([WebhookParamInput]s) and `connectionId` (an
/// auth connection from `authConnections.list`).
typedef WebhookInput = Map<String, Object?>;

/// A fixed value for a field the OpenAPI document declares: `target`
/// (`parameter`, with its `location`, or `body`), `name` and `valueType`
/// (`constant` with `constantValue`, or `secret` with `secretId`, header
/// parameters only).
typedef OperationFieldValueInput = Map<String, Object?>;

/// Which auth an operation uses: `mode` `inherit` (the tool's), `none`, or
/// `connection` with `connectionId`.
typedef OperationEditAuthInput = Map<String, Object?>;

/// Changes to one imported operation, by its `name` from
/// `tools.previewOpenApi`: optionally `description`, `fieldValues`
/// ([OperationFieldValueInput]s) and `auth` ([OperationEditAuthInput]).
typedef OperationEditInput = Map<String, Object?>;

// --- Client tools ----------------------------------------------------------------

/// One argument of an agent's client tool, as the API's JSON: `name` and
/// `type` (`string`, `number`, `boolean` or `enum`), and optionally
/// `description`, `required`, `enumValues` (for `enum`) and `value` (a fixed
/// value the model never chooses; it may use `{{ variable }}`). The keys are
/// camelCase, unlike a session's [ClientToolParameter].
typedef ClientToolParameterInput = Map<String, Object?>;
