// ============================================================
// VOZ PARA LINUX DE ESCRITORIO
// ============================================================
//
// flutter_tts NO soporta Linux de escritorio, así que aquí usamos
// los comandos de voz que ya trae Fedora:
//
//   1. spd-say    (speech-dispatcher)  -> opción principal
//   2. espeak-ng                       -> respaldo
//
// Este archivo SOLO se carga en plataformas con dart:io (Linux,
// Android, etc.). En web se usa tts_sistema.dart y este archivo
// nunca se importa, por eso la versión web no se rompe.
// ============================================================

import 'dart:io';

class TtsSistema {
  // true solo si el sistema operativo es Linux.
  bool get esLinux => Platform.isLinux;

  // Proceso de voz que se está ejecutando (para poder detenerlo).
  Process? _proceso;

  // Número de "sesión": sirve para ignorar procesos viejos cuando
  // el usuario detiene la voz y empieza otra lectura.
  int _sesion = 0;

  // Revisa qué motor de voz existe en el sistema.
  // Devuelve un texto para mostrar en pantalla, o null si no es Linux.
  Future<String?> preparar() async {
    if (!Platform.isLinux) return null;

    if (await _existe('spd-say')) {
      return 'Voz del sistema activa (speech-dispatcher)';
    }
    if (await _existe('espeak-ng')) {
      return 'Voz del sistema activa (espeak-ng)';
    }
    return 'No encontré motor de voz. Instala: sudo dnf install speech-dispatcher espeak-ng';
  }

  // Lee un texto en voz alta.
  // Devuelve true si terminó bien; false si falló o se canceló.
  Future<bool> hablar(String texto) async {
    if (!Platform.isLinux) return false;

    // Corta cualquier lectura anterior antes de empezar.
    await detener(silencioso: true);
    final sesion = ++_sesion;

    final usaSpd = await _existe('spd-say');

    // spd-say:
    //   -l es   -> idioma español
    //   -r -10  -> velocidad un poco más lenta
    //   -p 0    -> tono normal
    //   -w      -> esperar a que termine de hablar
    final proceso = usaSpd
        ? await Process.start('spd-say', [
            '-l',
            'es',
            '-r',
            '-10',
            '-p',
            '0',
            '-w',
            '--',
            texto,
          ])
        // espeak-ng:
        //   -v es   -> voz en español
        //   -s 150  -> velocidad
        : await Process.start('espeak-ng', [
            '-v',
            'es',
            '-s',
            '150',
            '--',
            texto,
          ]);

    _proceso = proceso;
    final codigo = await proceso.exitCode;

    // Si mientras hablaba se inició otra lectura o se detuvo, no
    // actualizamos el estado (la sesión ya no coincide).
    if (sesion != _sesion) return false;

    _proceso = null;
    return codigo == 0;
  }

  // Detiene la voz actual.
  // silencioso: true cuando solo queremos cortar antes de hablar de nuevo.
  Future<void> detener({bool silencioso = false}) async {
    _sesion++;
    final proceso = _proceso;
    _proceso = null;

    if (proceso != null) {
      try {
        proceso.kill();
      } catch (_) {}
    }

    // "-C" cancela todos los mensajes en cola de speech-dispatcher.
    if (!silencioso && Platform.isLinux) {
      try {
        await Process.run('spd-say', ['-C']);
      } catch (_) {}
    }
  }

  // Libera el proceso de voz cuando se cierra la pantalla.
  void dispose() {
    final proceso = _proceso;
    _proceso = null;
    if (proceso != null) {
      try {
        proceso.kill();
      } catch (_) {}
    }
  }

  // Comprueba si un comando existe en el sistema.
  // Se usa runSync (síncrono) para no dejar procesos pendientes al iniciar.
  Future<bool> _existe(String comando) async {
    try {
      final resultado = Process.runSync('which', [comando]);
      return resultado.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
