import "package:caffeine/caffeine.dart";
import "package:flutter/widgets.dart";

final nameField = Store<TextEditingController>.accum((ctx) {
  final controller = TextEditingController();
  ctx.on(ctx.dispose, (_) async* {
    controller.dispose();
  });
  return controller;
}, debugLabel: "nameField");

const digitsToggled = Event<void>(debugLabel: "digitsToggled");

final digitsShown = Store<bool>.accum((ctx) {
  ctx.on(digitsToggled, (_) async* {
    yield !ctx.current;
  });
  return false;
}, debugLabel: "digitsShown");

final pinField = Store<TextEditingController>.accum((ctx) {
  final controller = TextEditingController();
  ctx.on(ctx.dispose, (_) async* {
    controller.dispose();
  });
  return controller;
}, debugLabel: "pinField");
