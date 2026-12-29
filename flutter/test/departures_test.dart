// Who left the room, and who only seems to while LiveKit reconnects.

import 'package:echonova_ai_flutter/src/room/departures.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('someone who leaves has left', () {
    expect(Departures().left('agent-1'), isTrue);
  });

  test('a reconnect that brings everyone back is not a departure', () {
    final departures = Departures()..reconnecting();
    expect(departures.left('agent-1'), isFalse);
    expect(departures.reconnected({'agent-1'}), isEmpty);
    expect(departures.left('agent-1'), isTrue);
  });

  test('someone missing after the reconnect has left', () {
    final departures = Departures()..reconnecting();
    expect(departures.left('agent-1'), isFalse);
    expect(departures.left('user-2'), isFalse);
    expect(departures.reconnected({'user-2'}), {'agent-1'});
    expect(departures.reconnected({'user-2'}), isEmpty);
  });

  test('a second reconnect before the first is over keeps who is missing', () {
    final departures = Departures()
      ..reconnecting()
      ..left('agent-1')
      ..reconnecting();
    expect(departures.reconnected(const {}), {'agent-1'});
  });
}
