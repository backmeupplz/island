import "dart:convert";
import "dart:typed_data";

import "package:collection/collection.dart";
import "package:crypto/crypto.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";

const networkVersion = 1;

extension DeploymentNetwork on Deployment {
  Network get network => Network(
    version: networkVersion,
    host: host._set,
    port: port._set,
    certificate: _der(certificate)._set,
    hubKey: hubKey._set,
    hubAddress: hubAddress._set,
    edgeKey: edgeKey._set,
    edgeAddress: edgeAddress._set,
    edgeName: edgeName._set,
    edgePort: edgePort._set,
    prefix: prefix._set,
    coordinatorPort: coordinatorPort._set,
    edgeKem: base64Decode(edgeKem)._set,
    hubEd25519: base64Decode(hubSigning.ed25519)._set,
    hubMlDsa: base64Decode(hubSigning.mlDsa)._set,
    poolFirst: poolFirst._set,
    poolLast: poolLast._set,
    machines: [
      for (final machine in machines)
        NetworkMachine(
          name: machine.name._set,
          address: machine.address._set,
          publicKey: machine.publicKey._set,
        ),
    ],
    lockKeys: [
      for (final pin in lockKeys)
        LockKey(
          ed25519: base64Decode(pin.ed25519)._set,
          mlDsa: base64Decode(pin.mlDsa)._set,
          name: pin.name._set,
          recovery: pin.recovery ? true : null,
        ),
    ],
    minRosterVersion: minRosterVersion == 0 ? null : Int64(minRosterVersion),
    deliverPort: deliverPort._set,
    rosterDigest: _hexBytes(rosterDigest)._set,
    previous: _hexBytes(previous)._set,
  );

  Uint8List get encoded => network.writeToBuffer();

  String get digest => NetworkBytes.digestText(encoded);

  static Deployment? decoded(List<int> bytes) {
    final Network network;
    try {
      network = Network.fromBuffer(bytes);
    } on Object {
      return null;
    }
    if (network.version != networkVersion) {
      return null;
    }
    final deployment = Deployment(
      host: network.host,
      port: network.port,
      certificate: _pem(network.certificate),
      hubKey: network.hubKey,
      hubAddress: network.hubAddress,
      edgeKey: network.edgeKey,
      edgeAddress: network.edgeAddress,
      edgeName: network.edgeName,
      edgePort: network.edgePort,
      prefix: network.prefix,
      coordinatorPort: network.coordinatorPort,
      edgeKem: base64Encode(network.edgeKem),
      hubSigning: HubSigning(
        ed25519: base64Encode(network.hubEd25519),
        mlDsa: base64Encode(network.hubMlDsa),
      ),
      poolFirst: network.poolFirst,
      poolLast: network.poolLast,
      machines: [
        for (final machine in network.machines)
          MachinePin(
            address: machine.address,
            publicKey: machine.publicKey,
            name: machine.name,
          ),
      ].lock,
      lockKeys: [
        for (final key in network.lockKeys)
          LockPin(
            name: key.name,
            ed25519: base64Encode(key.ed25519),
            mlDsa: base64Encode(key.mlDsa),
            recovery: key.recovery,
          ),
      ].lock,
      minRosterVersion: network.minRosterVersion.toInt(),
      deliverPort: network.deliverPort,
      rosterDigest: _hex(network.rosterDigest),
      previous: _hex(network.previous),
    );
    final sized =
        network.edgeKem.length == 1184 &&
        network.hubEd25519.length == 32 &&
        network.hubMlDsa.length == 1952 &&
        network.lockKeys.every(
          (key) => key.ed25519.length == 32 && key.mlDsa.length == 1952,
        ) &&
        (network.rosterDigest.isEmpty || network.rosterDigest.length == 32) &&
        (network.previous.isEmpty || network.previous.length == 32);
    return sized && const ListEquality<int>().equals(deployment.encoded, bytes)
        ? deployment
        : null;
  }
}

extension NetworkVersions on Deployment {
  Deployment get content => copyWith(previous: "");

  bool sameContent(Deployment other) =>
      const ListEquality<int>().equals(content.encoded, other.content.encoded);

  Deployment following(Deployment before) =>
      copyWith(previous: _hex(before.encoded.networkDigest));

