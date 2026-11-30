import "package:flutter/services.dart";
import "package:island/app/theme.dart";
import "package:island/island/model/served.dart";
import "package:material_ui/material_ui.dart";
import "package:url_launcher/url_launcher.dart";

class IslandRow extends StatelessWidget {
  const IslandRow({
    required this.name,
    required this.address,
    required this.state,
    this.codes = const {},
    this.services = const [],
    super.key,
  });

  final String name;
  final String address;
  final List<String> state;
  final Set<String> codes;
  final List<Served> services;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: colors.onSurfaceVariant,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(name, style: const TextStyle(fontSize: 16)),
                  SelectableText.rich(
                    TextSpan(
                      children: [
                        for (final (at, part) in state.indexed) ...[
                          if (at > 0) const TextSpan(text: " · "),
                          TextSpan(
                            text: part,
                            style: codes.contains(part) ? monospace : null,
                          ),
                        ],
                      ],
                    ),
                    style: muted,
                  ),
                  if (services.isNotEmpty)
                    Wrap(
                      spacing: 12,
                      children: [
                        for (final service in services)
                          _ServiceLink(
                            service: service,
                            style: muted.copyWith(color: colors.primary),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SelectableText(
                address,
                style: monospace.copyWith(
                  fontSize: 14,
                  color: colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceLink extends StatelessWidget {
  const _ServiceLink({required this.service, required this.style});

  final Served service;
  final TextStyle style;

  Future<void> _open() async {
    if (Uri.tryParse(service.url) case final Uri url) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: service.url));
    messenger.showSnackBar(const SnackBar(content: Text("Copied.")));
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: _open,
      onLongPress: () => _copy(context),
      child: Text(service.name, style: style),
    ),
  );
}
