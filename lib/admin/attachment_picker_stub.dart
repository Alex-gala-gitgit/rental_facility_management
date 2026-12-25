import 'attachment_destination.dart';

bool get canWriteFolder => false;
bool get canCompareFolder => false;
Future<ExportDestination?> pickDestinationFolder() async => null;
Future<ExportDestination?> pickComparisonFolder() async => null;
