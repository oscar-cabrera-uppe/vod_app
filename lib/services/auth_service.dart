import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/supabase_config.dart';

class AuthService {
  final SupabaseClient _client = SupabaseConfig.client;

  // flujo para escuchar cambios en la sesion jwt
  Stream<AuthState> get authStateChanges => _client.auth.onAuthStateChange;

  // usuario y token jwt activos
  User? get currentUser => _client.auth.currentUser;
  String? get accessToken => _client.auth.currentSession?.accessToken;

  // registra un nuevo usuario y envia el username para el trigger de profiles
  Future<AuthResponse> signUp({
    required String email,
    required String password,
    required String username,
  }) async {
    return await _client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {'username': username.trim()},
    );
  }

  // inicia sesion y obtiene el token jwt
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    return await _client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
  }

  // cierra la sesion y limpia el token local
  Future<void> signOut() async {
    await _client.auth.signOut();
  }
}