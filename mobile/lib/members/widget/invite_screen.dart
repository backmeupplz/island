import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/screen_body.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/join/model/invitation.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/inviting.dart";
import "package:material_ui/material_ui.dart";
import "package:qr_flutter/qr_flutter.dart";

class InviteScreen extends StatelessWidget {
  const InviteScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text("Add a device")),
    body: switch (context.state(inviting)) {
      InvitingIdle() ||
      InvitingWorking() => const Center(child: CircularProgressIndicator()),
      InvitingFailed(:final detail) => ScreenBody(
        spacing: 8,
        children: [
          Text(
            "Couldn't make a code right now.",
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          Details(detail),
          const Spacer(),
          FilledButton(
            onPressed: () => inviteAsked(Caffeine.of(context)),
            child: const Text("Try again"),
          ),
        ],
      ),
      InvitingOpen(:final invitation) => _Open(invitation: invitation),
    },
  );
}

class _Open extends StatelessWidget {
  const _Open({required this.invitation});

  final InviteResponse invitation;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final until = DateTime.fromMillisecondsSinceEpoch(
      invitation.expiresUnix.toInt() * 1000,
    );
    final muted = TextStyle(
      fontSize: 14,
      height: 1.6,
      color: colors.onSurfaceVariant,
    );
    final text = Invitation.payload(
      invitation.code,
      at: context.state(deployment),
    );
    return ScreenBody(
      spacing: 24,
      children: [
        Text(
          "Install island on the new device, open it and scan this code.",
          style: Theme.of(context).textTheme.bodyLarge
              ?.copyWith(color: colors.onSurfaceVariant),
        ),
        const Spacer(),
        Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFFFFFFFF),
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: QrImageView(
                data: text,
                size: 208,
                padding: EdgeInsets.zero,
              ),
            ),
          ),
        ),
        Text.rich(
          TextSpan(
            children: [
              if (invitation.pin.isNotEmpty) ...[
                const TextSpan(text: "No camera? Enter "),
                TextSpan(
                  text: invitation.pin.split("").join(" "),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                    color: colors.onSurface,
                  ),
                ),
                const TextSpan(text: "\n"),
              ],
              TextSpan(
                text:
                    "Works until "
                    "${TimeOfDay.fromDateTime(until).format(context)}",
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: muted,
        ),
        Center(
          child: TextButton.icon(
            onPressed: () {
              inviteCopied(Caffeine.of(context), text);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Copied. The clipboard clears in ten minutes."),
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined, size: 18),
            label: const Text("Copy invite"),
          ),
        ),
        const Spacer(),
      ],
    );
  }
}
