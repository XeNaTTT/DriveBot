import 'package:flutter/material.dart';

import 'app/app.dart';
import 'features/ar_racing/application/rally_diagnostics.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  installRallyDiagnostics();
  WidgetsBinding.instance.addPostFrameCallback((_) => rallyDiagnosticsReady());

  runApp(const DriveAssistantApp());
}
