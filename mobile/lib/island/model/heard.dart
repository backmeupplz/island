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

  String get since {
    final at = DateTime.fromMillisecondsSinceEpoch(this);
    final now = DateTime.now();
    String two(int number) => number.toString().padLeft(2, "0");
    final clock = "${two(at.hour)}:${two(at.minute)}";
    return at.year == now.year && at.month == now.month && at.day == now.day
        ? clock
        : "${at.day} ${_months[at.month - 1]}, $clock";
  }

  static const _months = [
    "Jan",
    "Feb",
    "Mar",
    "Apr",
    "May",
    "Jun",
    "Jul",
    "Aug",
    "Sep",
    "Oct",
    "Nov",
    "Dec",
  ];

  bool get fresh =>
      this > 0 &&
      DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(this)) <
          const Duration(minutes: 3);
}
