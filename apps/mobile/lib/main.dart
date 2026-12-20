// App bootstrap only; the root widget lives in app.dart. Firebase
// initialization failure (no project configuration yet, ADR-005)
// is swallowed here so the app still launches and the sign-in
// screen shows its setup-error state instead of crashing.

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initializeFirebase();
  runApp(const EnvoyApp());
}

Future<void> _initializeFirebase() async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {
    // No google-services.json / GoogleService-Info.plist yet: the
    // Firebase gateway reports not-configured and sign-in shows
    // the setup-error state (never a fake success).
  }
}
