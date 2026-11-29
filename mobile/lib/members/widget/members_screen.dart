import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/screen_body.dart";
import "package:island/follow/follower.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/inviting.dart";
import "package:island/members/store/members.dart";
import "package:island/members/widget/device_list.dart";
import "package:island/members/widget/invite_screen.dart";
import "package:island/members/widget/join_request.dart";
import "package:island/members/widget/network_offer_card.dart";
import "package:island/members/widget/proposal_card.dart";
import "package:material_ui/material_ui.dart";

class MembersScreen extends StatelessWidget {
  const MembersScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text("Your devices")),
    body: switch (context.state(listing)) {
      ListingLoading() => const Center(child: CircularProgressIndicator()),
      ListingFailed(:final detail) => ScreenBody(
        spacing: 8,
        children: [
          Text(
            "Can't load your devices right now.",
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          Details(detail),
          const Spacer(),
          FilledButton(
            onPressed: () => rosterAsked(Caffeine.of(context)),
            child: const Text("Try again"),
          ),
        ],
      ),
      final ListingListed listed => _Listed(listed),
    },
  );
}

class _Listed extends StatelessWidget {
  const _Listed(this.listed);

  final ListingListed listed;

  @override
  Widget build(BuildContext context) {
    final roster = context.state(trusted)?.roster;
    final text = Theme.of(context).textTheme;
    return ScreenBody(
      children: [
        if (listed.working case final String what) ...[
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 16),
            child: Text(what, style: text.bodyMedium),
          ),
        ],
        if (listed.problem case final String problem)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  problem,
                  style: text.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.tertiary,
                  ),
                ),
                if (listed.detail case final String detail) Details(detail),
              ],
            ),
          ),
        for (final member in listed.members.where(
          (member) => roster?.admitting(member.publicKey) == null,
        ))
          JoinRequest(member: member),
        const ProposalCard(),
        for (final offer in listed.networks) NetworkOfferCard(offer: offer),
        const SizedBox(height: 12),
        DeviceList(offered: listed.offered),
        const SizedBox(height: 16),
        Text(
          "Adding or removing a device that can approve, or changing the "
          "island's network, needs two of them to agree.",
          style: text.bodyMedium,
        ),
        const Spacer(),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: () {
            inviteAsked(Caffeine.of(context), "");
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const InviteScreen()),
            );
          },
          child: const Text("Add a device"),
        ),
      ],
    );
  }
}
