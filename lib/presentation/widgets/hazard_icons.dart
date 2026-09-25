import 'package:flutter/material.dart';

import '../../data/content/content_models.dart';

/// Icon for a hazard, from the `icon` key in the guides file.
IconData hazardIcon(String key) => switch (key) {
      'cyclone' => Icons.cyclone_rounded,
      'flood' => Icons.flood_rounded,
      'earthquake' => Icons.vibration_rounded,
      'landslide' => Icons.landslide_rounded,
      'fire' => Icons.local_fire_department_rounded,
      _ => Icons.warning_amber_rounded,
    };

/// Icon that goes with each group of advice.
IconData phaseIcon(HazardPhase phase) => switch (phase) {
      HazardPhase.before => Icons.event_available_rounded,
      HazardPhase.during => Icons.emergency_rounded,
      HazardPhase.after => Icons.healing_rounded,
      HazardPhase.dont => Icons.block_rounded,
    };
