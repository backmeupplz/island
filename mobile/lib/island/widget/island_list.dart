import "package:collection/collection.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/heard.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:island/island/widget/island_row.dart";
import "package:island/lock/model/roster_check.dart";
import "package:material_ui/material_ui.dart";

class IslandList extends StatelessWidget {
  const IslandList({super.key});

  @override
  Widget build(BuildContext context) {
    final status = context.state(following);
    final at = context.state(deployment);
    if (status is! StatusRunning || at == null) {
      return const SizedBox.shrink();
    }
    final own = context.state(ownKey);
    final roster = context.state(trusted)?.roster;
    final members = roster?.members.where((each) => each.publicKey != own);
    final mine = own == null ? null : roster?.admitting(own)?.name;
    String handshake(int heard) => "handshake ${heard.ago ?? "never"}";
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            "On your island",
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
        const Divider(),
        IslandRow(
          name: "${mine ?? "This device"} (this device)",
          address: status.address,
          state: [
            if (context.state(approved)) "On" else "Waiting for approval",
          ],
        ),
        IslandRow(
          name: "Home",
          address: at.hubAddress,
          state: [
            if (status.home) "Reachable" else "Not reachable",
            status.hub ?? "endpoint not known yet",
            handshake(status.hubHeard),
          ],
          codes: {?status.hub},
        ),
        IslandRow(
          name: at.edgeName.isEmpty ? "Edge" : at.edgeName,
          address: at.edgeAddress,
          state: [
            if (status.edgeHeard.fresh) "Reachable" else "Not reachable",
            ?status.edge,
            handshake(status.edgeHeard),
          ],
          codes: {?status.edge},
        ),
        for (final machine in at.machines)
          IslandRow(
            name: machine.name.isEmpty ? "Machine" : machine.name,
            address: machine.address,
            state: [
              if (status.home)
                "Through home"
              else
                "Not reachable while home is down",
            ],
          ),
        for (final member in members ?? const <Admitted>[])
          _Member(
            name: member.name,
            address: member.address,
            fellow: status.fellows.firstWhereOrNull(
              (each) => each.publicKey == member.publicKey,
            ),
          ),
        if (members == null)
          for (final fellow in status.fellows)
            _Member(name: fellow.name, address: fellow.address, fellow: fellow),
      ],
    );
  }
}

class _Member extends StatelessWidget {
  const _Member({required this.name, required this.address, this.fellow});

  final String name;
  final String address;
  final FellowStatus? fellow;

  @override
  Widget build(BuildContext context) {
    final seen = fellow;
    if (seen == null || !(seen.online || seen.direct)) {
      return IslandRow(name: name, address: address, state: const ["Offline"]);
    }
    return IslandRow(
      name: name,
      address: address,
      state: [
        if (seen.direct) "Direct" else "Through home",
        ?seen.endpoint,
        if (seen.heard.ago case final String ago) "handshake $ago",
      ],
      codes: {?seen.endpoint},
    );
  }
}
