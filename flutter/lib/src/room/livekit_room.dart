/// [CallRoom] over a LiveKit room. The only file that uses LiveKit.
library;

import 'dart:async';
import 'dart:convert';

import 'package:livekit_client/livekit_client.dart' as lk;

import '../config.dart';
import 'call_room.dart';
import 'departures.dart';

/// A LiveKit room for one call.
class LiveKitCallRoom implements CallRoom {
  /// Creates the room.
  LiveKitCallRoom() : _room = lk.Room() {
    _listener = _room.createListener()
      ..listen((event) {
        if (event is lk.RoomReconnectingEvent) _departures.reconnecting();
        if (event is lk.RoomReconnectedEvent) {
          final present = _room.remoteParticipants.keys.toSet();
          _departures.reconnected(present).map(MemberLeft.new).forEach(_signal);
        }
        final signal = switch (event) {
          lk.ParticipantConnectedEvent(:final participant) => MemberJoined(
            _member(participant),
          ),
          lk.ParticipantDisconnectedEvent(:final participant)
              when _departures.left(participant.identity) =>
            MemberLeft(participant.identity),
          lk.ParticipantAttributesChanged(:final participant)
              when participant is lk.RemoteParticipant =>
            MemberAttributesChanged(_member(participant)),
          lk.RoomDisconnectedEvent() => const RoomDisconnected(),
          _ => null,
        };
        if (signal != null) _signal(signal);
      });
  }

  void _signal(RoomSignal signal) {
    if (!_signals.isClosed) _signals.add(signal);
  }

  final lk.Room _room;
  late final lk.EventsListener<lk.RoomEvent> _listener;
  final _signals = StreamController<RoomSignal>.broadcast(sync: true);
  final _departures = Departures();
  lk.LocalAudioTrack? _preparedMic;

  static const _publishOnBehalf = 'lk.publish_on_behalf';

  static RoomMember _member(lk.RemoteParticipant p) {
    final onBehalf = p.attributes[_publishOnBehalf];
    return RoomMember(
      identity: p.identity,
      isAgent:
          p.kind == lk.ParticipantKind.AGENT &&
          (onBehalf == null || onBehalf.isEmpty),
      attributes: Map.unmodifiable(p.attributes),
    );
  }

  static lk.AudioCaptureOptions _capture(AudioOptions audio) =>
      lk.AudioCaptureOptions(
        noiseSuppression: audio.noiseSuppression,
        echoCancellation: audio.echoCancellation,
        autoGainControl: audio.autoGainControl,
      );

  @override
  Stream<RoomSignal> get signals => _signals.stream;

  @override
  Iterable<RoomMember> get members =>
      _room.remoteParticipants.values.map(_member);

  @override
  String? get localIdentity => _room.localParticipant?.identity;

  @override
  Set<String> get localTrackIds => {
    for (final pub
        in _room.localParticipant?.trackPublications.values ??
            const <lk.LocalTrackPublication>[])
      pub.sid,
  };

  @override
  bool get isMicrophoneEnabled {
    final microphone = _room.localParticipant?.getTrackPublicationBySource(
      lk.TrackSource.microphone,
    );
    // The track changes at once; its publication follows a moment later.
    return !(microphone?.track?.muted ?? true);
  }

  @override
  Future<void> prepareMicrophone(AudioOptions audio) async {
    _preparedMic ??= await lk.LocalAudioTrack.create(_capture(audio));
  }

  @override
  Future<void> setSpeakerphone(bool on) async {
    if (!lk.AudioManager.instance.canSwitchSpeakerphone) return;
    await lk.AudioManager.instance.setSpeakerOutputPreferred(on);
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled, AudioOptions audio) async {
    final local = _room.localParticipant;
    if (local == null) return;
    final prepared = _preparedMic;
    if (enabled && prepared != null) {
      _preparedMic = null;
      await local.publishAudioTrack(prepared);
      return;
    }
    await local.setMicrophoneEnabled(
      enabled,
      audioCaptureOptions: _capture(audio),
    );
  }

  @override
  void registerRpcMethod(
    String method,
    Future<String> Function(RpcRequest request) handler,
  ) {
    _room.registerRpcMethod(method, (data) async {
      try {
        return await handler(
          RpcRequest(
            callerIdentity: data.callerIdentity,
            payload: data.payload,
          ),
        );
      } on RoomRpcException catch (e) {
        throw lk.RpcError(code: e.code, message: e.message, data: e.data);
      }
    });
  }

  @override
  Future<String> performRpc(
    String destination,
    String method,
    String payload, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final local = _room.localParticipant;
    if (local == null) {
      throw const RoomRpcException(1503, 'Not connected');
    }
    try {
      return await local.performRpc(
        lk.PerformRpcParams(
          destinationIdentity: destination,
          method: method,
          payload: payload,
          responseTimeoutMs: timeout,
        ),
      );
    } on lk.RpcError catch (e) {
      throw RoomRpcException(e.code, e.message, e.data);
    }
  }

  @override
  void registerTextStreamHandler(
    String topic,
    void Function(IncomingTextStream stream) handler,
  ) {
    _room.registerTextStreamHandler(topic, (reader, identity) {
      final info = reader.info;
      if (info == null) return;
      handler(
        IncomingTextStream(
          id: info.id,
          senderIdentity: identity,
          attributes: Map.unmodifiable(info.attributes),
          chunks: reader.map((chunk) => utf8.decode(chunk.content)),
        ),
      );
    });
  }

  @override
  Future<void> connect(String url, String token) => _room.connect(url, token);

  @override
  Future<void> disconnect() => _room.disconnect();

  @override
  Future<void> dispose() async {
    final prepared = _preparedMic;
    _preparedMic = null;
    await prepared?.stop();
    await _listener.dispose();
    await _signals.close();
    await _room.dispose();
  }
}
