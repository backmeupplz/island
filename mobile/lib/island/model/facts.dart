import "package:island/island/model/heard.dart";
import "package:island/island/model/ladder.dart";
import "package:island/island/model/status.dart";

extension LinkFacts on FellowStatus {
  List<String> get facts => switch (this) {
    FellowStatus(direct: true, :final endpoint) => [
      "Direct",
      ?endpoint?.shown,
      heard.answer,
    ],
    FellowStatus(online: false) => ["Offline", "not seen by home lately"],
    FellowStatus(paired: false) => ["Via home", "no pair key yet"],
    FellowStatus(:final String endpoint) => [
      "Via home",
      "direct to ${endpoint.shown} not answering",
    ],
    _ => ["Via home", "no address outside home"],
  };
}

extension EndpointShown on String {
  String get shown => lan ? "$this (local)" : this;
}

extension HeardAnswer on int {
  String get answer => ago ?? "no answer yet";
}
