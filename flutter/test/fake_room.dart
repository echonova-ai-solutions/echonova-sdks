import 'dart:async';
import 'dart:convert';

import 'package:echonova_ai_flutter/echonova_ai_flutter.dart';
import 'package:echonova_ai_flutter/src/room/call_room.dart';

/// A [CallRoom] that records what the call does and lets tests play the
/// agent.
class FakeRoom implements CallRoom {
  final _signals = StreamController<RoomSignal>.broadcast(sync: true);
  final Map<String, Future<String> Function(RpcRequest)> rpcMethods = {};
  final Map<String, void Function(IncomingTextStream)> textHandlers = {};
  final List<String> log = [];
  final List<RoomMember> _members = [];
  Exception? connectError;
  Exception? prepareError;
  bool micEnabled = false;
  bool micPrepared = false;
  bool? speakerphone;
  int _streams = 0;

  /// LiveKit publishes the tracks again after a reconnect: for a moment the
  /// microphone reads as off although it is on.
  bool republishing = false;

  /// What turning the microphone on throws.
  Error? micError;

  static const agent = 'agent-1';
  static const me = 'user-1';
  static const myTrack = 'TR_mic';

  void _signal(RoomSignal signal) {
    if (!_signals.isClosed) _signals.add(signal);
  }

  @override
  Stream<RoomSignal> get signals => _signals.stream;

  @override
  Iterable<RoomMember> get members => List.of(_members);

  @override
  String? get localIdentity => me;

  @override
  Set<String> get localTrackIds => micEnabled ? {myTrack} : {};

  @override
  bool get isMicrophoneEnabled => micEnabled && !republishing;

  @override
  Future<void> prepareMicrophone(AudioOptions audio) async {
    log.add('prepareMicrophone');
    if (prepareError != null) throw prepareError!;
    micPrepared = true;
  }

  @override
  Future<void> setSpeakerphone(bool on) async => speakerphone = on;

  @override
  Future<void> setMicrophoneEnabled(bool enabled, AudioOptions audio) async {
    log.add('mic:$enabled');
    if (enabled && micError != null) throw micError!;
    micEnabled = enabled;
  }

  @override
  void registerRpcMethod(
    String method,
    Future<String> Function(RpcRequest) handler,
  ) => rpcMethods[method] = handler;

  final List<(String, String, String)> rpcCalls = [];
  String Function(String method, String payload)? rpcResponder;

  @override
  Future<String> performRpc(
    String destination,
    String method,
    String payload, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    rpcCalls.add((destination, method, payload));
    return rpcResponder?.call(method, payload) ?? '{}';
  }

  @override
  void registerTextStreamHandler(
    String topic,
    void Function(IncomingTextStream) handler,
  ) => textHandlers[topic] = handler;

  @override
  Future<void> connect(String url, String token) async {
    log.add('connect:$url');
    if (connectError != null) throw connectError!;
  }

  @override
  Future<void> disconnect() async {
    log.add('disconnect');
    _signal(const RoomDisconnected());
  }

  @override
  Future<void> dispose() async {
    log.add('dispose');
    await _signals.close();
  }

  // --- playing the agent ---------------------------------------------------

  void addAgentBeforeJoin({Map<String, String> attributes = const {}}) =>
      _members.add(
        RoomMember(identity: agent, isAgent: true, attributes: attributes),
      );

  void agentJoins({Map<String, String> attributes = const {}}) {
    final member = RoomMember(
      identity: agent,
      isAgent: true,
      attributes: attributes,
    );
    _members.add(member);
    _signal(MemberJoined(member));
  }

  void humanJoins(String identity) {
    final member = RoomMember(identity: identity, isAgent: false);
    _members.add(member);
    _signal(MemberJoined(member));
  }

  void agentState(String state) => _signal(
    MemberAttributesChanged(
      RoomMember(
        identity: agent,
        isAgent: true,
        attributes: {'lk.agent.state': state},
      ),
    ),
  );

  void agentLeaves() {
    _members.removeWhere((m) => m.identity == agent);
    _signal(const MemberLeft(agent));
  }

  void dropConnection() => _signal(const RoomDisconnected());

  /// Sends one text stream; returns a controller when [chunks] is null so
  /// the test can feed it.
  StreamController<String>? textStream(
    String topic, {
    String from = agent,
    Map<String, String> attributes = const {},
    List<String>? chunks,
    String? id,
  }) {
    final controller = StreamController<String>();
    textHandlers[topic]!(
      IncomingTextStream(
        id: id ?? 'stream-${_streams++}',
        senderIdentity: from,
        attributes: attributes,
        chunks: controller.stream,
      ),
    );
    if (chunks == null) return controller;
    for (final chunk in chunks) {
      controller.add(chunk);
    }
    unawaited(controller.close());
    return null;
  }

  void agentEvent(
    String type, [
    Map<String, Object?> data = const {},
    String from = agent,
  ]) => textStream(
    'echonova.events',
    from: from,
    chunks: [
      jsonEncode({
        'v': 1,
        'type': type,
        'ts': '2026-12-17T09:00:00Z',
        'data': data,
      }),
    ],
  );

  /// Calls a client tool the way the agent does, with the new names.
  Future<String> callTool(
    String name,
    Map<String, Object?> arguments, {
    String from = agent,
  }) => rpcMethods['echonova.client_tool']!(
    RpcRequest(
      callerIdentity: from,
      payload: jsonEncode({
        'call_id': 'call_1',
        'name': name,
        'arguments': arguments,
      }),
    ),
  );
}
