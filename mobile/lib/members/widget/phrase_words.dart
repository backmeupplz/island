import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:material_ui/material_ui.dart";

class PhraseWords extends StatelessWidget {
  const PhraseWords({required this.words, super.key});

  final IList<String> words;

  static const _columns = 3;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          spacing: 10,
          children: [
            for (var row = 0; row * _columns < words.length; row++)
              Row(
                children: [
                  for (var column = 0; column < _columns; column++)
                    Expanded(
                      child: _Word(
                        number: row * _columns + column + 1,
                        word: row * _columns + column < words.length
                            ? words[row * _columns + column]
                            : "",
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _Word extends StatelessWidget {
  const _Word({required this.number, required this.word});

  final int number;
  final String word;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: "$number. ",
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        TextSpan(text: word),
      ],
    ),
    style: const TextStyle(fontSize: 15, height: 1.3),
  );
}
