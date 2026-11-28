import "package:flutter/widgets.dart";

class ScreenBody extends StatelessWidget {
  const ScreenBody({required this.children, this.spacing = 0, super.key});

  final List<Widget> children;
  final double spacing;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: spacing,
              children: children,
            ),
          ),
        ),
      ],
    ),
  );
}
