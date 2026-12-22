import "package:island_tunnel/island_tunnel.dart";

sealed class TunnelEvent {
  const TunnelEvent();

  static TunnelEvent? decoded(Object? pushed) => switch (pushed) {
    {"event": "state", "state": final String name} => switch (TunnelState.named(
      name,
    )) {
      final TunnelState state => TunnelStateChanged(state),
      null => null,
    },
    {"event": "link", "key": final String key, "handshake": final int at} =>
      LinkChanged(key, at),
    {"event": "wake"} => const DeviceWoke(),
    {"event": "log", "line": final String line} => LogWritten(line),
    {"event": "status", "status": final String text} => StatusChanged(text),
    {"event": "kept", "key": final String key} => EntryKept(key),
    _ => null,
  };
}

final class TunnelStateChanged extends TunnelEvent {
  const TunnelStateChanged(this.state);

  final TunnelState state;

  @override
  bool operator ==(Object other) =>
      other is TunnelStateChanged && other.state == state;

  @override
  int get hashCode => state.hashCode;
}

final class LinkChanged extends TunnelEvent {
  const LinkChanged(this.publicKey, this.handshake);

  final String publicKey;
  final int handshake;

  @override
  bool operator ==(Object other) =>
      other is LinkChanged &&
      other.publicKey == publicKey &&
      other.handshake == handshake;

  @override
  int get hashCode => Object.hash(publicKey, handshake);
}

final class DeviceWoke extends TunnelEvent {
  const DeviceWoke();

  @override
  bool operator ==(Object other) => other is DeviceWoke;

  @override
  int get hashCode => 0;
}

final class LogWritten extends TunnelEvent {
  const LogWritten(this.line);

  final String line;

  @override
  bool operator ==(Object other) => other is LogWritten && other.line == line;

  @override
  int get hashCode => line.hashCode;
}

/// The status of a tunnel that follows home itself, as JSON.
final class StatusChanged extends TunnelEvent {
  const StatusChanged(this.text);

  final String text;

  @override
  bool operator ==(Object other) =>
      other is StatusChanged && other.text == text;

  @override
  int get hashCode => text.hashCode;
}

/// A tunnel that follows home itself wrote one of the app's kept entries.
final class EntryKept extends TunnelEvent {
  const EntryKept(this.key);

  final String key;

  @override
  bool operator ==(Object other) => other is EntryKept && other.key == key;

  @override
  int get hashCode => key.hashCode;
}
