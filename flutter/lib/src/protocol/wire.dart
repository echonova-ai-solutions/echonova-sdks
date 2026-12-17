/// Names and limits on the wire between the app and the agent.
library;

/// Text-stream topic of the agent's events.
const eventsTopic = 'echonova.events';

/// Text-stream topic of transcripts.
const transcriptionTopic = 'lk.transcription';

/// RPC method the agent calls for client tools.
const clientToolMethod = 'echonova.client_tool';

/// RPC method that pauses the call.
const pauseMethod = 'echonova.pause';

/// RPC method that resumes the call.
const resumeMethod = 'echonova.resume';

/// Participant attribute with the agent's state.
const agentStateAttribute = 'lk.agent.state';

/// Text-stream attribute: the transcript segment.
const segmentIdAttribute = 'lk.segment_id';

/// Text-stream attribute: whether this transcript update is the last.
const transcriptionFinalAttribute = 'lk.transcription_final';

/// Text-stream attribute: the audio track a transcript is for.
const transcribedTrackAttribute = 'lk.transcribed_track_id';

/// The payload version this SDK speaks.
const protocolVersion = 1;

/// The largest RPC payload, either way, in UTF-8 bytes.
const maxRpcPayloadBytes = 15360;

/// The agent's error names for [pauseMethod] and [resumeMethod].
abstract final class PauseErrors {
  /// The session doesn't allow pausing.
  static const disabled = 'PAUSE_DISABLED';

  /// The call is already paused.
  static const alreadyPaused = 'ALREADY_PAUSED';

  /// The call isn't paused.
  static const notPaused = 'NOT_PAUSED';
}

/// RPC error codes, as LiveKit defines them.
abstract final class RpcCodes {
  /// No handler for the method (or, here, for the tool).
  static const unsupportedMethod = 1400;

  /// The request was larger than [maxRpcPayloadBytes].
  static const requestTooLarge = 1402;

  /// The handler failed.
  static const applicationError = 1500;

  /// The response was larger than [maxRpcPayloadBytes].
  static const responseTooLarge = 1504;
}
