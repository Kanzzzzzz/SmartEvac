import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/models/family_plan.dart';

/// The steps that make up a resident's readiness, in the order to suggest them.
enum ReadinessStep { goBag, familyPlan, hazardGuide, nearestCenter }

/// What the resident has done to get ready: the go-bag checklist, the family
/// plan and which guides and centers they have looked at. Saved on this phone.
class PreparednessProvider extends ChangeNotifier {
  PreparednessProvider({SharedPreferences? prefs}) : _prefs = prefs {
    if (prefs != null) _readFrom(prefs);
  }

  static Future<PreparednessProvider> load() async {
    try {
      return PreparednessProvider(prefs: await SharedPreferences.getInstance());
    } catch (_) {
      return PreparednessProvider();
    }
  }

  static const _kPacked = 'prep_packed_items';
  static const _kPlan = 'prep_family_plan';
  static const _kGuidesRead = 'prep_guides_read';
  static const _kCentersViewed = 'prep_centers_viewed';

  final SharedPreferences? _prefs;

  Set<String> _packed = {};
  Set<String> _guidesRead = {};
  bool _centersViewed = false;
  FamilyPlan _plan = const FamilyPlan();

  FamilyPlan get plan => _plan;
  bool get centersViewed => _centersViewed;
  bool get hasReadAGuide => _guidesRead.isNotEmpty;

  void _readFrom(SharedPreferences prefs) {
    _packed = (prefs.getStringList(_kPacked) ?? const []).toSet();
    _guidesRead = (prefs.getStringList(_kGuidesRead) ?? const []).toSet();
    _centersViewed = prefs.getBool(_kCentersViewed) ?? false;
    _plan = FamilyPlan.decode(prefs.getString(_kPlan));
  }

  // ── Go-bag ──────────────────────────────────────────────────────────────

  bool isPacked(String itemId) => _packed.contains(itemId);

  /// How many of [validIds] are packed. Items that were saved but no longer
  /// exist in the checklist are ignored.
  int packedCount(Iterable<String> validIds) =>
      validIds.where(_packed.contains).length;

  void setPacked(String itemId, bool packed) {
    final changed = packed ? _packed.add(itemId) : _packed.remove(itemId);
    if (!changed) return;
    _prefs?.setStringList(_kPacked, _packed.toList());
    notifyListeners();
  }

  void resetGoBag() {
    if (_packed.isEmpty) return;
    _packed = {};
    _prefs?.setStringList(_kPacked, const []);
    notifyListeners();
  }

  // ── Family plan ─────────────────────────────────────────────────────────

  void savePlan(FamilyPlan plan) {
    _plan = plan;
    _prefs?.setString(_kPlan, plan.encode());
    notifyListeners();
  }

  // ── Reading and exploring ───────────────────────────────────────────────

  void markGuideRead(String hazardId) {
    if (!_guidesRead.add(hazardId)) return;
    _prefs?.setStringList(_kGuidesRead, _guidesRead.toList());
    notifyListeners();
  }

  void markCentersViewed() {
    if (_centersViewed) return;
    _centersViewed = true;
    _prefs?.setBool(_kCentersViewed, true);
    notifyListeners();
  }

  // ── Readiness ───────────────────────────────────────────────────────────

  /// 0.0 to 1.0: the average of four steps, where the go-bag counts by how much
  /// of it is packed and the others are done or not done.
  double readiness(Iterable<String> goBagIds) {
    final ids = goBagIds.toList();
    final bag = ids.isEmpty ? 0.0 : packedCount(ids) / ids.length;
    return (bag +
            (_plan.isComplete ? 1 : 0) +
            (hasReadAGuide ? 1 : 0) +
            (_centersViewed ? 1 : 0)) /
        4;
  }

  /// The first step that is not done yet, or null when everything is.
  ReadinessStep? nextStep(Iterable<String> goBagIds) {
    final ids = goBagIds.toList();
    if (ids.isNotEmpty && packedCount(ids) < ids.length) {
      return ReadinessStep.goBag;
    }
    if (!_plan.isComplete) return ReadinessStep.familyPlan;
    if (!hasReadAGuide) return ReadinessStep.hazardGuide;
    if (!_centersViewed) return ReadinessStep.nearestCenter;
    return null;
  }
}
