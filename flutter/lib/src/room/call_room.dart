/// The few room operations a call needs, so the call logic can be tested
/// without a real connection.
library;

import 'dart:async';

import '../config.dart';

/// An incoming RPC request.
class RpcRequest {
  /// Creates the request.
  const RpcRequest({required this.callerIdentity, required this.payload});

  /// Who called.
  final String callerIdentity;

  /// The request payload.
  final String payload;
}

/// An incoming text stream.
class IncomingTextStream {
  /// Creates the stream.
  const IncomingTextStream({
    required this.id,
    required this.senderIdentity,
    required this.attributes,
    required this.chunks,
  });

  /// The stream's ID.
  final String id;

  /// Who sent it.
  final String senderIdentity;

  /// The stream's attributes.
  final Map<String, String> attributes;

  /// The text, chunk by chunk; done when the stream ends.
  final Stream<String> chunks;
}

/// A remote participant.
class RoomMember {
  /// Creates the member.
  const RoomMember({
    required this.identity,
    required this.isAgent,
    this.attributes = const {},
  });

  /// The participant's identity.
  final String identity;

  /// Whether it is an agent (not one publishing for another).
  final bool isAgent;

  /// Its attributes.
  final Map<String, String> attributes;
}

/// Something that happened in the room.
sealed class RoomSignal {
  const RoomSignal();
}

/// A participant joined.
class MemberJoined extends RoomSignal {
  /// Creates the signal.
  const MemberJoined(this.member);

  /// Who joined.
  final RoomMember member;
}

/// A participant left.
class MemberLeft extends RoomSignal {
  /// Creates the signal.
  const MemberLeft(this.identity);

  /// Who left.
  final String identity;
}

/// A participant's attributes changed.
class MemberAttributesChanged extends RoomSignal {
  /// Creates the signal.
  const MemberAttributesChanged(this.member);

  /// The member, with its new attributes.
  final RoomMember member;
}

/// The room disconnected.
class RoomDisconnected extends RoomSignal {
  /// Creates the signal.
  const RoomDisconnected();
}

/// An RPC call failed; [code] is one of LiveKit's codes or the agent's.
class RoomRpcException implements Exception {
  /// Creates the exception.
  const RoomRpcException(this.code, this.message, [this.data]);

  /// The error code.
  final int code;

  /// The error message.
  final String message;

  /// Extra data the other side sent.
  final String? data;

  @override
  String toString() => 'RoomRpcException($code, $message)';
}

/// The room a call runs in.
abstract interface class CallRoom {
  /// Room events.
  Stream<RoomSignal> get signals;

  /// The participants already in the room.
  Iterable<RoomMember> get members;

  /// Our own identity, once connected.
  String? get localIdentity;

  /// IDs of our own published tracks.
  Set<String> get localTrackIds;

  /// Whether our microphone is published and on.
  bool get isMicrophoneEnabled;

  /// Prepares the microphone before joining, so the permission prompt comes
  /// first. Throws if it can't be opened.
  Future<void> prepareMicrophone(AudioOptions audio);

  /// Routes the call's audio to the speaker (or not).
  Future<void> setSpeakerphone(bool on);

  /// Publishes the microphone, or turns it on or off.
  Future<void> setMicrophoneEnabled(bool enabled, AudioOptions audio);

  /// Answers RPC [method] with [handler]. A [handler] error with an RPC
  /// code is sent back as that code; any other as an application error.
  void registerRpcMethod(
    String method,
    Future<String> Function(RpcRequest request) handler,
  );

  /// Calls RPC [method] on [destination]. Throws [RoomRpcException].
  Future<String> performRpc(
    String destination,
    String method,
    String payload, {
    Duration timeout,
  });

  /// Passes every text stream on [topic] to [handler].
  void registerTextStreamHandler(
    String topic,
    void Function(IncomingTextStream stream) handler,
  );

  /// Joins the room.
  Future<void> connect(String url, String token);

  /// Leaves the room.
  Future<void> disconnect();

  /// Frees everything; the room can't be used after.
  Future<void> dispose();
}
