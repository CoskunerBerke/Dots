import 'package:flutter/foundation.dart';

import 'sqlite_storage_service.dart';
import 'storage_service.dart';

/// Returns the platform-appropriate persistent [StorageService]:
/// - iOS, Android, and desktop (`!kIsWeb`): ACID SQLite (`nokto.db`) via
///   [SqliteStorageService] with automatic one-time v1 migration.
/// - Web (`kIsWeb`): [SharedPreferencesStorageService].
StorageService createDefaultStorageService() {
  if (kIsWeb) {
    return SharedPreferencesStorageService();
  }
  return SqliteStorageService();
}
