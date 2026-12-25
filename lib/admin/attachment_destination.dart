import 'dart:typed_data';

/// A null writer means build a ZIP instead of writing to the device directly.
abstract class AttachmentFolder {
  String get name;
  Future<bool> exists(String path);
  Future<bool> writeIfAbsent(String path, Uint8List bytes);
}

class ExportDestination {
  const ExportDestination.zip([this.comparisonName, this.existing = const {}])
      : folder = null;
  const ExportDestination.directory(this.folder)
      : comparisonName = null,
        existing = const {};

  final AttachmentFolder? folder;
  final String? comparisonName;
  final Set<String> existing;

  Future<bool> exists(String path) async => folder != null
      ? await folder!.exists(path)
      : existing.contains(path.toLowerCase());
}
