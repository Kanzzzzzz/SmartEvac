import 'package:flutter/material.dart';

/// The asset path a photo of [centerName] would live at.
///
/// "Janiuay Plaza Dome" becomes `assets/images/centers/janiuay-plaza-dome.jpg`.
/// See `assets/images/centers/README.md`.
String centerPhotoAsset(String centerName) {
  final slug = centerName
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return 'assets/images/centers/$slug.jpg';
}

/// A photo of an evacuation center, or a generated placeholder when there is
/// no photo for it yet.
///
/// No stock images are bundled, so nothing here assumes a licence you do not
/// have. Drop a correctly named JPEG into `assets/images/centers/` and it
/// appears; until then every card still looks finished.
///
/// The image is decoded at display size rather than full resolution, which
/// matters on the low-end phones and weak connections this app targets.
class CenterPhoto extends StatelessWidget {
  const CenterPhoto({
    super.key,
    required this.centerName,
    required this.width,
    required this.height,
  });

  final String centerName;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return SizedBox(
      width: width,
      height: height,
      child: ExcludeSemantics(
        child: Image.asset(
          centerPhotoAsset(centerName),
          width: width,
          height: height,
          fit: BoxFit.cover,
          cacheWidth: (width * ratio).round(),
          // No photo for this center yet: draw something calm instead.
          errorBuilder: (context, _, _) =>
              _Placeholder(centerName: centerName),
        ),
      ),
    );
  }
}

/// A soft two-tone wash with a shelter icon. Derived from the name so each
/// center looks consistent between visits, but never alarming: the hazard
/// colours are reserved for real warnings.
class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.centerName});

  final String centerName;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A stable pick per name, so a given center always gets the same wash.
    final tint = centerName.hashCode.abs() % 3;
    final base = switch (tint) {
      0 => scheme.primaryContainer,
      1 => scheme.secondaryContainer,
      _ => scheme.tertiaryContainer,
    };
    final on = switch (tint) {
      0 => scheme.onPrimaryContainer,
      1 => scheme.onSecondaryContainer,
      _ => scheme.onTertiaryContainer,
    };

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [base, Color.lerp(base, on, 0.18)!],
        ),
      ),
      child: Center(
        child: Icon(Icons.night_shelter_rounded,
            size: 34, color: on.withValues(alpha: 0.55)),
      ),
    );
  }
}
