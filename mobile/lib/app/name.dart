/// The name the app goes by, set at build time with
/// `--dart-define=ISLAND_APP_NAME=...` (the build tasks pass `ISLAND_APP_NAME`).
const appName = String.fromEnvironment("ISLAND_APP_NAME", defaultValue: "island");
