// App root: theme application and router hosting (see
// apps/mobile/AGENTS.md: main.dart is bootstrap only).

import 'package:flutter/material.dart';

import 'features/sign_in/sign_in_screen.dart';
import 'l10n/app_strings.dart';
import 'routing/app_routes.dart';
import 'theme/envoy_theme.dart';

class EnvoyApp extends StatelessWidget {
  const EnvoyApp({super.key, this.initialRoute});

  /// Entry route; defaults to the sign-in gate. Injectable so widget
  /// tests can render a single shell at its declared route.
  final String? initialRoute;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appTitle,
      debugShowCheckedModeBanner: false,
      theme: EnvoyTheme.light(),
      darkTheme: EnvoyTheme.dark(),
      themeMode: ThemeMode.system,
      // Sign-in is the entry gate and the home route, so the first
      // frame has a single-route stack and no back button. The
      // `/sign-in` name still resolves through onGenerateRoute for
      // pushes and deep links.
      home: const SignInScreen(),
      initialRoute: initialRoute,
      onGenerateRoute: AppRoutes.onGenerateRoute,
    );
  }
}
