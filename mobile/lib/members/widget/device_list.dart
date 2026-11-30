import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/widget/leave.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/members.dart";
import "package:island/members/store/proposal.dart";
import "package:island/members/widget/device_row.dart";
import "package:island/members/widget/recovery_screen.dart";
import "package:material_ui/material_ui.dart";

class DeviceList extends StatelessWidget {
  const DeviceList({required this.offered, super.key});

  final IList<LockKey> offered;

  @override
  Widget build(BuildContext context) {
    final scope = Caffeine.of(context);
    final keys = context.state(lockKeys);
    final members =
        context.state(trusted)?.roster.members ?? const <Admitted>[];
    final own = context.state(ownKey);
    final signer = context.state(canSign) && !context.state(actionRunning);
    final asking = offered
        .where((key) => !keys.any((known) => known.same(key)))
        .toList();
    bool named(LockKey key, String called) =>
        !key.recovery && key.name.label == called.label;
    final pending = context.state(checkedProposal) != null;
    void Function()? trusting(LockKey? key) =>
        key != null && signer && !pending ? () => trustAsked(scope, key) : null;
    final loose = keys.where(
      (key) => !key.recovery && !members.any((each) => named(key, each.name)),
    );
    final waiting = asking.where(
      (key) => !key.recovery && !members.any((each) => named(key, each.name)),
    );
    final recovering = asking.firstWhereOrNull((key) => key.recovery);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        for (final member in members)
          _Member(
            member: member,
            mine: member.publicKey == own,
            approves: keys.any((key) => named(key, member.name)),
            asks: asking.firstWhereOrNull((key) => named(key, member.name)),
            trusting: trusting,
          ),
        for (final key in loose)
          DeviceRow(name: key.named, note: "Can approve"),
        for (final key in waiting)
          DeviceRow(
            name: key.named,
            note: "Asks to approve · ${key.shown}",
            trust: trusting(key),
          ),
        DeviceRow(
          name: "Recovery phrase",
          note: context.state(recoveryKey) != null
              ? "Saved offline · can approve"
              : recovering != null
              ? "Waiting to be trusted · ${recovering.shown}"
              : "Not set up",
          trust: trusting(recovering),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const RecoveryScreen()),
          ),
        ),
      ],
    );
  }
}

class _Member extends StatelessWidget {
  const _Member({
    required this.member,
    required this.mine,
    required this.approves,
    required this.asks,
    required this.trusting,
  });

  final Admitted member;
  final bool mine;
  final bool approves;
  final LockKey? asks;
  final void Function()? Function(LockKey? key) trusting;

  @override
  Widget build(BuildContext context) {
    final scope = Caffeine.of(context);
    final signer = context.state(canSign) && !context.state(actionRunning);
    final note = [
      if (mine) "This device",
      if (approves)
        "can approve"
      else if (asks case final LockKey asking)
        "asks to approve · ${asking.shown}",
    ].join(" · ");
    return DeviceRow(
      name: member.name,
      note: note.isEmpty ? null : note[0].toUpperCase() + note.substring(1),
      trust: trusting(asks),
      actions: [
        if (mine && context.state(ownLock) == null && !approves)
          (
            label: "Let this device approve",
            run: () => lockOfferAsked(scope, member.name),
          ),
        if (mine) (label: "Leave island", run: () => askToLeave(context)),
        if (signer) (label: "Rename", run: () => _rename(context, member)),
        if (!mine && signer)
          (label: "Remove", run: () => _confirm(context, member)),
      ],
    );
  }

  static Future<void> _rename(BuildContext context, Admitted member) async {
    final scope = Caffeine.of(context);
    final field = context.state(renameField, listen: false)..text = member.name;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text("Rename ${member.name}"),
        content: TextField(
          controller: field,
          autofocus: true,
          autocorrect: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => Navigator.of(dialog).pop(true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text("Rename"),
          ),
        ],
      ),
    );
    final name = field.text.trim();
    if ((sure ?? false) && name.isNotEmpty && name != member.name) {
      renameAsked(scope, (member: member, name: name));
    }
  }

  static Future<void> _confirm(BuildContext context, Admitted member) async {
    final scope = Caffeine.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text("Remove ${member.name}?"),
        content: const Text("It leaves your island at once."),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text("Keep"),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text("Remove"),
          ),
        ],
      ),
    );
    if (sure ?? false) {
      removeAsked(scope, member);
    }
  }
}
