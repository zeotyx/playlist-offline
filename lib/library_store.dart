import 'dart:convert';
import 'dart:io';

abstract interface class LibraryFileSystem {
  Future<bool> exists(File file);
  Future<String> read(File file);
  Future<void> write(File file, String contents);
  Future<void> copy(File source, File destination);
  Future<void> rename(File source, File destination);
  Future<void> delete(File file);
}

class IoLibraryFileSystem implements LibraryFileSystem {
  const IoLibraryFileSystem();
  @override
  Future<bool> exists(File file) => file.exists();
  @override
  Future<String> read(File file) => file.readAsString();
  @override
  Future<void> write(File file, String contents) async =>
      file.writeAsString(contents, flush: true);
  @override
  Future<void> copy(File source, File destination) async =>
      source.copy(destination.path);
  @override
  Future<void> rename(File source, File destination) async =>
      source.rename(destination.path);
  @override
  Future<void> delete(File file) async {
    if (await file.exists()) await file.delete();
  }
}

/// Raised when neither library copy can be parsed. The original files are kept.
class LibraryRecoveryException implements Exception {
  const LibraryRecoveryException(this.message);
  final String message;
  @override
  String toString() => message;
}

class LibraryStore {
  LibraryStore(
    this.index, {
    LibraryFileSystem fileSystem = const IoLibraryFileSystem(),
  }) : fileSystem = fileSystem;

  final File index;
  final LibraryFileSystem fileSystem;
  File get backup => File('${index.path}.bak');
  File get temporary => File('${index.path}.tmp');
  File get backupTemporary => File('${index.path}.bak.tmp');

  /// Returns null only when neither index exists (a genuinely new library).
  /// If the primary is damaged, a valid backup is used without changing files.
  Future<Map<String, dynamic>?> read() async {
    final hasIndex = await fileSystem.exists(index);
    final hasBackup = await fileSystem.exists(backup);
    if (!hasIndex && !hasBackup) return null;
    if (hasIndex) {
      try {
        return await _readMap(index);
      } on Object {
        // Try the backup, retaining both source files untouched.
      }
    }
    if (hasBackup) {
      try {
        return await _readMap(backup);
      } on Object {
        throw const LibraryRecoveryException(
          'Velocear could not read the library or its recovery copy. Both files were kept for recovery.',
        );
      }
    }
    throw const LibraryRecoveryException(
      'Velocear could not read the saved library. The damaged file was kept for recovery.',
    );
  }

  /// Synchronous startup read keeps the first rendered library and playback
  /// catalog consistent. All index mutations remain asynchronous and injectable.
  Map<String, dynamic>? readSync() {
    final hasIndex = index.existsSync();
    final hasBackup = backup.existsSync();
    if (!hasIndex && !hasBackup) return null;
    if (hasIndex) {
      try {
        return _decodeMap(index.readAsStringSync());
      } on Object {
        // Fall back to the recovery copy without modifying either source.
      }
    }
    if (hasBackup) {
      try {
        return _decodeMap(backup.readAsStringSync());
      } on Object {
        throw const LibraryRecoveryException(
          'Velocear could not read the library or its recovery copy. Both files were kept for recovery.',
        );
      }
    }
    throw const LibraryRecoveryException(
      'Velocear could not read the saved library. The damaged file was kept for recovery.',
    );
  }

  Future<Map<String, dynamic>> _readMap(File file) async {
    return _decodeMap(await fileSystem.read(file));
  }

  Map<String, dynamic> _decodeMap(String contents) {
    final decoded = jsonDecode(contents);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Library index is not a JSON object.');
    }
    return decoded;
  }

  Future<void> write(Map<String, Object?> value) async {
    final encoded = jsonEncode(value);
    final hasIndex = await fileSystem.exists(index);
    final hasBackup = await fileSystem.exists(backup);
    final indexIsValid = hasIndex && await _validMap(index);
    final backupIsValid = hasBackup && await _validMap(backup);
    if (hasIndex && hasBackup && !indexIsValid && !backupIsValid) {
      throw const LibraryRecoveryException(
        'Velocear could not save because both saved library copies are damaged. Both files were kept unchanged.',
      );
    }
    if (hasIndex && !indexIsValid && !backupIsValid) {
      throw const LibraryRecoveryException(
        'Velocear could not save because the saved library has no valid recovery copy.',
      );
    }
    if (!hasIndex && hasBackup && !backupIsValid) {
      throw const LibraryRecoveryException(
        'Velocear could not save because the saved library recovery copy is damaged.',
      );
    }

    try {
      await fileSystem.write(temporary, encoded);
      await _readMap(temporary); // Verify the fully written staging file.

      if (hasIndex && indexIsValid) {
        // The current index stays in place until a verified backup is ready.
        await fileSystem.copy(index, backupTemporary);
        await _readMap(backupTemporary);
        await _promoteBackupKeepingPrimary();
      } else if (hasIndex && !backupIsValid) {
        throw const LibraryRecoveryException(
          'Velocear could not save because the saved library has no valid recovery copy.',
        );
      } else if (hasBackup) {
        // Never replace the only recovery copy with the new index.
        await _readMap(backup);
      }

      try {
        await fileSystem.rename(temporary, index);
      } on Object {
        // Some platforms reject rename over an existing destination. Deleting
        // the old primary is safe only after a validated backup is in place.
        if (await fileSystem.exists(index)) {
          if (!await _validMap(backup)) rethrow;
          await fileSystem.delete(index);
          // If this rename fails, the validated backup remains the startup copy.
          await fileSystem.rename(temporary, index);
        } else {
          rethrow;
        }
      }
    } finally {
      await _deleteBestEffort(temporary);
      await _deleteBestEffort(backupTemporary);
    }
  }

  Future<void> _promoteBackupKeepingPrimary() async {
    try {
      await fileSystem.rename(backupTemporary, backup);
    } on Object {
      // Rename-over-existing is not portable. The primary is still intact.
      await fileSystem.delete(backup);
      await fileSystem.rename(backupTemporary, backup);
    }
    if (!await _validMap(backup)) {
      throw const LibraryRecoveryException(
        'Velocear could not verify the library recovery copy. The current library was left unchanged.',
      );
    }
  }

  Future<void> recover() async {
    final restored = await read();
    if (restored == null) {
      throw const LibraryRecoveryException(
        'There is no saved library to recover.',
      );
    }
    if (await _validMap(index)) return;
    // Keep the backup untouched. Replace the damaged/missing primary only
    // after the restored contents have been written and validated in staging.
    final content = jsonEncode(restored);
    await fileSystem.write(temporary, content);
    await _readMap(temporary);
    try {
      if (await fileSystem.exists(index)) await fileSystem.delete(index);
      await fileSystem.rename(temporary, index);
    } finally {
      await _deleteBestEffort(temporary);
    }
  }

  Future<bool> _validMap(File file) async {
    try {
      await _readMap(file);
      return true;
    } on Object {
      return false;
    }
  }

  Future<void> _deleteBestEffort(File file) async {
    try {
      await fileSystem.delete(file);
    } on Object {
      // Staging files are never considered authoritative; later operations
      // may safely overwrite them. Cleanup failure must not mask write result.
    }
  }
}
