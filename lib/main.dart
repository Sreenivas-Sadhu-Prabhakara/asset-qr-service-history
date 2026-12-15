import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/asset_repository.dart';
import 'data/asset_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the device will not give the app its own storage, the app still opens
  // and still reads back whatever is in memory - it just cannot keep anything,
  // and the home screen says so rather than refusing to start.
  AssetRepository repository;
  try {
    repository = AssetRepository(await SharedPreferences.getInstance());
  } on Exception {
    repository = AssetRepository.unavailable();
  }

  runApp(AssetQrApp(store: AssetStore(repository)));
}

class AssetQrApp extends StatefulWidget {
  const AssetQrApp({required this.store, super.key});

  final AssetStore store;

  @override
  State<AssetQrApp> createState() => _AssetQrAppState();
}

class _AssetQrAppState extends State<AssetQrApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AssetScope(
    notifier: widget.store,
    child: MaterialApp(
      title: 'Asset QR Service History',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const HomeScreen(),
    ),
  );
}
