import 'package:flutter/widgets.dart';

import '../data/asset_store.dart';

/// Hands the register down the widget tree and rebuilds the screens above it
/// when it changes.
///
/// One small [InheritedNotifier] instead of a state-management package: the app
/// has exactly one piece of shared state.
class AssetScope extends InheritedNotifier<AssetStore> {
  const AssetScope({
    required AssetStore super.notifier,
    required super.child,
    super.key,
  });

  static AssetStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<AssetScope>()
        ?.notifier;
    assert(store != null, 'No AssetScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static AssetStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<AssetScope>();
    assert(scope?.notifier != null, 'No AssetScope above this widget');
    return scope!.notifier!;
  }
}
