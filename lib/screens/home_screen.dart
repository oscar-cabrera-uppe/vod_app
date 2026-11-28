import 'package:material_ui/material_ui.dart';
import '../services/auth_service.dart';
import 'addons_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final authService = AuthService();
    final user = authService.currentUser;
    final token = authService.accessToken ?? '';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Catálogo VOD'),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const AddonsScreen()),
              );
            },
            icon: const Icon(Icons.extension),
            tooltip: 'Gestionar Addons',
          ),
          IconButton(
            onPressed: () => authService.signOut(),
            icon: const Icon(Icons.logout),
            tooltip: 'Cerrar sesión',
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Usuario: ${user?.email ?? ''}'),
            const SizedBox(height: 8),
            Text(
              'JWT activo: ${token.isNotEmpty ? '${token.substring(0, 24)}...' : 'Sin token'}',
              style: const TextStyle(color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}