/// Human-friendly distance: "850 m" under a kilometer, otherwise "1.2 km".
/// Meters are rounded to the nearest 10 so the number does not look more exact
/// than a phone's GPS is.
String formatDistance(double meters) {
  if (meters < 1000) {
    final rounded = (meters / 10).round() * 10;
    return '${rounded < 10 ? 10 : rounded} m';
  }
  return '${(meters / 1000).toStringAsFixed(1)} km';
}

/// "1 min", "12 min", "1 h 5 min".
String formatMinutes(int minutes) {
  if (minutes < 60) return '$minutes min';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h h' : '$h h $m min';
}

/// When something happened, in words: "Just now", "5 min ago", "Today 3:42 PM",
/// "Yesterday 9:05 AM" or "Sep 20, 3:42 PM". [now] is only for tests.
String formatWhen(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final diff = current.difference(time);
  if (!diff.isNegative && diff.inMinutes < 1) return 'Just now';
  if (!diff.isNegative && diff.inMinutes < 60) return '${diff.inMinutes} min ago';

  final hour12 = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final minute = time.minute.toString().padLeft(2, '0');
  final clock = '$hour12:$minute ${time.hour < 12 ? 'AM' : 'PM'}';

  final today = DateTime(current.year, current.month, current.day);
  final day = DateTime(time.year, time.month, time.day);
  final daysAgo = today.difference(day).inDays;
  if (daysAgo == 0) return 'Today $clock';
  if (daysAgo == 1) return 'Yesterday $clock';

  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[time.month - 1]} ${time.day}, $clock';
}

/// Minutes needed to cover [meters] at [metersPerMinute], rounded up and never
/// below one minute.
int etaMinutes(double meters, double metersPerMinute) {
  if (meters <= 0) return 0;
  final m = (meters / metersPerMinute).ceil();
  return m < 1 ? 1 : m;
}
