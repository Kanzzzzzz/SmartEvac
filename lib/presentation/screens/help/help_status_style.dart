import 'package:flutter/material.dart';

import '../../../data/help/help_status.dart';
import '../../theme/status_colors.dart';

/// The icon and tone of each state. Always shown with the words of
/// [helpStatusView], so color is never the only signal.
(IconData, StatusTone) helpStatusStyle(HelpStatusKind kind) => switch (kind) {
      HelpStatusKind.queued => (Icons.schedule_rounded, StatusTone.warning),
      HelpStatusKind.sent => (Icons.cloud_done_rounded, StatusTone.info),
      HelpStatusKind.acknowledged => (
          Icons.mark_email_read_rounded,
          StatusTone.open
        ),
      HelpStatusKind.responding => (
          Icons.support_agent_rounded,
          StatusTone.open
        ),
      HelpStatusKind.resolved => (Icons.task_alt_rounded, StatusTone.open),
      HelpStatusKind.cancelled => (Icons.cancel_rounded, StatusTone.closed),
      HelpStatusKind.rejected => (Icons.error_rounded, StatusTone.critical),
      HelpStatusKind.cancelling => (
          Icons.hourglass_top_rounded,
          StatusTone.warning
        ),
      HelpStatusKind.unknown => (Icons.help_rounded, StatusTone.info),
    };
