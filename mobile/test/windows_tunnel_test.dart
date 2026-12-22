import "dart:convert";

import "package:flutter/services.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island_tunnel/island_tunnel.dart";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const helper = MethodChannel("island/helper");
  const following = EventChannel("island/helper/following");
  const windows = IslandTunnelWindows();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Uint8List json(Object? message) => utf8.encode(jsonEncode(message));

  tearDown(() {
    messenger
      ..setMockMethodCallHandler(helper, null)
      ..setMockStreamHandler(following, null);
  });

  test("a call goes through the plugin as the helper's JSON", () async {
    final asked = <Object?>[];
    messenger.setMockMethodCallHandler(helper, (call) async {
      asked.add(jsonDecode(utf8.decode(call.arguments as Uint8List)));
      return json({"reply": "applied", "started": false});
    });
    expect(
      await windows.applyChosen("[Interface]", edge: "10.20.0.3"),
      isFalse,
    );
    expect(asked, [
      {"call": "apply", "config": "[Interface]", "edge": "10.20.0.3"},
    ]);
  });

  test("the helper's refusal keeps its code", () async {
    messenger.setMockMethodCallHandler(
      helper,
      (_) async => json({
        "reply": "error",
        "code": "cancelled",
        "message": "the owner did not confirm",
      }),
    );
    await expectLater(
      windows.lockSign(Uint8List(1), "Admit laptop"),
      throwsA(
        isA<PlatformException>()
            .having((error) => error.code, "code", "cancelled")
            .having(
              (error) => error.message,
              "message",
              "the owner did not confirm",
            ),
      ),
    );
  });

  test("a missing helper says how to install it", () async {
    messenger.setMockMethodCallHandler(
      helper,
      (_) async =>
          throw PlatformException(code: "nohelper", message: "error 2"),
    );
    expect(await windows.wanted(), isTrue);
    expect(await windows.pushes(), isFalse);
    expect(await windows.lastError(), contains("island-helper.exe install"));
  });

  test("the helper's events arrive after watching", () async {
    messenger.setMockStreamHandler(
      following,
      MockStreamHandler.inline(
        onListen: (request, events) {
          expect(jsonDecode(utf8.decode(request! as Uint8List)), {
            "call": "watch",
          });
          events
            ..success(json({"reply": "watching"}))
            ..success(json({"event": "state", "state": "connected"}))
            ..success(
              json({"event": "link", "key": "home=", "handshake": 1796733575}),
            )
            ..endOfStream();
        },
      ),
    );
    expect(await windows.events().toList(), [
      const TunnelStateChanged(TunnelState.connected),
      const LinkChanged("home=", 1796733575000),
    ]);
  });

  test("cancelling with nothing said ends the watch at once", () async {
    var cancelled = false;
    messenger.setMockStreamHandler(
      following,
      MockStreamHandler.inline(
        onListen: (_, events) => events.success(json({"reply": "watching"})),
        onCancel: (_) => cancelled = true,
      ),
    );
    final subscription = windows.events().listen(null);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await subscription.cancel().timeout(const Duration(seconds: 5));
    await Future<void>.delayed(Duration.zero);
    expect(cancelled, isTrue);
  });
}
