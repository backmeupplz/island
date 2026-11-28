import "dart:io";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/follow/directory.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/lock/model/roster_check.dart";

part "plan.freezed.dart";

@freezed
abstract class Side with _$Side {
  const factory Side({
    required String publicKey,
    required String presharedKey,
    required IList<String> allowedIps,
    String? endpoint,
  }) = _Side;
}

@freezed
abstract class Fellow with _$Fellow {
  const factory Fellow({
    required String name,
    required String address,
    required String publicKey,
    required String presharedKey,
    String? endpoint,
  }) = _Fellow;
}

@freezed
abstract class Plan with _$Plan {
  const factory Plan({
    required String privateKey,
    required String address,
    required int prefix,
    required String dns,
    required Side hub,
    required Side edge,
    @Default(IListConst<Fellow>([])) IList<Fellow> neighbours,
    @Default(ISetConst<String>({})) ISet<String> direct,
    @Default(false) bool hubFresh,
    @Default(false) bool hubSeen,
    @Default(IMapConst<String, int>({})) IMap<String, int> heard,
    @Default(ISetConst<String>({})) ISet<String> listed,
    @Default(false) bool listedFresh,
    DateTime? locatedAt,
  }) = _Plan;

  const Plan._();

  static const freshFor = Duration(seconds: 180);

  static String endpointOf(String host, int port) =>
      host.contains(":") ? "[$host]:$port" : "$host:$port";

  static String? endpointFrom(String host, int port) =>
      InternetAddress.tryParse(host) == null || port < 1 || port > 65535
      ? null
      : endpointOf(host, port);

  Plan movedHub(String endpoint) =>
      copyWith(hub: hub.copyWith(endpoint: endpoint));

  Plan located(Located seen) {
    final moved = seen.hub == null ? this : movedHub(seen.hub!);
    return moved.copyWith(
      neighbours: neighbours
          .map(
            (fellow) =>
                fellow.copyWith(endpoint: seen.endpoints[fellow.publicKey]),
          )
          .toIList(),
      listed: seen.endpoints.keys.toISet(),
      listedFresh: true,
      locatedAt: seen.at,
    );
  }

  Plan rekeyedEdge(String key) =>
      copyWith(edge: edge.copyWith(presharedKey: key));

  Plan rekeyedHub(String key) => copyWith(hub: hub.copyWith(presharedKey: key));

  Plan rekeyedFellow(String publicKey, String key) => copyWith(
    neighbours: neighbours
        .map(
          (fellow) => fellow.publicKey == publicKey
              ? fellow.copyWith(presharedKey: key)
              : fellow,
        )
        .toIList(),
  );

  Plan met(IList<Fellow> met, [Map<String, String> kept = const {}]) {
    final known = {for (final fellow in neighbours) fellow.publicKey: fellow};
    return copyWith(
      neighbours: met
          .map(
            (fellow) => fellow.copyWith(
              presharedKey:
                  known[fellow.publicKey]?.presharedKey.nonEmpty ??
                  kept[fellow.publicKey] ??
                  fellow.presharedKey,
              endpoint: known[fellow.publicKey]?.endpoint ?? fellow.endpoint,
            ),
          )
          .toIList(),
      direct: direct.intersection(
        met.map((neighbour) => neighbour.publicKey).toISet(),
      ),
    );
  }

  Plan routed(Map<String, int> handshakes, DateTime now) => copyWith(
    direct: paired
        .map((neighbour) => neighbour.publicKey)
        .where((key) => _fresh(handshakes[key] ?? 0, now))
        .toISet(),
    hubFresh: _fresh(handshakes[hub.publicKey] ?? 0, now),
    hubSeen: (handshakes[hub.publicKey] ?? 0) > 0,
    heard: handshakes.lock,
    listedFresh: locatedAt != null && now.difference(locatedAt!) < listedFor,
  );

  static const listedFor = Duration(minutes: 5);

  Iterable<Fellow> get paired => neighbours.where(
    (fellow) =>
        fellow.presharedKey.wireGuardKey &&
        listedFresh &&
        listed.contains(fellow.publicKey),
  );

  static bool _fresh(int millis, DateTime now) =>
      millis > 0 &&
      now.difference(DateTime.fromMillisecondsSinceEpoch(millis)) < freshFor;

  String get config => [
    "[Interface]",
    "PrivateKey = $privateKey",
    "Address = $address/$prefix",
    if (dns.isNotEmpty) "DNS = $dns",
    ..._peer(hub.publicKey, hub.presharedKey, hub.allowedIps, hub.endpoint, 25),
    ..._peer(
      edge.publicKey,
      edge.presharedKey,
      edge.allowedIps,
      edge.endpoint,
      25,
    ),
    for (final neighbour in paired)
      ..._peer(
        neighbour.publicKey,
        neighbour.presharedKey,
        direct.contains(neighbour.publicKey)
            ? IList(["${neighbour.address}/32"])
            : const IListConst([]),
        neighbour.endpoint,
        25,
      ),
  ].join("\n");

