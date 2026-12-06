/// Datos de ejemplo (sintéticos) para ver la UI sin Supabase.
/// Se activan automáticamente cuando no se define SUPABASE_URL.
class Demo {
  static const _c1 = '11111111-0000-0000-0000-000000000001';
  static const _c2 = '11111111-0000-0000-0000-000000000002';
  static const _c3 = '11111111-0000-0000-0000-000000000003';

  static final convocatorias = <Map<String, dynamic>>[
    {'id': _c1, 'titulo': 'Proceso de contrata de personal D.L. 276 - 2026', 'entidad': 'DREA', 'estado': 'en_proceso', 'fuente_url': 'https://dreayacucho.gob.pe/avisos', 'actualizado_en': '2026-12-04T16:51:00-05:00'},
    {'id': _c2, 'titulo': 'Contrato docente 2027 - UGEL Huamanga', 'entidad': 'UGEL Huamanga', 'estado': 'abierta', 'fuente_url': 'https://dreayacucho.gob.pe/avisos', 'actualizado_en': '2026-12-01T09:00:00-05:00'},
    {'id': _c3, 'titulo': 'Convocatoria CAS N.° 010-2026 - Auxiliar administrativo', 'entidad': 'UGEL Huanta', 'estado': 'cerrada', 'fuente_url': 'https://dreayacucho.gob.pe/avisos', 'actualizado_en': '2026-11-15T09:00:00-05:00'},
  ];

  static final documentos = <Map<String, dynamic>>[
    {'id': 'd2', 'tipo': 'comunicado', 'entidad': 'DREA', 'convocatoria_id': _c1, 'titulo': 'Comunicado: reprogramación de cronograma D.L. 276 - 2026', 'numero': 'DEMO-2026-114', 'fecha_publicacion': '2026-12-04T16:51:00-05:00', 'reemplaza_id': 'd1', 'fuente_url': 'https://dreayacucho.gob.pe/avisos'},
    {'id': 'd3', 'tipo': 'resolucion', 'entidad': 'UGEL Huamanga', 'convocatoria_id': _c2, 'titulo': 'Bases de contrato docente 2027', 'numero': 'DEMO-2027-014', 'fecha_publicacion': '2026-12-01T09:00:00-05:00', 'fuente_url': 'https://dreayacucho.gob.pe/avisos'},
    {'id': 'd1', 'tipo': 'cronograma', 'entidad': 'DREA', 'convocatoria_id': _c1, 'titulo': 'Cronograma del proceso D.L. 276 - 2026', 'numero': 'DEMO-2026-101', 'fecha_publicacion': '2026-11-20T10:00:00-05:00', 'fuente_url': 'https://dreayacucho.gob.pe/avisos', 'vigencia': 'modificado', 'vigencia_nota': 'Modificado por DEMO-2026-114'},
  ];

  static final cronograma = <Map<String, dynamic>>[
    {'documento_id': 'd2', 'convocatoria_id': _c1, 'convocatorias': {'titulo': 'Contrata D.L. 276 - 2026'}, 'orden': 1, 'actividad': 'Entrevista personal', 'responsable': 'Comité de contratación', 'inicio': '2026-12-14', 'termino': '2026-12-14'},
    {'documento_id': 'd2', 'convocatoria_id': _c1, 'convocatorias': {'titulo': 'Contrata D.L. 276 - 2026'}, 'orden': 2, 'actividad': 'Publicación final de cuadro de méritos', 'responsable': 'Comité de contratación', 'inicio': '2026-12-16', 'termino': '2026-12-16'},
    {'documento_id': 'd2', 'convocatoria_id': _c1, 'convocatorias': {'titulo': 'Contrata D.L. 276 - 2026'}, 'orden': 3, 'actividad': 'Adjudicación de plazas', 'responsable': 'Comité de contratación', 'inicio': '2026-12-18', 'termino': '2026-12-18'},
    {'documento_id': 'd2', 'convocatoria_id': _c1, 'convocatorias': {'titulo': 'Contrata D.L. 276 - 2026'}, 'orden': 4, 'actividad': 'Emisión de resolución y suscripción de contrato', 'responsable': 'DRE/UGEL', 'inicio': '2026-12-23', 'termino': '2026-12-28'},
    {'documento_id': 'd3', 'convocatoria_id': _c2, 'convocatorias': {'titulo': 'Contrato docente 2027'}, 'orden': 1, 'actividad': 'Inscripción virtual', 'responsable': 'UGEL Huamanga', 'inicio': '2027-01-05', 'termino': '2027-01-09'},
  ];

