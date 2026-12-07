import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'demo.dart';

Future<T> _demo<T>(T v) => Future.delayed(const Duration(milliseconds: 300), () => v);

SupabaseClient get _db => Supabase.instance.client;

/// Acceso a datos: Supabase para leer, Vercel (/api) para la IA.
class Datos {
  static Future<void> asegurarSesion() async {
    if (Config.demo) return;
    if (_db.auth.currentSession == null) {
      await _db.auth.signInAnonymously(); // usuario anónimo, sin registro
    }
  }

  static Future<List<Map<String, dynamic>>> convocatorias({
    String? estado,
    String? texto,
  }) async {
    if (Config.demo) {
      final t = (texto ?? '').toLowerCase();
      return _demo(Demo.convocatorias
          .where((c) => estado == null || c['estado'] == estado)
          .where((c) => '${c['titulo']} ${c['entidad']}'.toLowerCase().contains(t))
          .toList());
    }
    var q = _db.from('convocatorias').select();
    if (estado != null) q = q.eq('estado', estado);
    if (texto != null && texto.trim().isNotEmpty) {
      q = q.or('titulo.ilike.%${texto.trim()}%,entidad.ilike.%${texto.trim()}%');
    }
    return await q.order('actualizado_en', ascending: false);
  }

  static Future<Map<String, dynamic>> convocatoria(String id) async {
    if (Config.demo) {
      return _demo({
        ...Demo.convocatorias.firstWhere((c) => c['id'] == id),
        'documentos': Demo.documentos.where((d) => d['convocatoria_id'] == id).toList(),
        'cronograma': Demo.cronograma,
      });
    }
    return await _db
        .from('convocatorias')
        .select('*, documentos(*), cronograma(*)')
        .eq('id', id)
        .single();
  }

  /// Próximas actividades de cronograma (desde hoy).
  static Future<List<Map<String, dynamic>>> proximasFechas() async {
    final hoy = DateTime.now().toIso8601String().substring(0, 10);
    if (Config.demo) {
      final filas = Demo.cronograma.where((c) => '${c['termino']}'.compareTo(hoy) >= 0).toList()
        ..sort((a, b) => '${a['inicio']}'.compareTo('${b['inicio']}'));
      return _demo(filas.take(6).toList());
    }
    return await _db
        .from('cronograma')
        .select('*, convocatorias(titulo)')
        .gte('termino', hoy)
        .order('inicio', ascending: true)
        .limit(6);
  }

  /// Los más recientes; con [tipo], los de ese tipo (las normas son antiguas y no salen entre los recientes).
  static Future<List<Map<String, dynamic>>> documentosRecientes({String? tipo}) async {
    if (Config.demo) return _demo([for (final d in Demo.documentos) if (tipo == null || d['tipo'] == tipo) d]);
    var q = _db.from('documentos').select('*, convocatorias(titulo)');
    if (tipo != null) q = q.eq('tipo', tipo);
    return await q.order('fecha_publicacion', ascending: false).limit(30);
  }

  /// Cifras de la portada: documentos publicados y, de ellos, los del acervo institucional.
  static const tiposAcervo = ['resolucion', 'directiva', 'oficio', 'normativa'];
  static Future<({int documentos, int acervo})> cifrasDocumentos() async {
    if (Config.demo) {
      return _demo((
        documentos: Demo.documentos.length,
        acervo: Demo.documentos.where((d) => tiposAcervo.contains(d['tipo'])).length,
      ));
    }
    final r = await Future.wait([
      _db.from('documentos').count(CountOption.exact).eq('estado_ingesta', 'listo'),
      _db.from('documentos').count(CountOption.exact).eq('estado_ingesta', 'listo').inFilter('tipo', tiposAcervo),
    ]);
    return (documentos: r[0], acervo: r[1]);
  }

