import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/island/model/network.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/members.dart";
import "package:island/members/store/proposal.dart";
import "package:island/members/widget/card.dart";
import "package:material_ui/material_ui.dart";

class NetworkOfferCard extends StatelessWidget {
  const NetworkOfferCard({required this.offer, super.key});

  final NetworkOffer offer;

  @override
  Widget build(BuildContext context) {
    final held = context.state(deployment);
    final pending = context.state(checkedProposal)?.network;
    if (held == null ||
        offer.network.sameContent(held) ||
        (pending != null && pending.sameContent(offer.network))) {
      return const SizedBox.shrink();
    }
    final scope = Caffeine.of(context);
    final running = context.state(actionRunning);
    final signer = context.state(canSign);
    return IslandCard(
      children: [
        Text(
          offer.fromBuild
              ? "This build carries a change to your island's network"
              : "The edge offers a change to your island's network",
          style: const TextStyle(fontSize: 16, height: 1.45),
        ),
        Text(
          [
            ...held.changesTo(offer.network),
            "Approve it only if you made this change.",
            "It takes effect once two devices that can approve agree.",
            if (!signer) "A device that can approve has to trust it.",
          ].join("\n"),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (signer)
          CardButtons(
            primary: (
              "Trust",
              running ? null : () => networkTrustAsked(scope, offer.network),
            ),
          ),
      ],
    );
  }
}
