import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../file_download/file_downloader.dart';
import 'admin_service.dart';

String _safe(Object? value, String fallback) {
  var name = (value ?? '')
      .toString()
      .replaceAll(
          RegExp(r'[\x00-\x1f<>:"/\\|?*\u202a-\u202e\u2066-\u2069]'), '_')
      .trim();
  name = String.fromCharCodes(name.runes.take(64))
      .replaceAll(RegExp(r'[. ]+$'), '');
  if (name.isEmpty) return fallback;
  if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)(\.|$)', caseSensitive: false)
      .hasMatch(name)) {
    return '_$name';
  }
  return name;
}

String _month(Object? date) {
  final text = '$date';
  final iso = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])(?:-|$)').firstMatch(text);
  if (iso != null) return '${iso[2]}_${iso[1]}';
  const months = [
    'jan',
    'feb',
    'mar',
    'apr',
    'may',
    'jun',
    'jul',
    'aug',
    'sep',
    'oct',
    'nov',
    'dec'
  ];
  final label = RegExp(r'^([A-Za-z]{3})[A-Za-z]* (\d{4})$').firstMatch(text);
  if (label != null) {
    final number = months.indexOf(label[1]!.toLowerCase()) + 1;
    if (number > 0) return '${number.toString().padLeft(2, '0')}_${label[2]}';
  }
  return 'unknown_month';
}

class AttachmentZip {
  final _output = OutputStream();
  final _zip = ZipEncoder();
  final _folders = <(String, String), String>{};
  final _paths = <String>{};
  final missing = <String>[];
  int count = 0;

  AttachmentZip() {
    _zip.startEncode(_output);
  }

  String _unique(String path, [String extension = '']) {
    var candidate = '$path$extension';
    for (var i = 2; !_paths.add(candidate.toLowerCase()); i++) {
      candidate = '$path ($i)$extension';
    }
    return candidate;
  }

  String _folder(String parent, Object? id, Object? name, String fallback) {
    return _folders.putIfAbsent((parent, (id ?? name ?? fallback).toString()),
            () => _unique(parent + _safe(name, fallback))) +
        '/';
  }

  String ownerFolder(Map<String, dynamic> owner) =>
      _folder('', owner['id'], owner['email'], 'Owner');

  String pathFor(String owner, Map<String, dynamic> file) {
    final property = _folder(
        owner, file['propertyId'], file['property'], 'Unknown property');
    final tenant =
        _folder(property, file['tenantId'], file['tenant'], 'Unknown tenant');
    final kind = _safe(file['kind'], 'attachment');
    final folder =
        kind == 'agreement' ? tenant : '$tenant${_month(file['month'])}/';
    final original = (file['name'] ?? '').toString();
    final name = _safe(
        original.length > 64
            ? original.substring(original.length - 64)
            : original,
        kind);
    final dot = name.lastIndexOf('.');
    final ext = dot > 0 ? name.substring(dot) : '';
    const allowed = {
      '.pdf',
      '.png',
      '.jpeg',
      '.jpg',
      '.webp',
      '.gif',
      '.heic',
      '.avif'
    };
    final suffix = allowed.contains(ext.toLowerCase()) ? ext : '.bin';
    final stem = suffix == '.bin' ? name : name.substring(0, dot);
    return _unique('$folder$kind/$stem', suffix);
  }

  void add(String path, List<int> bytes) {
    _zip.addFile(ArchiveFile(path, bytes.length, bytes)..compress = false);
    count++;
  }

  Uint8List finish() {
    if (missing.isNotEmpty) {
      final report = utf8.encode(missing.join('\n'));
      _zip.addFile(ArchiveFile('missing-files.txt', report.length, report));
    }
    _zip.endEncode();
    return _output.getBytes() as Uint8List;
  }
}

Future<Uint8List> _readFile(Map<String, dynamic> file) async {
  if (file['url'] is String) {
    try {
      final response = await http
          .get(Uri.parse(file['url'] as String))
          .timeout(const Duration(minutes: 1));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        return response.bodyBytes;
      }
    } catch (_) {
      // Older snapshots may also contain an inline copy.
    }
  }
  final bytes = base64Decode(file['bytes'] as String? ?? '');
  if (bytes.isEmpty) throw StateError('Attachment unavailable');
  return bytes;
}

class AttachmentExport extends StatefulWidget {
  const AttachmentExport({required this.service, this.owner, super.key});
  final AdminPortalService service;
  final Map<String, dynamic>? owner;

  @override
  State<AttachmentExport> createState() => _AttachmentExportState();
}

class _AttachmentExportState extends State<AttachmentExport> {
  bool busy = false;
  String status = '';

  Future<void> _export() async {
    final session = widget.service.currentSession?.user.id;
    bool active() =>
        mounted &&
        session != null &&
        widget.service.currentSession?.user.id == session;
    setState(() {
      busy = true;
      status = 'Syncing owner accounts…';
    });
    try {
      final selected = widget.owner;
      final owners = selected == null
          ? await widget.service.attachmentOwners()
          : [selected];
      final zip = AttachmentZip();
      for (final (index, owner) in owners.indexed) {
        if (!active()) return;
        final folder = zip.ownerFolder(owner);
        final progress = 'Owner ${index + 1} of ${owners.length}';
        setState(() => status = '$progress · Syncing attachments…');
        final files = widget.service.ownerAttachments(owner['id'] as String);
        await for (final file in files) {
          if (!active()) return;
          final path = zip.pathFor(folder, file);
          Uint8List bytes;
          try {
            bytes = await _readFile(file);
          } catch (_) {
            zip.missing.add(path);
            continue;
          }
          zip.add(path, bytes);
          if (!active()) return;
          setState(() => status = '$progress · ${zip.count} files collected');
        }
      }
      if (!active()) return;
      if (zip.count == 0 && zip.missing.isEmpty) {
        setState(() => status = 'No attachments found.');
        return;
      }
      await downloadBytesFile(
          fileName:
              'HomeOps360-attachments-${DateTime.now().millisecondsSinceEpoch}.zip',
          mimeType: 'application/zip',
          bytes: zip.finish());
      if (mounted)
        setState(() {
          status = 'Download started · ${zip.count} files';
          if (zip.missing.isNotEmpty)
            status +=
                ' · ${zip.missing.length} unavailable. See missing-files.txt.';
        });
    } catch (_) {
      if (mounted)
        setState(() => status =
            'Export failed. Check your connection and access, then retry.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FilledButton.icon(
            onPressed: busy ? null : _export,
            icon: const Icon(Icons.folder_zip_outlined),
            label: Text(busy
                ? 'Syncing…'
                : widget.owner == null
                    ? 'Sync & download all attachments'
                    : 'Sync & download owner files')),
        const SizedBox(height: 6),
        Text(widget.owner == null
            ? 'All owners and all months · The ZIP contains private files. Store it securely.'
            : 'All properties and months for this owner only. Store the ZIP securely.'),
        if (busy) const LinearProgressIndicator(),
        if (status.isNotEmpty) Text(status),
      ]),
    );
  }
}
