import "dart:async";

import "package:flutter/services.dart";
import "package:flutter/widgets.dart";

final class IslandScanner extends StatefulWidget {
  const IslandScanner({super.key, required this.onDetect});

  final void Function(String code) onDetect;

  @override
  State<IslandScanner> createState() => _IslandScannerState();
}

final class _IslandScannerState extends State<IslandScanner> {
  static const _methods = MethodChannel("island/scanner");
  static const _events = EventChannel("island/scanner/events");

  StreamSubscription<Object?>? _listening;
  int? _texture;
  double _aspect = 4 / 3;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _listening = _events.receiveBroadcastStream().listen(_heard);
    unawaited(_start());
  }

  void _heard(Object? event) {
    if (event is! Map) {
      return;
    }
    if (event["code"] case final String code) {
      widget.onDetect(code);
    } else if ((event["width"], event["height"])
        case (final int width, final int height)
        when height > 0 && (width / height - _aspect).abs() > 0.001) {
      setState(() => _aspect = width / height);
    }
  }

  Future<void> _start() async {
    try {
      final started = await _methods.invokeMapMethod<String, Object>("start");
      if (mounted) {
        setState(() => _texture = started?["texture"] as int?);
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _problem = error.message ?? error.code);
      }
    }
  }

  @override
  void dispose() {
    unawaited(_listening?.cancel());
    unawaited(_methods.invokeMethod<void>("stop"));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => switch ((_problem, _texture)) {
    (final String problem, _) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          "No camera could be opened: $problem",
          textAlign: TextAlign.center,
        ),
      ),
    ),
    (null, final int texture) => Center(
      child: AspectRatio(
        aspectRatio: _aspect,
        child: Texture(textureId: texture),
      ),
    ),
    (null, null) => const SizedBox.expand(),
  };
}