  static List<String> _peer(
    String key,
    String psk,
    IList<String> allowed,
    String? endpoint,
    int keepalive,
  ) => [
    "",
    "[Peer]",
    "PublicKey = $key",
    if (psk.wireGuardKey) "PresharedKey = $psk",
    if (allowed.isNotEmpty) "AllowedIPs = ${allowed.join(", ")}",
    if (endpoint != null && endpoint.isNotEmpty) ...[
      "Endpoint = $endpoint",
      "PersistentKeepalive = $keepalive",
    ],
  ];
}

extension PlanChanges on Plan {
  static String short(String key) => key.length > 8 ? key.substring(0, 8) : key;

  String changesFrom(Plan? before) {
    if (before == null) {
      return "home ${short(hub.publicKey)}, the edge ${short(edge.publicKey)} "
          "and ${paired.length} neighbours";
    }
    final was = {for (final fellow in before.paired) fellow.publicKey: fellow};
    final now = {for (final fellow in paired) fellow.publicKey: fellow};
    String listed(Iterable<String> keys) => keys.map(short).join(", ");
    final added = now.keys.where((key) => !was.containsKey(key));
    final removed = was.keys.where((key) => !now.containsKey(key));
    final rekeyed = now.values.where(
      (fellow) =>
          was[fellow.publicKey] != null &&
          was[fellow.publicKey]!.presharedKey != fellow.presharedKey,
    );
    final moved = now.values.where(
      (fellow) =>
          was[fellow.publicKey] != null &&
          was[fellow.publicKey]!.endpoint != fellow.endpoint,
    );
    final rekeyedKeys = listed(rekeyed.map((fellow) => fellow.publicKey));
    final movedKeys = listed(moved.map((fellow) => fellow.publicKey));
    final direct = this.direct.intersection(now.keys.toISet());
    final wasDirect = before.direct.intersection(was.keys.toISet());
    final said = [
      if (before.privateKey != privateKey) "own key changed",
      if (before.address != address) "address now $address",
      if (before.hub.presharedKey != hub.presharedKey) "home's key changed",
      if (before.edge.presharedKey != edge.presharedKey)
        "the edge's key rotated",
      if (before.hub.endpoint != hub.endpoint)
        "home's endpoint now ${hub.endpoint ?? "unknown"}",
      if (before.edge.endpoint != edge.endpoint)
        "the edge's endpoint now ${edge.endpoint ?? "unknown"}",
      if (added.isNotEmpty)
        "${added.length} neighbours added (${listed(added)})",
      if (removed.isNotEmpty)
        "${removed.length} neighbours removed (${listed(removed)})",
      if (rekeyed.isNotEmpty)
        "keys changed with ${rekeyed.length} neighbours ($rekeyedKeys)",
      if (moved.isNotEmpty) "${moved.length} neighbours moved ($movedKeys)",
      if (direct != wasDirect)
        "direct with ${direct.length} neighbours, was ${wasDirect.length}",
    ];
    return said.isEmpty ? "nothing the tunnel sees changed" : said.join("; ");
  }
}

extension MembershipPlan on Membership {
  Plan? plan(String privateKey, Deployment at) {
    final usable =
        at.inSubnet(address) &&
        edge.presharedKey.wireGuardKey &&
        hub.presharedKey.wireGuardKey;
    return usable
        ? Plan(
            privateKey: privateKey,
            address: address,
            prefix: at.prefix,
            dns: at.hubAddress,
            hub: Side(
              publicKey: at.hubKey,
              presharedKey: hub.presharedKey,
              allowedIps: IList([at.subnet]),
            ),
            edge: Side(
              publicKey: at.edgeKey,
              presharedKey: edge.presharedKey,
              allowedIps: IList(["${at.edgeAddress}/32"]),
              endpoint: Plan.endpointOf(at.host, at.edgePort),
            ),
          )
        : null;
  }
}

extension NeighbourFellow on Neighbour {
  Fellow? fellow(Roster? roster, Deployment at) {
    final admitted = roster?.admitting(publicKey);
    final listed = at.lockdown
        ? admitted
        : Admitted(name: name, publicKey: publicKey, address: address);
    if (listed == null ||
        !at.admissible(listed) ||
        (admitted != null && admitted.address != address)) {
      return null;
    }
    return Fellow(
      name: listed.name,
      address: listed.address,
      publicKey: listed.publicKey,
      presharedKey: "",
    );
  }
}

extension on String {
  String? get nonEmpty => isEmpty ? null : this;
}
