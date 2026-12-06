import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config.dart';
import 'demo.dart';
import 'sesion.dart';

SupabaseClient get _db => Supabase.instance.client;

/// Entidades y tipos de convocatoria (los mismos del panel de administración).
const entidadesConvocatoria = [
  'DREA',
  'UGEL Huamanga',
  'UGEL Huanta',
  'UGEL La Mar',
  'UGEL Cangallo',
  'UGEL Lucanas',
  'UGEL Parinacochas',
  'UGEL Víctor Fajardo',
  'UGEL Sucre',
  'UGEL Vilcas Huamán',
  'UGEL Huanca Sancos',
  'UGEL Páucar del Sara Sara',
];
const tiposConvocatoria = {
  'contrata_docente': 'Contrato docente',
  'cas': 'CAS',
  'dl276': 'D.L. 276',
  'otro': 'Otros',
};

typedef Intereses = ({List<String> entidades, List<String> tipos});

/// Avisos del usuario: lista, contador de no leídos y llegada en tiempo real.
class Avisos {
  /// Avisos sin leer (para el punto rojo de los menús).
  static final noLeidos = ValueNotifier<int>(0);

  /// Último aviso que llegó mientras la app estaba abierta (para mostrar un mensaje).
  static final recibido = ValueNotifier<Map<String, dynamic>?>(null);

  static RealtimeChannel? _canal;
  static String? _usuarioEscuchado;

  /// Se llama una vez al abrir la app: sigue los cambios de sesión.
  static void iniciar() {
    Sesion.usuario.addListener(_alCambiarUsuario);
    _alCambiarUsuario();
  }

  static Future<void> _alCambiarUsuario() async {
    final id = Sesion.usuario.value?.id;
    if (id == _usuarioEscuchado) return;
    _usuarioEscuchado = id;
    if (_canal != null) {
      await _db.removeChannel(_canal!);
      _canal = null;
    }
    if (id == null) {
      noLeidos.value = 0;
      return;
    }
    if (!Config.demo) {
      _canal = _db
          .channel('avisos-$id')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'avisos',
            filter: PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: 'user_id', value: id),
            callback: (cambio) {
              recibido.value = cambio.newRecord;
              unawaited(contar());
            },
          )
          .subscribe();
    }
    await contar(recordatorios: true);
  }

  /// Actualiza el contador. Con [recordatorios] también crea los avisos de fechas próximas.
  static Future<void> contar({bool recordatorios = false}) async {
    try {
      if (Config.demo) {
        noLeidos.value = Demo.avisos.where((a) => a['leido'] != true).length;
        return;
      }
      if (_db.auth.currentUser == null) return;
      if (recordatorios) await _db.rpc('generar_recordatorios');
      final filas = await _db.from('avisos').select('id').eq('leido', false);
      noLeidos.value = filas.length;
    } catch (_) {
      // Sin la migración 003 o sin red: el contador simplemente no cambia.
    }
  }

  static Future<List<Map<String, dynamic>>> lista() async {
    if (Config.demo) {
      await Future.delayed(const Duration(milliseconds: 300));
      noLeidos.value = Demo.avisos.where((a) => a['leido'] != true).length;
      return Demo.avisos;
    }
    try {
      await _db.rpc('generar_recordatorios');
    } catch (_) {}
    final filas = await _db
        .from('avisos')
        .select('*, documentos(titulo, convocatoria_id)')
        .order('creado_en', ascending: false)
        .limit(100);
    noLeidos.value = filas.where((a) => a['leido'] != true).length;
    return filas;
  }

  static Future<void> marcarLeido(int id) async {
    if (Config.demo) {
      Demo.avisos.firstWhere((a) => a['id'] == id)['leido'] = true;
    } else {
      await _db.from('avisos').update({'leido': true}).eq('id', id);
    }
    await contar();
  }

  static Future<void> marcarTodos() async {
    if (Config.demo) {
      for (final a in Demo.avisos) {
        a['leido'] = true;
      }
    } else {
      await _db.from('avisos').update({'leido': true}).eq('leido', false);
    }
    noLeidos.value = 0;
  }

  // ---- Correo ----
  static bool _demoCorreo = true;

  /// ¿Recibe los avisos también por correo? (solo cuentas, no invitados)
  static Future<bool> correoActivo() async {
    if (Config.demo) return _demoCorreo;
    final r = await _db.from('perfiles').select('avisos_correo').eq('id', _db.auth.currentUser!.id).maybeSingle();
    return r?['avisos_correo'] ?? true;
  }

  static Future<void> cambiarCorreo(bool activar) async {
    if (Config.demo) {
      _demoCorreo = activar;
      return;
    }
    await _db.rpc('cambiar_avisos_correo', params: {'activar': activar});
  }

  // ---- Intereses (convocatorias nuevas que quiere recibir) ----
  static Intereses _demoIntereses = (entidades: const [], tipos: const []);

  static Future<Intereses> intereses() async {
    if (Config.demo) return _demoIntereses;
    final r = await _db.from('intereses').select('entidades, tipos').maybeSingle();
    return (
      entidades: List<String>.from(r?['entidades'] ?? const []),
      tipos: List<String>.from(r?['tipos'] ?? const []),
    );
  }

  static Future<void> guardarIntereses(Intereses i) async {
    if (Config.demo) {
      _demoIntereses = i;
      return;
    }
    await _db.from('intereses').upsert({
      'user_id': _db.auth.currentUser!.id,
      'entidades': i.entidades,
      'tipos': i.tipos,
      'actualizado_en': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id');
  }
}
