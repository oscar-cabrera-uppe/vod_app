import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'core/app_theme.dart';
import 'core/supabase_config.dart';
import 'models/app_settings.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/auth_service.dart';
import 'services/settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // permitimos la rotacion libre en toda la aplicacion
  await SystemChrome.setPreferredOrientations([]);
  MediaKit.ensureInitialized();
  await SettingsService.init();
  await SupabaseConfig.initialize();
  runApp(const VodApp());
}

class VodApp extends StatelessWidget {
  const VodApp({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = AuthService();

    return ValueListenableBuilder<AppSettings>(
      valueListenable: SettingsService.notifier,
      builder: (context, settings, _) {
        return MaterialApp(
          title: 'VOD App',
          debugShowCheckedModeBanner: false,
          localizationsDelegates: const [
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          theme: AppTheme.buildTheme(settings),
          home: StreamBuilder<AuthState>(
            stream: authService.authStateChanges,
            builder: (context, snapshot) {
              final session = snapshot.data?.session ??
                  SupabaseConfig.client.auth.currentSession;
              if (session != null) {
                return const HomeScreen();
              }
              return const LoginScreen();
            },
          ),
        );
      },
    );
  }
}