import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'demo.dart';
import 'sesion.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Operaciones del panel de administración (requieren rol admin; la base lo verifica con RLS).
class AdminDatos {
  static Future<List<Map<String, dynamic>>> documentos() async {
    if (Config.demo) {
      return Future.delayed(const Duration(milliseconds: 300), () {
        final l = [...Demo.documentos]
          ..sort((a, b) => '${b['fecha_publicacion']}'.compareTo('${a['fecha_publicacion']}'));
        return l.map((d) => {'estado_ingesta': 'listo', ...d}).toList();
      });
    }
    return await _db.from('documentos').select('*, convocatorias(titulo)').order('creado_en', ascending: false);
  }

  static Future<List<Map<String, dynamic>>> convocatorias() async {
    if (Config.demo) return Demo.convocatorias;
    return await _db.from('convocatorias').select('id, titulo, entidad, estado').order('creado_en', ascending: false);
  }

  static Future<void> crearConvocatoria({
    required String titulo,
    required String entidad,
    required String tipo,
    String? fuenteUrl,
  }) async {
    final fila = {'titulo': titulo, 'entidad': entidad, 'tipo': tipo, 'estado': 'abierta', 'fuente_url': fuenteUrl};
    if (Config.demo) {
      Demo.convocatorias.insert(0, {
        ...fila,
        'id': 'demo-${DateTime.now().millisecondsSinceEpoch}',
        'actualizado_en': DateTime.now().toIso8601String(),
      });
      return;
    }
    await _db.from('convocatorias').insert(fila);
  }

  static Future<void> cambiarEstado(String convocatoriaId, String estado) async {
    if (Config.demo) {
      Demo.convocatorias.firstWhere((c) => c['id'] == convocatoriaId)['estado'] = estado;
      return;
    }
    await _db.from('convocatorias').update({'estado': estado}).eq('id', convocatoriaId);
  }

  /// Sube el archivo a Storage y crea el documento en estado "pendiente".
  static Future<String> subirDocumento({
    required Uint8List bytes,
    required String nombreArchivo,
    required String titulo,
    required String tipo,
    String? convocatoriaId,
    String? numero,
    String? entidad,
    DateTime? fecha,
    String? fuenteUrl,
  }) async {
    final ext = nombreArchivo.split('.').last.toLowerCase();
    final mime = switch (ext) {
      'pdf' => 'application/pdf',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final fila = {
      'titulo': titulo,
      'tipo': tipo,
      'convocatoria_id': convocatoriaId,
      'numero': (numero?.isEmpty ?? true) ? null : numero,
      'entidad': (entidad?.isEmpty ?? true) ? 'DREA' : entidad,
      'fecha_publicacion': (fecha ?? DateTime.now()).toIso8601String(),
      'fuente_url': (fuenteUrl?.isEmpty ?? true) ? null : fuenteUrl,
      'mime': mime,
      'estado_ingesta': 'pendiente',
    };
    if (Config.demo) {
      final id = 'd-${DateTime.now().millisecondsSinceEpoch}';
      Demo.documentos.insert(0, {...fila, 'id': id});
      return id;
    }
    final ruta = '${DateTime.now().year}/${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _db.storage.from('documentos').uploadBinary(ruta, bytes, fileOptions: FileOptions(contentType: mime));
    final r = await _db.from('documentos').insert({...fila, 'archivo_path': ruta}).select('id').single();
    return r['id'] as String;
  }

  /// Corrige los datos de un documento ya subido (no cambia el archivo).
  static Future<void> actualizar(
    String documentoId, {
    required String titulo,
    required String tipo,
    String? convocatoriaId,
    String? numero,
    String? entidad,
    DateTime? fecha,
    String? fuenteUrl,
    (String, String)? vigencia, // solo si el admin la cambió: (estado, nota)
  }) async {
    final cambios = {
      'titulo': titulo,
      'tipo': tipo,
      'convocatoria_id': convocatoriaId,
      'numero': (numero?.isEmpty ?? true) ? null : numero,
      if (entidad != null && entidad.isNotEmpty) 'entidad': entidad,
      if (fecha != null) 'fecha_publicacion': fecha.toIso8601String(),
      'fuente_url': (fuenteUrl?.isEmpty ?? true) ? null : fuenteUrl,
      if (vigencia case (final estado, final nota)) ...{
        'vigencia': estado,
        'vigencia_nota': estado == 'vigente' || nota.isEmpty ? null : nota,
        if (estado == 'vigente') 'vigencia_por': null,
      },
    };
    if (Config.demo) {
      Demo.documentos.firstWhere((d) => d['id'] == documentoId).addAll(cambios);
      return;
    }
    await _db.from('documentos').update(cambios).eq('id', documentoId);
    // El trigger de la base también lo hace; esto cubre bases sin la migración 002.
    await _db.from('cronograma').update({'convocatoria_id': convocatoriaId}).eq('documento_id', documentoId);
  }

  /// Llama a /api/ingestar: extrae el texto (o hace OCR con Gemini) y lo publica.
  static Future<Map<String, dynamic>> procesar(String documentoId) async {
    if (Config.demo) {
      await Future.delayed(const Duration(seconds: 2));
      final d = Demo.documentos.firstWhere((d) => d['id'] == documentoId);
      d['estado_ingesta'] = 'listo';
      d['origen_texto'] = 'ocr';
      return {'ok': true, 'origen': 'ocr', 'paginas': 1};
    }
    final r = await http.post(
      Uri.parse('${Config.apiBase}/api/ingestar'),
      headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer ${Sesion.token}'},
      body: jsonEncode({'documento_id': documentoId}),
    );
    final cuerpo = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode != 200) throw Exception(cuerpo['error'] ?? 'Error ${r.statusCode}');
    return cuerpo;
  }

