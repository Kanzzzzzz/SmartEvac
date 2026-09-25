/// Where the resident is in the "get me to safety" flow. The route card on the
/// map shows a different message and actions for each.
enum RoutePhase {
  /// No route yet.
  idle,

  /// Looking for the user's position before planning.
  locating,

  /// A route is drawn and being followed.
  active,

  /// The resident reached the destination.
  arrived,

  /// A destination is chosen but no open road leads to it.
  noRoute,
}
