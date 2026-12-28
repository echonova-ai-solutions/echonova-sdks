/// Tells people who left the room from people LiveKit drops while it reconnects.
library;

/// A full reconnect removes everyone from the room, then adds back who is
/// still there. This holds those departures back until the reconnect is over.
class Departures {
  bool _reconnecting = false;
  final Set<String> _held = {};

  /// A full reconnect started.
  void reconnecting() => _reconnecting = true;

  /// Whether [identity] has left; false while it may still come back.
  bool left(String identity) {
    if (_reconnecting) _held.add(identity);
    return !_reconnecting;
  }

  /// The reconnect is over and [present] are in the room: who left meanwhile.
  Set<String> reconnected(Set<String> present) {
    final gone = _held.difference(present);
    _reconnecting = false;
    _held.clear();
    return gone;
  }
}
