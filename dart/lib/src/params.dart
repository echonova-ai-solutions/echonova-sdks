/// Request parameters with structure: terminology, widget visitors and what
/// an agent session starts with.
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
  /// It may use `{{ variable }}`. Note: the agent doesn't send fixed values to
  /// the app yet.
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
