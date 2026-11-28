class AddonManifest {
  final String? id;
  final String addonKey;
  final String name;
  final String sourceUrl;
  final String? batchUrl;
  final String addonType; // 'stremio' o 'scraper'
  final Map<String, dynamic> config;
  final bool isActive;

  AddonManifest({
    this.id,
    required this.addonKey,
    required this.name,
    required this.sourceUrl,
    this.batchUrl,
    required this.addonType,
    this.config = const {},
    this.isActive = true,
  });

  // construye el modelo desde una fila de supabase
  factory AddonManifest.fromDbJson(Map<String, dynamic> json) {
    return AddonManifest(
      id: json['id'] as String?,
      addonKey: json['addon_key'] ?? '',
      name: json['name'] ?? 'Addon sin nombre',
      sourceUrl: json['source_url'] ?? '',
      batchUrl: json['batch_url'] as String?,
      addonType: json['addon_type'] ?? 'stremio',
      config: Map<String, dynamic>.from(json['config'] ?? {}),
      isActive: json['is_active'] ?? true,
    );
  }

  // convierte el modelo para guardarlo en supabase
  Map<String, dynamic> toDbJson(String userId) {
    return {
      'user_id': userId,
      'addon_key': addonKey,
      'name': name,
      'source_url': sourceUrl,
      'batch_url': batchUrl,
      'addon_type': addonType,
      'config': config,
      'is_active': isActive,
    };
  }
}