import "package:flutter_test/flutter_test.dart";
import "package:island/ssh/model/ssh_layout.dart";

void main() {
  const layout = SshLayout("/Users/owner");

  test("a sandboxed app finds the owner's own home", () {
    expect(
      SshLayout.of(
        "/Users/owner/Library/Containers/org.purplenoodlesoop.island/Data",
      ).directory,
      "/Users/owner/.ssh/island",
    );
  });

  test("the Include goes first, once", () {
    const existing = "Host server\n  User owner\n";
    final once = layout.included(existing);
    expect(once.split("\n").first, SshLayout.include);
    expect(once.endsWith(existing), isTrue);
    expect(layout.included(once), once);
  });

  test("the configuration applies to island hosts alone and ends open", () {
    final config = layout.clientConfig([
      "server",
      "server.island",
      "10.20.0.2",
    ]);
    final lines = config.trim().split("\n");
    expect(lines.first, "Match host server,server.island,10.20.0.2");
    expect(lines.last, "Match all");
    expect(layout.clientConfig([]), "");
  });
}
