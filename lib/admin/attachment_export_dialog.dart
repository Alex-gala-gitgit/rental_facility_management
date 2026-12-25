import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'attachment_destination.dart';
import 'attachment_picker_stub.dart'
    if (dart.library.html) 'attachment_picker_web.dart' as picker;

class ExportSelection {
  const ExportSelection(this.year, this.destination);
  final int? year;
  final ExportDestination destination;
}

class AttachmentExportDialog extends StatefulWidget {
  const AttachmentExportDialog({required this.scope, super.key});
  final String scope;
  @override
  State<AttachmentExportDialog> createState() => _AttachmentExportDialogState();
}

class _AttachmentExportDialogState extends State<AttachmentExportDialog> {
  final year = TextEditingController(text: DateTime.now().year.toString());
  bool all = false;
  bool picking = false;
  bool zip = !picker.canWriteFolder;
  ExportDestination? selected;
  String? error;

  @override
  void dispose() {
    year.dispose();
    super.dispose();
  }

  Future<void> choose() async {
    setState(() {
      picking = true;
      error = null;
    });
    try {
      final result = await (zip
          ? picker.pickComparisonFolder()
          : picker.pickDestinationFolder());
      if (mounted && result != null) setState(() => selected = result);
    } catch (_) {
      if (mounted)
        setState(() => error =
            'Could not access this folder. Choose another folder or use a ZIP.');
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        all || (year.text.length == 4 && int.tryParse(year.text) != 0);
    final folder = selected?.folder;
    final compare = selected?.comparisonName;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      title: const Text('Download attachments'),
      scrollable: true,
      content: SizedBox(
          width: 410,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.scope,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 18),
              TextField(
                controller: year,
                enabled: !all && !picking,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(4)
                ],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                    labelText: 'Year',
                    border: const OutlineInputBorder(),
                    errorText: valid ? null : 'Enter a four-digit year'),
              ),
              CheckboxListTile(
                  title: const Text('All years'),
                  contentPadding: EdgeInsets.zero,
                  value: all,
                  controlAffinity: ListTileControlAffinity.leading,
                  onChanged: picking ? null : (v) => setState(() => all = v!)),
              Text(
                  all
                      ? 'Includes files with unknown dates.'
                      : 'Includes bills, payments and settlements for the year, plus agreements covering it.',
                  style: Theme.of(context).textTheme.bodySmall),
              const Divider(height: 28),
              const Text('Save to',
                  style: TextStyle(fontWeight: FontWeight.bold)),
              if (picker.canWriteFolder)
                DropdownButton<bool>(
                    isExpanded: true,
                    value: zip,
                    items: const [
                      DropdownMenuItem(
                          value: false, child: Text('Folder on this device')),
                      DropdownMenuItem(
                          value: true, child: Text('ZIP in browser downloads')),
                    ],
                    onChanged: picking
                        ? null
                        : (v) => setState(() {
                              zip = v!;
                              selected = null;
                              error = null;
                            })),
              if (!picker.canWriteFolder)
                const Text(
                    'This browser saves a ZIP to its download location. It cannot write directly to a folder.'),
              const SizedBox(height: 8),
              Text(zip
                  ? picker.canCompareFolder
                      ? 'Optional: compare an extracted backup to include only missing files in the ZIP. Folder contents stay on this device.'
                      : 'This browser cannot check an existing folder. The ZIP includes every selected file.'
                  : 'Choose the folder that contains your owner folders. Existing files at the same path will be skipped.'),
              if (!zip || picker.canCompareFolder)
                Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: OutlinedButton.icon(
                        onPressed: picking ? null : choose,
                        icon: const Icon(Icons.folder_open_outlined),
                        label: Text(zip
                            ? 'Compare existing folder'
                            : folder == null
                                ? 'Choose folder'
                                : 'Change folder'))),
              if (folder != null || compare != null)
                Text(
                    folder != null
                        ? 'Destination: ${folder.name}'
                        : 'Compare with: $compare',
                    style: const TextStyle(fontWeight: FontWeight.w600)),
              if (compare != null)
                TextButton(
                    onPressed:
                        picking ? null : () => setState(() => selected = null),
                    child: const Text('Clear comparison')),
              if (error != null)
                Text(error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: !valid || picking || (!zip && folder == null)
                ? null
                : () => Navigator.pop(
                    context,
                    ExportSelection(all ? null : int.parse(year.text),
                        selected ?? const ExportDestination.zip())),
            child: Text(zip ? 'Download ZIP' : 'Start sync')),
      ],
    );
  }
}
