/// Turns transcript text streams into [UserTranscript] and
/// [AgentTranscript] events.
library;

import '../events.dart';

/// Assembles transcripts from the `lk.transcription` text streams.
///
/// Each transcript segment has a stable segment ID. The agent's own speech
/// arrives as one stream per segment whose chunks add up to the text, and
/// is final when that stream ends. The user's speech arrives as a new
/// stream per update carrying the whole text so far, and is final when a
/// stream marked final ends.
///
/// Every chunk gives a partial event; the end of a final stream gives the
/// final event. Partial segments of a speaker are dropped once that speaker
/// starts a new segment, so memory stays bounded.
class TranscriptAssembler {
  final Map<(bool, String), _Partial> _partials = {};

  /// A chunk of stream [streamId] arrived.
  ///
  /// * [fromUser]: whether the transcript is of the user's speech.
  /// * [segmentId]: the segment; pass [streamId] when the stream has none.
  ///
  /// Returns the partial event to emit, or `null`.
  CallEvent? onChunk({
    required String streamId,
    required String segmentId,
    required bool fromUser,
    required String text,
    required DateTime at,
  }) {
    if (text.isEmpty) return null;
    final key = (fromUser, segmentId);
    var partial = _partials[key];
    if (partial == null) {
      _partials.removeWhere((k, _) => k.$1 == fromUser && k.$2 != segmentId);
      partial = _partials[key] = _Partial(streamId);
    }
    if (partial.streamId == streamId) {
      partial.text.write(text);
    } else {
      partial
        ..streamId = streamId
        ..text.clear()
        ..text.write(text);
    }
    return _event(fromUser, segmentId, partial.text.toString(), false, at);
  }

  /// Stream [streamId] ended; [isFinal] is its final flag. Returns the
  /// final event to emit, or `null` when the segment goes on.
  CallEvent? onStreamDone({
    required String streamId,
    required String segmentId,
    required bool fromUser,
    required bool isFinal,
    required DateTime at,
  }) {
    final key = (fromUser, segmentId);
    final partial = _partials[key];
    if (partial == null || partial.streamId != streamId) return null;
    if (fromUser && !isFinal) return null;
    _partials.remove(key);
    if (partial.text.isEmpty) return null;
    return _event(fromUser, segmentId, partial.text.toString(), true, at);
  }

  static CallEvent _event(
    bool fromUser,
    String segmentId,
    String text,
    bool isFinal,
    DateTime at,
  ) => fromUser
      ? UserTranscript(at, text: text, isFinal: isFinal, segmentId: segmentId)
      : AgentTranscript(at, text: text, isFinal: isFinal, segmentId: segmentId);
}

class _Partial {
  _Partial(this.streamId);

  String streamId;
  final StringBuffer text = StringBuffer();
}

/// Reads a stream's final flag, which agents send as `"true"` or `"1"`.
bool parseFinalFlag(String? value) =>
    value != null && (value.toLowerCase() == 'true' || value == '1');
