import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/network.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/members.dart";
import "package:island/members/store/proposal.dart";
import "package:island/members/store/recovering.dart";
import "package:island/members/widget/card.dart";
import "package:island/members/widget/recover_screen.dart";
import "package:material_ui/material_ui.dart";

class ProposalCard extends StatelessWidget {
  const ProposalCard({super.key});

  @override
  Widget build(BuildContext context) {
    final checked = context.state(checkedProposal);
    final held = context.state(trusted)?.roster;
    if (checked == null ||
        (held != null &&
            checked.roster.version.unsigned <= held.version.unsigned)) {
      return const SizedBox.shrink();
    }
    final scope = Caffeine.of(context);
    final keys = context.state(lockKeys);
    final mine = context.state(ownLock);
    final running = context.state(actionRunning);
    bool listed(Iterable<LockKey> among, LockKey key) =>
        among.any((each) => each.same(key) && each.recovery == key.recovery);
    bool admits(Iterable<Admitted> among, Admitted member) => among.any(
      (each) =>
          each.publicKey == member.publicKey &&
          each.address == member.address &&
          each.name == member.name,
    );
    final next = checked.roster;
    final before = held?.members ?? const <Admitted>[];
    final at = context.state(deployment);
    final network = checked.network;
    final changes = [
      if (network != null && at != null) ...at.changesTo(network),
      for (final key in next.lockKeys.where((key) => !listed(keys, key)))
        "Lets ${key.named} approve devices · ${key.shown}",
      for (final key in keys.where((key) => !listed(next.lockKeys, key)))
        "Stops ${key.named} approving devices",
      for (final member in next.members.where((each) => !admits(before, each)))
        "Adds ${member.name}",
      for (final member in before.where((each) => !admits(next.members, each)))
        "Removes ${member.name}",
    ];
    final signedByMe =
        mine != null && checked.valid.any((key) => key.same(mine));
    final confirmable = context.state(canSign) && !signedByMe;
    final recoverable =
        context.state(recoveryKey) != null &&
        checked.valid.none((key) => key.recovery);
    return IslandCard(
      children: [
        Text(
          "${checked.by.recovery ? "Your recovery phrase" : checked.by.named} "
          "wants to change "
          "${network == null ? "who can approve" : "your island's network"}",
          style: const TextStyle(fontSize: 16, height: 1.45),
        ),
        Text(
          [
            ...changes,
            if (network != null) "Confirm it only if you made this change.",
            if (!confirmable) "It waits for a second device that can approve.",
          ].join("\n"),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        if (confirmable)
          CardButtons(
            primary: (
              "Confirm",
              running ? null : () => countersignAsked(scope, checked.signed),
            ),
          ),
        if (recoverable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: running
                  ? null
                  : () {
                      recoverOpened(scope);
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              RecoverScreen(proposal: checked.signed),
                        ),
                      );
                    },
              child: const Text("Use the recovery phrase you already have"),
            ),
          ),
      ],
    );
  }
}
