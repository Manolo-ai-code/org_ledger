import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/supabase_config.dart';

/// OrgLedger entry point.
///
/// Local SQLite remains the offline-first data store. When Supabase is
/// configured, the client is initialized at startup so shared-data features can
/// use it (auth/sync/storage). Full multi-device sharing still requires
/// repository/RLS migration to use Supabase as the shared source of truth.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!kIsWeb &&
      (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  if (SupabaseConfig.isConfigured) {
    try {
      await Supabase.initialize(
        url: SupabaseConfig.url,
        anonKey: SupabaseConfig.anonKey,
      );
      debugPrint('Supabase initialized for ${SupabaseConfig.url}');
    } catch (e, st) {
      debugPrint('Supabase initialization failed: $e');
      debugPrintStack(stackTrace: st);
      // Offline/local mode still works; shared sync features will be unavailable
      // until configuration/network is fixed.
    }
  } else {
    debugPrint('Supabase not configured; running local-only mode.');
  }

  runApp(OrgLedgerApp(dependencies: AppDependencies.production()));
}