  List<String> changesTo(Deployment next) {
    String named(MachinePin machine) =>
        machine.name.isEmpty ? "without a name" : machine.name;
    final keys = {for (final machine in machines) machine.publicKey: machine};
    final nextKeys = {
      for (final machine in next.machines) machine.publicKey: machine,
    };
    String renamed(MachinePin old, MachinePin machine) =>
        "Changes machine ${named(old)} to ${named(machine)} · "
        "${machine.address}";
    final pool =
        "Gives new devices addresses from ${next.poolFirst} to "
        "${next.poolLast}";
    return [
      for (final machine in next.machines)
        if (!keys.containsKey(machine.publicKey))
          "Adds machine ${named(machine)} · ${machine.address}",
      for (final machine in machines)
        if (!nextKeys.containsKey(machine.publicKey))
          "Removes machine ${named(machine)} · ${machine.address}",
      for (final machine in next.machines)
        if (keys[machine.publicKey] case final MachinePin old
            when old != machine)
          renamed(old, machine),
      if (host != next.host || port != next.port)
        "Moves the edge's enrolment to ${next.host}:${next.port}",
      if (_der(certificate).hex != _der(next.certificate).hex)
        "Replaces the edge's certificate",
      if (edgeKem != next.edgeKem) "Replaces the edge's enrolment key",
      if (edgeKey != next.edgeKey) "Replaces the edge's WireGuard key",
      if (edgeAddress != next.edgeAddress)
        "Moves the edge to ${next.edgeAddress} on the island",
      if (edgePort != next.edgePort)
        "Moves the edge's WireGuard port to ${next.edgePort}",
      if (edgeName != next.edgeName) "Renames the edge to ${next.edgeName}",
      if (coordinatorPort != next.coordinatorPort)
        "Moves the coordinator to port ${next.coordinatorPort}",
      if (hubKey != next.hubKey) "Replaces home's WireGuard key",
      if (hubAddress != next.hubAddress)
        "Moves home to ${next.hubAddress} on the island",
      if (hubSigning != next.hubSigning) "Replaces home's directory key",
      if (deliverPort != next.deliverPort)
        "Moves home's service to port ${next.deliverPort}",
      if (prefix != next.prefix)
        "Changes the island's subnet to /${next.prefix}",
      if (poolFirst != next.poolFirst || poolLast != next.poolLast) pool,
      if (lockKeys != next.lockKeys)
        "Changes the lock keys a new device trusts before its first roster",
      if (minRosterVersion != next.minRosterVersion ||
          rosterDigest.toLowerCase() != next.rosterDigest.toLowerCase())
        "Changes the roster a new device starts from",
    ];
  }
}

extension NetworkBytes on List<int> {
  static final _domain = utf8.encode("island/v1 network");

  static String digestText(List<int> bytes) =>
      base64Url.encode(bytes.networkDigest).replaceAll("=", "");

  List<int> get networkDigest => sha256.convert([..._domain, 0, ...this]).bytes;
}

List<int> requestToken(String code) => sha256.convert([
  ...utf8.encode("island/v1 network request"),
  0,
  ...utf8.encode(code),
]).bytes;

Uint8List _der(String pem) => base64Decode(
  pem
      .split("\n")
      .map((line) => line.trim())
      .where((line) => !line.startsWith("-----"))
      .join(),
);

String _pem(List<int> der) {
  if (der.isEmpty) {
    return "";
  }
  final body = base64Encode(der);
  final lines = [
    for (var at = 0; at < body.length; at += 64)
      body.substring(at, at + 64 > body.length ? body.length : at + 64),
  ];
  return "-----BEGIN CERTIFICATE-----\n${lines.join("\n")}\n"
      "-----END CERTIFICATE-----\n";
}

Uint8List _hexBytes(String hex) => Uint8List.fromList([
  for (var at = 0; at + 1 < hex.length; at += 2)
    int.parse(hex.substring(at, at + 2), radix: 16),
]);

extension on List<int> {
  String get hex => _hex(this);
}

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, "0")).join();

extension on String {
  String? get _set => isEmpty ? null : this;
}

extension on int {
  int? get _set => this == 0 ? null : this;
}

extension on Uint8List {
  Uint8List? get _set => isEmpty ? null : this;
}
