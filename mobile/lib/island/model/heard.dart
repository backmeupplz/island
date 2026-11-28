extension HeardAgo on int {
  String? get ago {
    if (this <= 0) {
      return null;
    }
    final since = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(this),
    );
    return switch (since) {
      Duration(inSeconds: < 5) => "just now",
      Duration(inSeconds: final seconds) when seconds < 60 => "$seconds s ago",
      Duration(inMinutes: final minutes) when minutes < 60 =>
        "$minutes min ago",
      Duration(inHours: final hours) when hours < 24 => "$hours h ago",
      Duration(inDays: final days) => "$days d ago",
    };
  }

  bool get fresh =>
      this > 0 &&
      DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(this)) <
          const Duration(minutes: 3);
}