  static Future<void> eliminar(Map<String, dynamic> doc) async {
    if (Config.demo) {
      Demo.documentos.removeWhere((d) => d['id'] == doc['id']);
      return;
    }
    if (doc['archivo_path'] != null) {
      await _db.storage.from('documentos').remove([doc['archivo_path']]);
    }
    await _db.from('documentos').delete().eq('id', doc['id']);
  }

  // ---- Asistente: registro de consultas y modo búsqueda (migración 007) ----

  /// Cifras de los últimos [dias] días.
  static Future<Map<String, dynamic>> resumenConsultas({int dias = 30}) async {
    if (Config.demo) {
      return {'total': 42, 'usuarios': 9, 'respondidas': 30, 'sin_evidencia': 6, 'conversacion': 5, 'busqueda': 0,
        'errores': 1, 'valoraciones': 14, 'valoracion_promedio': 4.3, 'ms_p50': 3400, 'ms_p95': 5600};
    }
    final r = await _db.rpc('resumen_consultas', params: {'dias': dias});
    final filas = List<Map<String, dynamic>>.from(r as List);
    return filas.isEmpty ? {} : filas.first;
  }

  /// Últimas consultas; con [pendientes], solo las sin respuesta o con 👎 (para mejorar el acervo).
  static Future<List<Map<String, dynamic>>> consultas({bool pendientes = false}) async {
    if (Config.demo) {
      return [
        {'creado_en': DateTime.now().toIso8601String(), 'pregunta': '¿Cuándo es el examen de ascenso?',
          'estado': 'sin_evidencia', 'valoracion': null, 'ms': 3100},
        {'creado_en': DateTime.now().toIso8601String(), 'pregunta': '¿Qué piden para el contrato docente?',
          'estado': 'respondida', 'valoracion': 2, 'ms': 4200},
      ];
    }
    var q = _db.from('consultas').select('creado_en, pregunta, estado, valoracion, ms, modo');
    if (pendientes) q = q.or('estado.eq.sin_evidencia,valoracion.lte.2,estado.eq.error');
    return await q.order('creado_en', ascending: false).limit(50);
  }

  static bool _modoDemo = false;

  /// Modo "solo búsqueda documental": el asistente no genera respuestas.
  static Future<bool> modoBusqueda() async {
    if (Config.demo) return _modoDemo;
    final r = await _db.from('ajustes').select('valor').eq('clave', 'modo_busqueda').maybeSingle();
    return r?['valor'] == true;
  }

  static Future<void> cambiarModoBusqueda(bool activo) async {
    if (Config.demo) {
      _modoDemo = activo;
      return;
    }
    await _db.from('ajustes').upsert({
      'clave': 'modo_busqueda', 'valor': activo, 'actualizado_en': DateTime.now().toUtc().toIso8601String(),
    });
  }
}