  static final seguidas = <String>{_c1};

  static final avisos = <Map<String, dynamic>>[
    {'id': 3, 'tipo': 'nueva', 'convocatoria_id': _c2, 'mensaje': 'Nueva convocatoria: Contrato docente 2027 - UGEL Huamanga (UGEL Huamanga)', 'leido': false, 'creado_en': '2026-12-01T09:01:00-05:00'},
    {'id': 1, 'tipo': 'documento', 'convocatoria_id': _c1, 'mensaje': 'Nuevo documento: Comunicado: reprogramación de cronograma D.L. 276 - 2026', 'leido': false, 'creado_en': '2026-12-04T16:52:00-05:00', 'documentos': {'convocatoria_id': _c1}},
    {'id': 2, 'tipo': 'documento', 'convocatoria_id': _c1, 'mensaje': 'Nuevo documento: Cronograma del proceso D.L. 276 - 2026', 'leido': true, 'creado_en': '2026-11-20T10:01:00-05:00', 'documentos': {'convocatoria_id': _c1}},
  ];

  static Map<String, dynamic> respuesta(String pregunta) {
    final p = pregunta.toLowerCase();
    if (p.contains('entrevista')) {
      return {
        'estado': 'respondida',
        'respuesta': 'La entrevista personal del proceso D.L. 276 se reprogramó para el 14/12/2026, porque el 07/12/2026 fue declarado feriado regional [F1]. La fecha original era el 07/12/2026 [F2].',
        'fuentes': [
          {'id': 'F1', 'titulo': 'Comunicado: reprogramación de cronograma D.L. 276 - 2026', 'numero': 'DEMO-2026-114', 'pagina': 1, 'fuente_url': 'https://dreayacucho.gob.pe/avisos'},
          {'id': 'F2', 'titulo': 'Cronograma del proceso D.L. 276 - 2026', 'numero': 'DEMO-2026-101', 'pagina': 1, 'fuente_url': 'https://dreayacucho.gob.pe/avisos'},
        ],
      };
    }
    if (p.contains('requisito') || p.contains('docente')) {
      return {
        'estado': 'respondida',
        'respuesta': 'Para el contrato docente 2027 piden título pedagógico, colegiatura vigente y no registrar antecedentes. La inscripción es virtual del 05/01/2027 al 09/01/2027 [F1].',
        'fuentes': [
          {'id': 'F1', 'titulo': 'Bases de contrato docente 2027', 'numero': 'DEMO-2027-014', 'pagina': 1, 'fuente_url': 'https://dreayacucho.gob.pe/avisos'},
        ],
      };
    }
    const sugerencias = ['¿Cuándo es la entrevista del D.L. 276?', '¿Qué requisitos piden para el contrato docente 2027?'];
    if (RegExp(r'^(hola|buenas|buenos|hi|hey|gracias)').hasMatch(p.trim())) {
      return {
        'estado': 'conversacion',
        'respuesta': '¡Hola! Soy Willakuy, tu guía en las convocatorias de la DREA y las UGEL de Ayacucho. Ahora hay 1 convocatoria abierta (Contrato docente 2027) y 1 en proceso (D.L. 276). ¿Por cuál empezamos?',
        'sugerencias': sugerencias,
        'fuentes': [],
      };
    }
    return {
      'estado': 'sin_evidencia',
      'respuesta': 'Aún no tengo un documento oficial con ese dato. Puedo contarte sobre el Contrato docente 2027 o el proceso D.L. 276.',
      'sugerencias': sugerencias,
      'fuentes': [],
      'busqueda': p.replaceAll(RegExp(r'[¿?¡!.,]'), ' ').split(' ').where((w) => w.length > 4).take(2).join(' '),
    };
  }

  static List<Map<String, dynamic>> buscar(String q) {
    final t = q.toLowerCase();
    return [
      for (final d in documentos)
        if ('${d['titulo']} ${d['numero']}'.toLowerCase().contains(t) ||
            (t.contains('entrevista') && d['convocatoria_id'] == _c1))
          {...d, 'pagina': 1, 'texto': 'Extracto de ejemplo del documento ${d['numero']} donde aparece "$q".'},
    ];
  }
}
