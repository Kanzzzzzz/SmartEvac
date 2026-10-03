import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../data/models/evacuation_center.dart';
import '../../../data/models/incident_marker.dart';
import '../../format.dart';
import '../../theme/status_colors.dart';
import '../../theme/tokens.dart';
import '../../widgets/status_chip.dart';

/// Marker size that every map marker occupies (also its touch target).
const double kMarkerSize = 48;

/// The resident's position. With a heading it becomes an arrow, otherwise a dot.
class UserMarker extends StatelessWidget {
  const UserMarker({super.key, this.headingDegrees, this.isChosenPoint = false});

  final double? headingDegrees;

  /// True when the position was picked on the map rather than read from GPS.
  final bool isChosenPoint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget symbol;
    if (isChosenPoint) {
      symbol = Icon(Icons.person_pin_circle_rounded,
          size: 34, color: scheme.primary);
    } else if (headingDegrees != null) {
      symbol = Transform.rotate(
        angle: headingDegrees! * math.pi / 180,
        child: Icon(Icons.navigation_rounded, size: 26, color: scheme.primary),
      );
    } else {
      symbol = DecoratedBox(
        decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
        child: const SizedBox(width: 14, height: 14),
      );
    }

    return Semantics(
      label: isChosenPoint ? 'Your chosen starting point' : 'Your location',
      child: Center(
        child: Container(
          width: 36,
          height: 36,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: scheme.primary, width: 2),
            boxShadow: const [
              BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1)),
            ],
          ),
          child: symbol,
        ),
      ),
    );
  }
}

/// An evacuation center on the map, colored and iconed by whether it can take
/// people. Names appear under the pin once zoomed in far enough.
class CenterMarker extends StatelessWidget {
  const CenterMarker({
    super.key,
    required this.center,
    required this.onTap,
    this.showLabel = false,
    this.isSelected = false,
  });

  final EvacuationCenter center;
  final VoidCallback onTap;
  final bool showLabel;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tone = toneForCenter(center);
    final colors = StatusColors.of(context).tone(tone);
    final status = labelForCenter(center);

    return Semantics(
      button: true,
      label: '${center.centerName}, $status',
      hint: 'Shows details and route',
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: kMarkerSize,
        height: kMarkerSize,
        child: OverflowBox(
          maxWidth: 176,
          // The label hangs below the pin and grows with the text size.
          maxHeight: double.infinity,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: SizedBox(
                  width: kMarkerSize,
                  height: kMarkerSize,
                  child: Center(
                    child: Container(
                      width: isSelected ? 46 : 40,
                      height: isSelected ? 46 : 40,
                      decoration: BoxDecoration(
                        color: colors.background,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colors.foreground,
                          width: isSelected ? 4 : 2.5,
                        ),
                        boxShadow: const [
                          BoxShadow(
                              color: Color(0x40000000),
                              blurRadius: 4,
                              offset: Offset(0, 1)),
                        ],
                      ),
                      child: Icon(
                        tone == StatusTone.open
                            ? Icons.night_shelter_rounded
                            : tone.icon,
                        size: 22,
                        color: colors.foreground,
                      ),
                    ),
                  ),
                ),
              ),
              if (showLabel || isSelected)
                Container(
                  constraints: const BoxConstraints(maxWidth: 160),
                  padding: const EdgeInsets.symmetric(
                      horizontal: Space.sm, vertical: Space.xs),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface.withValues(alpha: 0.94),
                    borderRadius: Radii.smAll,
                  ),
                  child: Text(
                    center.centerName,
                    style: theme.textTheme.labelSmall,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sits on a road the MDRRMO has closed, so the red line on the map has a
/// name and a reason. The road's name and status hang below once zoomed in.
class RoadClosureMarker extends StatelessWidget {
  const RoadClosureMarker({
    super.key,
    required this.roadName,
    required this.tone,
    required this.statusLabel,
    required this.onTap,
    this.showLabel = false,
  });

  final String roadName;
  final StatusTone tone;
  final String statusLabel;
  final VoidCallback onTap;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = StatusColors.of(context).tone(tone);

    return Semantics(
      button: true,
      label: '$roadName, $statusLabel',
      hint: 'Closed by the MDRRMO. Routes avoid it.',
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: kMarkerSize,
        height: kMarkerSize,
        child: OverflowBox(
          maxWidth: 176,
          maxHeight: double.infinity,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: kMarkerSize,
                height: kMarkerSize,
                child: Center(
                  child: Material(
                    color: colors.background,
                    shape: CircleBorder(
                      side: BorderSide(color: colors.foreground, width: 2.5),
                    ),
                    elevation: 2,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onTap,
                      child: SizedBox(
                        width: 34,
                        height: 34,
                        child: Icon(tone.icon,
                            size: 20, color: colors.foreground),
                      ),
                    ),
                  ),
                ),
              ),
              if (showLabel)
                Container(
                  constraints: const BoxConstraints(maxWidth: 160),
                  padding: const EdgeInsets.symmetric(
                      horizontal: Space.sm, vertical: Space.xs),
                  decoration: BoxDecoration(
                    color: colors.background,
                    borderRadius: Radii.smAll,
                    border: Border.all(color: colors.foreground),
                  ),
                  child: Text(
                    '$roadName · $statusLabel',
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: colors.foreground),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Flag for a destination the resident picked by pressing and holding the map.
class DestinationMarker extends StatelessWidget {
  const DestinationMarker({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Destination',
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Icon(Icons.place_rounded, size: 46, color: Colors.white),
          Icon(Icons.place_rounded, size: 40, color: scheme.tertiary),
        ],
      ),
    );
  }
}

/// The words on a fire marker, also its screen-reader label.
String fireLabel(IncidentMarker incident) =>
    'Fire reported at ${formatReportTime(incident.createdAt)}';

/// A fire the MDRRMO has reported. Display only: it changes no route. A flame
/// icon and the always-visible words "Fire reported at 3:42 PM" carry the
/// meaning, so it never relies on color alone.
class FireMarker extends StatelessWidget {
  const FireMarker({super.key, required this.incident, required this.onTap});

  final IncidentMarker incident;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = StatusColors.of(context).tone(StatusTone.critical);
    final label = fireLabel(incident);

    return Semantics(
      button: true,
      label: label,
      hint: 'Shows details',
      excludeSemantics: true,
      onTap: onTap,
      child: SizedBox(
        width: kMarkerSize,
        height: kMarkerSize,
        child: OverflowBox(
          maxWidth: 176,
          maxHeight: double.infinity,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: kMarkerSize,
                height: kMarkerSize,
                child: Center(
                  child: Material(
                    color: colors.background,
                    shape: CircleBorder(
                      side: BorderSide(color: colors.foreground, width: 2.5),
                    ),
                    elevation: 2,
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: onTap,
                      child: SizedBox(
                        width: 38,
                        height: 38,
                        child: Icon(Icons.local_fire_department_rounded,
                            size: 24, color: colors.foreground),
                      ),
                    ),
                  ),
                ),
              ),
              Container(
                constraints: const BoxConstraints(maxWidth: 160),
                padding: const EdgeInsets.symmetric(
                    horizontal: Space.sm, vertical: Space.xs),
                decoration: BoxDecoration(
                  color: colors.background,
                  borderRadius: Radii.smAll,
                  border: Border.all(color: colors.foreground),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: colors.foreground),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
