import "dart:convert";
import "dart:typed_data";

import "package:collection/collection.dart";
import "package:fixnum/fixnum.dart";

import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/deployment.dart";
import "package:island/island/model/keys.dart";
import "package:island_tunnel/island_tunnel.dart";

final class Pairer {
  const Pairer(this.tunnel, this.at, this.own, this.private, this.base);

  final IslandTunnel tunnel;
  final Deployment at;
  final String own;
  final String private;
  final String base;

  Future<String> proofKey(String peer) async {
    final shared = Uint8List.fromList(await tunnel.x25519(private, peer));
    try {
      return shared.identityProofKey(own, peer);
    } finally {
      shared.fillRange(0, shared.length, 0);
    }
  }

  Future<T> _calling<T>(Future<T> Function(IslandClient client) call) =>
      Edge.calling(at, base, call, timeout: const Duration(seconds: 20));

  Future<String> initiate(
    String peer, {
    bool silent = false,
    HubSigning? hub,
    String? machine,
  }) async {
    final identity = await proofKey(peer);
    Future<(KemKeyPair, PairResponse)> offered(
      Future<PairResponse> Function(PairRequest offer) send,
    ) async {
      final kem = await tunnel.kemKeyPair();
      final issued = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return (
        kem,
        await send(
          PairRequest(
            peerKey: peer,
            kemPublicKey: kem.public,
            issuedUnix: Int64(issued),
            proof: identity.pairMac(
              PairProof.offerBytes(own, peer, kem.public, issued),
            ),
          ),
        ),
      );
    }

    Future<PairResponse> viaEdge(PairRequest offer) =>
        _calling((client) => client.pair(offer));

    final (kem, response) = switch ((machine, hub)) {
      (final String address, _) => await offered(
        (offer) => Edge.machinePair(at, address, offer),
      ),
      (null, final HubSigning _) when !silent => await offered(
        (offer) => Edge.hubPair(at, offer),
      ).onError<Object>((_, _) => offered(viaEdge)),
      (null, _) => await offered(viaEdge),
    };
    final bytes = PairProof.answerBytes(
      own,
      peer,
      kem.public,
      response.kemCiphertext,
    );
    final trusted = hub != null
        ? await tunnel.lockVerify(
            ed25519Public: base64Decode(hub.ed25519),
            mlDsaPublic: base64Decode(hub.mlDsa),
            message: Uint8List.fromList(bytes),
            ed25519Signature: Uint8List.fromList(response.ed25519Signature),
            mlDsaSignature: Uint8List.fromList(response.mlDsaSignature),
          )
        : const ListEquality<int>().equals(
            identity.pairMac(bytes),
            response.proof,
          );
    if (!trusted) {
      throw const FormatException("the answer carries no valid proof");
    }
    final secret = await tunnel.kemDecapsulate(
      kem.handle,
      Uint8List.fromList(response.kemCiphertext),
    );
    return secret.pairedFor(own, peer);
  }

  Future<void> respond(
    PairOffer offer,
    String identity,
    void Function(String key) set,
  ) => _calling((client) async {
    final made = await tunnel.kemEncapsulate(
      Uint8List.fromList(offer.kemPublicKey),
    );
    await client.answer(
      AnswerRequest(
        offer: offer.offer,
        kemCiphertext: made.ciphertext,
        proof: identity.pairMac(
          PairProof.answerBytes(
            offer.fromKey,
            own,
            offer.kemPublicKey,
            made.ciphertext,
          ),
        ),
      ),
    );
    set(made.secret.pairedFor(own, offer.fromKey));
  });
}
