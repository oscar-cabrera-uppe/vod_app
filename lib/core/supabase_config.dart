import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseConfig {
  static const String supabaseUrl = 'https://wupvnjycfciosvkitdre.supabase.co/rest/v1/';
  static const String publishableKey = 'sb_publishable__9cehGV2bXwvogVLSQHP1g_8V9DS0UY';

  // inicializa la conexion con supabase
  static Future<void> initialize() async {
    await Supabase.initialize(
      url: supabaseUrl,
      publishableKey: publishableKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
}