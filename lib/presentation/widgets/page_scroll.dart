import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// Widest a content column gets, so text lines stay readable on tablets.
const double kMaxContentWidth = 640;

/// A scrolling page body used by every tab: safe-area aware, standard gutters,
/// centered with a maximum width and optional pull-to-refresh.
class PageScroll extends StatelessWidget {
  const PageScroll({
    super.key,
    required this.children,
    this.onRefresh,
    this.padding,
  });

  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final list = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding ??
          const EdgeInsets.fromLTRB(
              Space.gutter, Space.lg, Space.gutter, Space.xxl),
      children: children,
    );

    return SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: kMaxContentWidth),
          child: onRefresh == null
              ? list
              : RefreshIndicator(onRefresh: onRefresh!, child: list),
        ),
      ),
    );
  }
}

/// The big title at the top of a tab, announced to screen readers as a
/// heading.
class ScreenTitle extends StatelessWidget {
  const ScreenTitle({super.key, required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.headlineMedium),
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Text(
              subtitle!,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}
