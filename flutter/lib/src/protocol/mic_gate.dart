/// Decides when the microphone turns on.
library;

import 'dart:async';

import '../config.dart';

/// Turns the microphone on per [MicOnJoin]: when the room is joined, when
/// the greeting is done (with a fallback timer), or never by itself.
class MicGate {
  /// Creates the gate. [enable] turns the microphone on; [onFallback] is
  /// told when the timer, not the greeting, opened it.
  MicGate({
    required this.mode,
    required this.openingTimeout,
    required this.enable,
    this.onFallback,
  });

  /// When the microphone turns on.
  final MicOnJoin mode;

  /// How long after the agent joins to wait for the greeting to finish.
  final Duration openingTimeout;

  /// Turns the microphone on.
  final void Function() enable;

  /// Called when the timer opened the gate.
  final void Function()? onFallback;

  Timer? _timer;
  bool _open = false;
  bool _closed = false;

  /// Whether the gate has turned the microphone on.
  bool get isOpen => _open;

  /// The room is joined.
  void roomJoined() {
    if (mode == MicOnJoin.immediately) _openNow();
  }

  /// The agent joined the room: start the fallback timer.
  void agentJoined() {
    final waiting = mode == MicOnJoin.afterOpening && !_open && !_closed;
    if (!waiting || _timer != null) return;
    _timer = Timer(openingTimeout, () {
      if (_open || _closed) return;
      onFallback?.call();
      _openNow();
    });
  }

  /// The agent's greeting is done.
  void openingDone() {
    if (mode == MicOnJoin.afterOpening) _openNow();
  }

  /// The call is over, or the app controls the microphone: never open after
  /// this.
  void close() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
  }

  void _openNow() {
    if (_open || _closed) return;
    _open = true;
    _timer?.cancel();
    _timer = null;
    enable();
  }
}
