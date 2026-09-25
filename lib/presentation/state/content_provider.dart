import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/content/content_models.dart';

/// Loads the bundled safety guides and hotline numbers once. They are plain
/// assets, so this works without any connection.
class ContentProvider extends ChangeNotifier {
  ContentProvider({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle {
    _load();
  }

  static const String guidesAsset = 'assets/content/guides.json';
  static const String hotlinesAsset = 'assets/content/hotlines.json';

  final AssetBundle _bundle;

  GuidesContent? _guides;
  HotlinesContent? _hotlines;
  bool _isLoading = true;
  Object? _error;

  GuidesContent? get guides => _guides;
  HotlinesContent? get hotlines => _hotlines;
  bool get isLoading => _isLoading;
  Object? get error => _error;

  Future<void> _load() async {
    try {
      final guides = json.decode(await _bundle.loadString(guidesAsset));
      final hotlines = json.decode(await _bundle.loadString(hotlinesAsset));
      _guides = GuidesContent.fromJson(guides as Map<String, dynamic>);
      _hotlines = HotlinesContent.fromJson(hotlines as Map<String, dynamic>);
      _error = null;
    } catch (e) {
      _error = e;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Loads again after a failure.
  Future<void> retry() {
    _isLoading = true;
    _error = null;
    notifyListeners();
    return _load();
  }
}
