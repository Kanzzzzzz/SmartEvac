import 'help_request.dart';

/// Which of the states a request can show. The screen picks the icon and tone
/// from this; the words come from [helpStatusView].
enum HelpStatusKind {
  /// Still only on the phone.
  queued,

  /// The server has it, nobody there has confirmed it yet.
  sent,
  acknowledged,
  responding,
  resolved,
  cancelled,

  /// The server refused it for good.
  rejected,

  /// The resident said they are okay, but the server has not confirmed it.
  cancelling,

  /// A status this version of the app does not know.
  unknown,
}

/// The words for a request's state.
class HelpStatusView {
  const HelpStatusView({
    required this.kind,
    required this.headline,
    this.advice,
  });

  final HelpStatusKind kind;
  final String headline;

  /// A second line, when the state needs one.
  final String? advice;

  /// The headline and the advice as one sentence, for a screen reader.
  String get spoken => advice == null ? headline : '$headline. $advice';

  /// True while the server has not said the request is help-on-the-way: only
  /// [HelpStatusKind.acknowledged] and [HelpStatusKind.responding] say that.
  bool get helpIsComing =>
      kind == HelpStatusKind.acknowledged || kind == HelpStatusKind.responding;
}

/// Maps a request to what the resident reads, from what the server last said.
/// "Received" and "responding" are only ever shown when the server's status
/// says so; a request the server has not confirmed is "Queued, not sent yet".
///
/// [callNumber] is the MDRRMO number, shown as the advice for a request the
/// server has but nobody has confirmed.
HelpStatusView helpStatusView(HelpRequestRecord request, {String? callNumber}) {
  if (request.rejected) {
    return HelpStatusView(
      kind: HelpStatusKind.rejected,
      headline: 'Not sent',
      advice: request.lastError ?? 'The server refused this request.',
    );
  }
  if (request.cancelRequested && !request.isClosed) {
    return const HelpStatusView(
      kind: HelpStatusKind.cancelling,
      headline: 'Cancelling, not confirmed yet',
      advice: "We'll tell MDRRMO you are okay as soon as this phone is online.",
    );
  }
  final status = request.serverStatus;
  if (status == null) {
    return HelpStatusView(
      kind: HelpStatusKind.queued,
      headline: 'Queued, not sent yet',
      advice: 'It is saved on this phone and will be sent as soon as there '
          'is a connection. If life-threatening, call '
          '${callNumber ?? 'the MDRRMO'} now.',
    );
  }
  return switch (status) {
    HelpStatus.newRequest => HelpStatusView(
        kind: HelpStatusKind.sent,
        headline: 'Sent, not yet confirmed by MDRRMO',
        advice: 'If life-threatening, also call ${callNumber ?? 'the MDRRMO'}',
      ),
    HelpStatus.acknowledged => const HelpStatusView(
        kind: HelpStatusKind.acknowledged,
        headline: 'Received by MDRRMO',
      ),
    HelpStatus.responding => const HelpStatusView(
        kind: HelpStatusKind.responding,
        headline: 'MDRRMO is responding',
      ),
    HelpStatus.resolved => const HelpStatusView(
        kind: HelpStatusKind.resolved,
        headline: 'Resolved',
        advice: 'MDRRMO marked this request as resolved.',
      ),
    HelpStatus.cancelled => const HelpStatusView(
        kind: HelpStatusKind.cancelled,
        headline: 'Cancelled',
        advice: 'This request was withdrawn.',
      ),
    _ => HelpStatusView(
        kind: HelpStatusKind.unknown,
        headline: 'Sent, status unknown',
        advice: 'The server reports "$status", which this version of the app '
            'does not recognise.',
      ),
  };
}
