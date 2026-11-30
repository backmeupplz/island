import "package:freezed_annotation/freezed_annotation.dart";

part "served.freezed.dart";

@freezed
abstract class Served with _$Served {
  const factory Served({
    required String address,
    required String name,
    required String url,
  }) = _Served;

  const Served._();

  static Served? fromMessage(Object? message) => switch (message) {
    {
      "address": final String address,
      "name": final String name,
      "url": final String url,
    } =>
      Served(address: address, name: name, url: url),
    _ => null,
  };

  Map<String, Object?> get message => {
    "address": address,
    "name": name,
    "url": url,
  };
}
