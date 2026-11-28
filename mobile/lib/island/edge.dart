import "dart:convert";
import "dart:io";

import "package:crypto/crypto.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter/services.dart";
import "package:grpc/grpc.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/keys.dart";
import "package:island_tunnel/island_tunnel.dart";

class Edge {
  const Edge();

  static const asset = "assets/deployment.json";

  Future<Deployment> deployment() async => Deployment.fromJson(
    jsonDecode(await rootBundle.loadString(asset)) as Map<String, Object?>,
  );

  Future<Membership> enrol(IslandTunnel tunnel, EnrolSecrets secrets) async {
    final at = await deployment();
    final sealing = await tunnel.kemEncapsulate(base64Decode(at.edgeKem));
    final channel = pinned(at, at.host, at.port);
    try {
      final reply = await EnrolmentClient(channel).enrol(
        EnrolRequest(
          edgeKemCiphertext: sealing.ciphertext,
          sealed: sealing.secret.sealed(
            "island/v1 enrol request",
            secrets.writeToBuffer(),
          ),
        ),
        options: CallOptions(timeout: const Duration(seconds: 20)),
      );
      final opened = sealing.secret.opened(
        "island/v1 enrol reply",
        reply.sealed,
      );
      if (opened == null) {
        throw const FormatException("the edge's reply did not open");
      }
      return Membership.fromBuffer(opened);
    } finally {
      await channel.shutdown();
    }
  }

  static Future<T> calling<T>(
    Deployment at,
    String base,
    Future<T> Function(IslandClient client) call, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final channel = island(at);
    try {
      return await call(client(channel, base, CallOptions(timeout: timeout)));
    } finally {
      await channel.shutdown();
    }
  }

  static Future<SignedRoster?> current(Deployment at) async {
    final channel = _hub(at);
    try {
      final held = await HubClient(channel).current(
        CurrentRequest(),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      );
      return held.hasRoster() ? held.roster : null;
    } finally {
      await channel.shutdown();
    }
  }

  static Future<List<SignedRoster>> history(Deployment at, Int64 after) async {
    final channel = _hub(at);
    try {
      return (await HubClient(channel).history(
        HistoryRequest(after: after),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      )).rosters;
    } finally {
      await channel.shutdown();
    }
  }

  static Future<PairResponse> hubPair(Deployment at, PairRequest offer) async {
    final channel = _hub(at);
    try {
      return (await HubClient(channel).pair(
        HubPairRequest(offer: offer),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      )).answer;
    } finally {
      await channel.shutdown();
    }
  }

  static ClientChannel _hub(Deployment at) => ClientChannel(
    at.hubAddress,
    port: at.deliverPort,
    options: const ChannelOptions(
      credentials: ChannelCredentials.insecure(),
      connectTimeout: Duration(seconds: 10),
    ),
  );

  static Future<void> deliver(Deployment at, SignedRoster roster) async {
    final channel = ClientChannel(
      at.hubAddress,
      port: at.deliverPort,
      options: const ChannelOptions(
        credentials: ChannelCredentials.insecure(),
        connectTimeout: Duration(seconds: 10),
      ),
    );
    try {
      await HubClient(channel).deliver(
        DeliverRequest(roster: roster),
        options: CallOptions(timeout: const Duration(seconds: 15)),
      );
    } finally {
      await channel.shutdown();
    }
  }

  static IslandClient client(
    ClientChannel channel,
    String base, [
    CallOptions? options,
  ]) => IslandClient(
    channel,
    options: options,
    interceptors: [CallTagging(base)],
  );

  static ClientChannel island(Deployment at) =>
      pinned(at, at.edgeAddress, at.coordinatorPort);

  static ClientChannel pinned(Deployment at, String host, int port) {
    final body = at.certificate
        .split("\n")
        .where((line) => !line.startsWith("-----"))
        .join();
    final fingerprint = sha256.convert(base64Decode(body)).toString();
    bool trusted(X509Certificate presented, String _) =>
        sha256.convert(presented.der).toString() == fingerprint;
    return ClientChannel(
      host,
      port: port,
      options: ChannelOptions(
        credentials: ChannelCredentials.secure(
          certificates: utf8.encode(at.certificate),
          onBadCertificate: trusted,
        ),
        connectTimeout: const Duration(seconds: 10),
        keepAlive: const ClientKeepAliveOptions(
          pingInterval: Duration(seconds: 30),
          timeout: Duration(seconds: 10),
          permitWithoutCalls: true,
        ),
      ),
    );
  }
}

final class CallTagging extends ClientInterceptor {
  CallTagging(this.base);

  final String base;

  CallOptions _tagged(
    ClientMethod<Object?, Object?> method,
    CallOptions options,
  ) => options.mergedWith(
    CallOptions(
      metadata: {
        "island-call": base.callValue(
          method.path,
          DateTime.now().millisecondsSinceEpoch ~/ 1000,
        ),
      },
    ),
  );

  @override
  ResponseFuture<R> interceptUnary<Q, R>(
    ClientMethod<Q, R> method,
    Q request,
    CallOptions options,
    ClientUnaryInvoker<Q, R> invoker,
  ) => invoker(method, request, _tagged(method, options));

  @override
  ResponseStream<R> interceptStreaming<Q, R>(
    ClientMethod<Q, R> method,
    Stream<Q> requests,
    CallOptions options,
    ClientStreamingInvoker<Q, R> invoker,
  ) => invoker(method, requests, _tagged(method, options));
}
