/// Makes sure a call ends exactly once.
library;

import '../events.dart';

/// Hands out the call's single [CallEnded] event. The first reason wins:
/// the agent's `call_ended`, then `user_left` after a hang-up, then
/// `disconnected` when the room drops without either.
class EndOnce {
  CallEnded? _ended;
  bool _hangingUp = false;

  /// The event, once the call has ended.
  CallEnded? get ended => _ended;

  /// The app is hanging up: a later disconnect counts as the user leaving.
  void hangingUp() => _hangingUp = true;

  /// The agent said the call ended. Returns the event to emit, or `null`
  /// if the call had already ended.
  CallEnded? agentEnded(CallEnded event) => _end(event);

  /// The room disconnected. Returns the event to emit, or `null` if the
  /// call had already ended.
  CallEnded? disconnected(DateTime at) => _end(
    CallEnded(
      at,
      reason: _hangingUp ? CallEndReason.userLeft : CallEndReason.disconnected,
    ),
  );

  CallEnded? _end(CallEnded event) {
    if (_ended != null) return null;
    return _ended = event;
  }
}
