// ============================================================
// VOZ PARA WEB (Y PLATAFORMAS SIN LINUX)
// ============================================================
//
// En el navegador, la voz la maneja flutter_tts usando la API de
// voz del navegador. Por eso esta clase no hace nada especial:
// solo existe para que main.dart compile igual en web y en Linux.
//
// Este archivo NO importa dart:io, así que la versión web funciona.
// ============================================================

class TtsSistema {
  // En web nunca usamos la voz del sistema Linux.
  bool get esLinux => false;

  // En web no hay que preparar nada: flutter_tts se encarga.
  Future<String?> preparar() async => null;

  // Devuelve false para indicar que main.dart debe usar flutter_tts.
  Future<bool> hablar(String texto) async => false;

  // En web no hay proceso del sistema que detener.
  Future<void> detener() async {}

  // No hay nada que liberar.
  void dispose() {}
}