  /// Avisa con [alCambiar] cuando cambia un documento o una convocatoria (Supabase Realtime,
  /// migración 011). Devuelve el canal para cerrarlo con [dejarDeEscuchar]; null en modo demo.
  static RealtimeChannel? escucharPortada(void Function() alCambiar) {
    if (Config.demo) return null;
    final canal = _db.channel('portada-${DateTime.now().microsecondsSinceEpoch}'); // nombre único por pantalla
    for (final tabla in ['documentos', 'convocatorias']) {
      canal.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: tabla,
        callback: (_) => alCambiar(),
      );
    }
    return canal..subscribe();
  }

  static Future<void> dejarDeEscuchar(RealtimeChannel canal) => _db.removeChannel(canal);

  static Future<List<Map<String, dynamic>>> buscar(String q) async {
    if (Config.demo) return _demo(Demo.buscar(q));
    final r = await _db.rpc('buscar_fragmentos', params: {'q': q, 'limite': 20});
    final lista = List<Map<String, dynamic>>.from(r as List);
    // Sin resultados con todas las palabras: se intenta con cualquiera de ellas.
    final palabras = q.split(RegExp(r'\s+')).where((p) => p.length > 2).toList();
    if (lista.isNotEmpty || palabras.length < 2) return lista;
    final r2 = await _db.rpc('buscar_fragmentos', params: {'q': palabras.join(' or '), 'limite': 20});
    return List<Map<String, dynamic>>.from(r2 as List);
  }

  // ---- Seguimientos y avisos ----
  static Future<bool> sigue(String convocatoriaId) async {
    if (Config.demo) return Demo.seguidas.contains(convocatoriaId);
    await asegurarSesion();
    final r = await _db
        .from('seguimientos')
        .select('id')
        .eq('convocatoria_id', convocatoriaId)
        .maybeSingle();
    return r != null;
  }

  static Future<void> seguir(String convocatoriaId, bool activar) async {
    if (Config.demo) {
      activar ? Demo.seguidas.add(convocatoriaId) : Demo.seguidas.remove(convocatoriaId);
      return;
    }
    await asegurarSesion();
    if (activar) {
      await _db.from('seguimientos').upsert(
        {'convocatoria_id': convocatoriaId},
        onConflict: 'user_id,convocatoria_id',
      );
    } else {
      await _db.from('seguimientos').delete().eq('convocatoria_id', convocatoriaId);
    }
  }

  static String? urlArchivo(String? path) => path == null || Config.demo
      ? null
      : _db.storage.from('documentos').getPublicUrl(path);

  // ---- IA ----
  /// [historial]: mensajes previos del chat, [{rol: usuario|asistente, texto}].
  static Future<Map<String, dynamic>> preguntar(String pregunta, {List<Map<String, String>> historial = const []}) async {
    if (Config.demo) {
      return Future.delayed(const Duration(milliseconds: 900), () => {...Demo.respuesta(pregunta), 'consulta_id': 0});
    }
    final r = await http.post(
      Uri.parse('${Config.apiBase}/api/preguntar'),
      headers: {
        'Content-Type': 'application/json',
        // Solo para contar usuarios distintos (el servidor guarda un hash, no quién es)
        if (_db.auth.currentSession != null) 'Authorization': 'Bearer ${_db.auth.currentSession!.accessToken}',
      },
      body: jsonEncode({'pregunta': pregunta, 'historial': historial}),
    );
    final cuerpo = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
    if (r.statusCode != 200) {
      throw Exception(cuerpo['error'] ?? 'Error ${r.statusCode}');
    }
    return cuerpo;
  }

  // ---- Conversaciones del asistente (solo cuentas registradas; migración 010) ----
  static String? get usuarioConCuenta {
    final u = Config.demo ? null : _db.auth.currentUser;
    return u == null || u.isAnonymous ? null : u.id;
  }

  /// Las 50 más recientes, con sus mensajes.
  static Future<List<Map<String, dynamic>>> conversaciones() async {
    if (usuarioConCuenta == null) return [];
    return await _db
        .from('conversaciones')
        .select('id, titulo, mensajes')
        .order('actualizado_en', ascending: false)
        .limit(50);
  }

  /// Crea la conversación (sin [id]) o la actualiza. Devuelve su id, o null si no se guarda (invitado).
  static Future<String?> guardarConversacion(String? id, String titulo, List<Map<String, dynamic>> mensajes) async {
    if (usuarioConCuenta == null) return null;
    final fila = {
      'titulo': titulo.length > 200 ? titulo.substring(0, 200) : titulo,
      'mensajes': mensajes,
      'actualizado_en': DateTime.now().toUtc().toIso8601String(),
    };
    if (id != null) {
      await _db.from('conversaciones').update(fila).eq('id', id);
      return id;
    }
    final r = await _db.from('conversaciones').insert(fila).select('id').single();
    return r['id'] as String;
  }

  static Future<void> borrarConversacion(String id) async {
    if (usuarioConCuenta == null) return;
    await _db.from('conversaciones').delete().eq('id', id);
  }

  /// Valoración de 1 a 5 estrellas de una respuesta del asistente (indicador 9 del plan).
  static Future<void> valorar(int consultaId, int valor) async {
    if (Config.demo) return;
    await http.post(
      Uri.parse('${Config.apiBase}/api/valorar'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'consulta_id': consultaId, 'valor': valor, 'escala': 5}),
    );
  }
}
