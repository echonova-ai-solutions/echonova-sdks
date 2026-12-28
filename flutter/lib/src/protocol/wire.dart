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

/// The largest client-tool answer, in UTF-8 bytes (12 KiB). The agent keeps
/// its own part of a request under it too.
const maxRpcPayloadBytes = 12288;

/// The largest client-tool request, in UTF-8 bytes: LiveKit's limit. The
/// agent adds the first format's names whenever they still fit under it.
const maxRpcRequestBytes = 15360;

/// The agent's error names for [pauseMethod] and [resumeMethod].
abstract final class PauseErrors {
  /// The session doesn't allow pausing.
  static const disabled = 'PAUSE_DISABLED';

  /// The call is already paused.
  static const alreadyPaused = 'ALREADY_PAUSED';

  /// The call isn't paused.
  static const notPaused = 'NOT_PAUSED';

  /// LiveKit's codes for a request the agent may have carried out: connection
  /// timeout, response timeout, recipient disconnected, response too large.
  static const unanswered = {1501, 1502, 1503, 1504};

  /// LiveKit's code for a request that was never sent.
  static const notSent = 1505;
}

/// The error codes the SDK answers a client-tool call with. The agent reads
/// 1404, 1500 and 1501; 1402 is LiveKit's code for a request that is too
/// large.
abstract final class RpcCodes {
  /// The request was larger than [maxRpcRequestBytes].
  static const requestTooLarge = 1402;

  /// The app has no tool with that name: the agent carries on without it.
  static const unknownTool = 1404;

  /// The handler failed: the agent passes the message to the model.
  static const applicationError = 1500;

  /// The answer was larger than [maxRpcPayloadBytes]: the agent carries on
  /// without it. Never send it with the message "Connection timeout", which
  /// is LiveKit's use of the same code.
  static const responseTooLarge = 1501;
}
