import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/members.dart";
import "package:island/members/store/proposal.dart";
import "package:island/members/widget/card.dart";
import "package:material_ui/material_ui.dart";

class JoinRequest extends StatelessWidget {
  const JoinRequest({required this.member, super.key});

  final Member member;

  @override
  Widget build(BuildContext context) {
    final scope = Caffeine.of(context);
    final colors = Theme.of(context).colorScheme;
    final signer = context.state(canSign);
    final running = context.state(actionRunning);
    final strong = TextStyle(
      fontWeight: FontWeight.w600,
      color: colors.onSurface,
    );
    return IslandCard(
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: member.name, style: strong),
              const TextSpan(text: " wants to join"),
            ],
          ),
          style: const TextStyle(fontSize: 16, height: 1.45),
        ),
        Text.rich(
          TextSpan(
            children: [
              const TextSpan(text: "It should show "),
              TextSpan(
                text: member.publicKey.keyFingerprint,
                style: strong.copyWith(letterSpacing: 0.5),
              ),
              TextSpan(
                text: signer
                    ? ". Only approve if it does."
                    : ". Approve it on a device that can approve.",
              ),
            ],
          ),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        CardButtons(
          primary: signer
              ? ("Approve", running ? null : () => approveAsked(scope, member))
              : null,
          secondary: (
            "Not now",
            running ? null : () => dismissAsked(scope, member),
          ),
        ),
      ],
    );
  }
}
