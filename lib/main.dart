import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

// LÍNEA AGREGADA: carga una versión distinta según la plataforma.
// En web usa tts_sistema.dart (no toca dart:io).
// En Linux/Android usa tts_sistema_linux.dart (comandos del sistema).
// Así la app web sigue compilando.
import 'tts_sistema.dart' if (dart.library.io) 'tts_sistema_linux.dart';

void main() {
  runApp(const VisionAI());
}

class VisionAI extends StatelessWidget {
  const VisionAI({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Visión AI 2.0',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF7C6CFF),
        scaffoldBackgroundColor: const Color(0xFF070A16),
        fontFamily: 'Sans',
      ),
      home: const Asistente(),
    );
  }
}

enum Estado { reposo, escuchando, procesando, hablando }

class Asistente extends StatefulWidget {
  const Asistente({super.key});

  @override
  State<Asistente> createState() => _AsistenteState();
}

class _AsistenteState extends State<Asistente>
    with SingleTickerProviderStateMixin {
  final FlutterTts voz = FlutterTts();
  final stt.SpeechToText microfono = stt.SpeechToText();

  final TextEditingController texto = TextEditingController(
    text: 'Bienvenido a Visión AI. Estoy aquí para ayudarte.',
  );

  late AnimationController animacion;
  late Future<void> vozPreparada;

  Estado estado = Estado.reposo;

  String mensaje = 'Estoy aquí para ayudarte';
  String reconocido = '';
  String respuesta = '';
  String? idioma;

  // LÍNEA AGREGADA: guarda el aviso del motor de voz (web/Linux).
  String? avisoVoz;

  double intensidad = 0;
  bool disponible = false;
  bool iniciando = false;
  bool comandoProcesado = false;

  // LÍNEA AGREGADA: objeto que reproduce voz solo en Linux.
  // En web no hace nada; ahí se usa "voz" (flutter_tts).
  final TtsSistema _ttsSistema = TtsSistema();

  // LÍNEA AGREGADA: true únicamente si la app corre en Linux de escritorio.
  bool get _usaLinuxTts => _ttsSistema.esLinux;

  @override
  void initState() {
    super.initState();

    animacion = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();

    vozPreparada = configurarVoz();
  }

  void cambiarEstado(Estado nuevo, String informacion) {
    if (!mounted) return;
    setState(() {
      estado = nuevo;
      mensaje = informacion;
    });
  }

  Future<void> configurarVoz() async {
    // LÍNEA AGREGADA: si estamos en Linux, usa la voz del sistema.
    if (_usaLinuxTts) {
      // LÍNEA AGREGADA: revisa si existe spd-say o espeak-ng.
      final aviso = await _ttsSistema.preparar();
      if (!mounted) return;
      // LÍNEA AGREGADA: guarda el aviso para mostrarlo en pantalla.
      setState(() => avisoVoz = aviso);
      return;
    }

    // LÍNEA AGREGADA: try/catch para que un error de voz no rompa la app.
    try {
      await voz.setLanguage('es-ES');
      await voz.setSpeechRate(0.45);
      await voz.setVolume(1.0);
      await voz.setPitch(1.0);
      // LÍNEA AGREGADA: espera a que termine de hablar para cambiar el estado.
      await voz.awaitSpeakCompletion(true);

      voz.setStartHandler(() {
        cambiarEstado(Estado.hablando, 'Hablando contigo...');
      });

      voz.setCompletionHandler(() {
        // LÍNEA AGREGADA: solo vuelve a "reposo" si seguía hablando.
        if (estado == Estado.hablando) {
          cambiarEstado(Estado.reposo, 'Estoy aquí para ayudarte');
        }
      });

      voz.setCancelHandler(() {
        if (estado == Estado.hablando) {
          cambiarEstado(Estado.reposo, 'Lectura detenida');
        }
      });

      voz.setErrorHandler((error) {
        cambiarEstado(Estado.reposo, 'No fue posible reproducir la voz');
      });
    } catch (_) {
      // LÍNEAS AGREGADAS: si falla la voz, avisa en pantalla sin cerrar la app.
      if (!mounted) return;
      setState(() {
        avisoVoz = 'No se pudo inicializar el motor de voz';
      });
    }
  }

  Future<void> escucharUsuario() async {
    if (iniciando || estado != Estado.reposo) return;

    setState(() => iniciando = true);

    try {
      await vozPreparada;

      if (!disponible) {
        disponible = await microfono.initialize(
          onError: (error) {
            cambiarEstado(Estado.reposo, 'No se pudo reconocer la voz');
          },
          onStatus: (status) {
            if (status == 'done' &&
                estado == Estado.escuchando &&
                !comandoProcesado) {
              if (reconocido.trim().isNotEmpty) {
                procesarUnaVez(reconocido);
              } else {
                cambiarEstado(Estado.reposo, 'No escuché ninguna palabra');
              }
            }
          },
        );

        if (disponible) {
          final idiomas = await microfono.locales();
          for (final elemento in idiomas) {
            final codigo = elemento.localeId.replaceAll('_', '-').toLowerCase();
            if (codigo.startsWith('es')) {
              idioma = elemento.localeId;
              if (codigo == 'es-co') break;
            }
          }
        }
      }

      if (!disponible) {
        cambiarEstado(Estado.reposo, 'Micrófono no disponible');
        return;
      }

      if (!mounted) return;

      setState(() {
        reconocido = '';
        intensidad = 0;
        comandoProcesado = false;
      });

      cambiarEstado(Estado.escuchando, 'Te estoy escuchando...');

      await microfono.listen(
        localeId: idioma,
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
        onSoundLevelChange: (nivel) {
          if (!mounted) return;
          setState(() {
            intensidad = (nivel.abs() / 20).clamp(0.0, 1.0).toDouble();
          });
        },
        onResult: (resultado) {
          if (!mounted || estado != Estado.escuchando) return;
          setState(() {
            reconocido = resultado.recognizedWords;
          });

          if (resultado.finalResult) {
            procesarUnaVez(reconocido);
          }
        },
      );
    } catch (error) {
      cambiarEstado(Estado.reposo, 'Revisa los permisos del micrófono');
    } finally {
      if (mounted) {
        setState(() => iniciando = false);
      }
    }
  }

  Future<void> procesarUnaVez(String comando) async {
    if (comandoProcesado || estado != Estado.escuchando) return;

    comandoProcesado = true;
    cambiarEstado(Estado.procesando, 'Procesando tu solicitud...');
    await microfono.stop();

    if (!mounted || estado != Estado.procesando) return;
    await procesarComando(comando);
  }

  Future<void> procesarComando(String comando) async {
    String orden = comando.toLowerCase();
    orden = orden
        .replaceAll('á', 'a')
        .replaceAll('é', 'e')
        .replaceAll('í', 'i')
        .replaceAll('ó', 'o')
        .replaceAll('ú', 'u');

    String resultado;

    if (orden.contains('hola')) {
      resultado = 'Hola, soy Visión AI. ¿En qué puedo ayudarte?';
    } else if (orden.contains('hora')) {
      final ahora = DateTime.now();
      final minuto = ahora.minute.toString().padLeft(2, '0');
      resultado = 'Son las ${ahora.hour} horas y $minuto minutos.';
    } else if (orden.contains('fecha') || orden.contains('que dia')) {
      final ahora = DateTime.now();
      const meses = [
        'enero',
        'febrero',
        'marzo',
        'abril',
        'mayo',
        'junio',
        'julio',
        'agosto',
        'septiembre',
        'octubre',
        'noviembre',
        'diciembre',
      ];
      resultado =
          'Hoy es ${ahora.day} de ${meses[ahora.month - 1]} del año ${ahora.year}.';
    } else if (orden.contains('quien eres')) {
      resultado = 'Soy Visión AI, un asistente diseñado para facilitar la accesibilidad visual.';
    } else if (orden.contains('lee') || orden.contains('leer')) {
      resultado = texto.text.trim().isEmpty
          ? 'No hay ningún texto para leer.'
          : texto.text.trim();
    } else if (orden.contains('gracias')) {
      resultado = 'Con mucho gusto. Estoy aquí para ayudarte.';
    } else if (orden.contains('ayuda')) {
      resultado = 'Puedes preguntarme la hora, la fecha, quién soy o pedirme que lea un texto.';
    } else if (orden.contains('detente') || orden.contains('silencio')) {
      await detener();
      return;
    } else {
      resultado =
          'Escuché: $comando. Todavía no tengo una respuesta programada para esa solicitud.';
    }

    await hablar(resultado);
  }

  Future<void> hablar(String contenido) async {
    final textoLimpio = contenido.trim();
    if (textoLimpio.isEmpty) return;

    await vozPreparada;
    if (!mounted) return;

    setState(() {
      respuesta = textoLimpio;
    });

    cambiarEstado(Estado.hablando, 'Hablando contigo...');

    try {
      // LÍNEAS AGREGADAS: en Linux usa la voz del sistema y termina aquí.
      if (_usaLinuxTts) {
        await _hablarLinux(textoLimpio);
        return;
      }

      // LÍNEA AGREGADA: corta cualquier lectura anterior antes de hablar.
      await voz.stop();
      // LÍNEA CAMBIADA: guarda el resultado para saber si falló.
      final resultado = await voz.speak(textoLimpio);
      // LÍNEAS AGREGADAS: si el resultado es 0, la voz no se reprodujo.
      if (resultado == 0 && mounted && estado == Estado.hablando) {
        cambiarEstado(Estado.reposo, 'No se pudo reproducir la voz');
      }
    } catch (_) {
      if (!mounted) return;
      cambiarEstado(Estado.reposo, 'Error al reproducir la voz');
    }
  }

  // FUNCIÓN AGREGADA: reproduce voz únicamente en Linux.
  Future<void> _hablarLinux(String contenido) async {
    // LÍNEA AGREGADA: espera a que el comando de voz termine.
    final ok = await _ttsSistema.hablar(contenido);
    if (!mounted || estado != Estado.hablando) return;

    // LÍNEAS AGREGADAS: vuelve a "reposo" y avisa si funcionó o falló.
    cambiarEstado(
      Estado.reposo,
      ok ? 'Estoy aquí para ayudarte' : 'No se pudo reproducir la voz en Linux',
    );
  }

  Future<void> detener() async {
    comandoProcesado = true;
    // LÍNEA AGREGADA: detiene la voz del sistema si estamos en Linux.
    await _ttsSistema.detener();
    try {
      await microfono.cancel();
    } catch (_) {}
    try {
      await voz.stop();
    } catch (_) {}
    cambiarEstado(Estado.reposo, 'Estoy aquí para ayudarte');
  }

  @override
  void dispose() {
    animacion.dispose();
    texto.dispose();
    microfono.cancel();
    voz.stop();
    // LÍNEA AGREGADA: libera el proceso de voz de Linux al cerrar la pantalla.
    _ttsSistema.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ocupado = estado != Estado.reposo || iniciando;
    final temaEstado = _temaEstado(estado);

    return Scaffold(
      body: Stack(
        children: [
          // AGREGADO: fondo animado tipo aurora que cambia con el estado.
          Positioned.fill(child: _fondoAnimado(temaEstado.color)),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 620),
                  child: Column(
                    children: [
                      // AGREGADO: título y subtítulo de la app.
                      _encabezado(),
                      const SizedBox(height: 10),

                      // AGREGADO: chip que muestra el estado con color.
                      _chipEstado(temaEstado),
                      const SizedBox(height: 8),

                      // AGREGADO: esfera animada (no la lee el lector de pantalla).
                      ExcludeSemantics(
                        child: AnimatedBuilder(
                          animation: animacion,
                          builder: (context, child) {
                            return CustomPaint(
                              // AGREGADO: esfera más grande (antes 300).
                              size: const Size(340, 340),
                              painter: EsferaPainter(
                                animacion.value,
                                estado,
                                intensidad,
                              ),
                            );
                          },
                        ),
                      ),

                      // AGREGADO: mensaje grande y accesible del estado actual.
                      Semantics(
                        liveRegion: true,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 250),
                          child: Text(
                            mensaje,
                            key: ValueKey(mensaje),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                              letterSpacing: 0.2,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _subtituloEstado(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          color: Colors.white.withOpacity(0.72),
                          letterSpacing: 0.4,
                        ),
                      ),
                      // AGREGADO: aviso de qué motor de voz se está usando.
                      if (avisoVoz != null) ...[
                        const SizedBox(height: 14),
                        _avisoSistema(avisoVoz!),
                      ],
                      const SizedBox(height: 22),

                      // AGREGADO: botones para hablar, silenciar y limpiar.
                      _panelAcciones(ocupado, temaEstado),
                      const SizedBox(height: 18),

                      // AGREGADO: caja de texto para leer en voz alta.
                      _panelTexto(ocupado),
                      const SizedBox(height: 18),

                      // AGREGADO: resultados (lo que dijo el usuario y la respuesta).
                      if (reconocido.isNotEmpty)
                        tarjetaInfo(
                          titulo: 'Tú dijiste',
                          contenido: reconocido,
                          icono: Icons.person_rounded,
                          color: const Color(0xFF7BDFF2),
                        ),
                      if (respuesta.isNotEmpty)
                        tarjetaInfo(
                          titulo: 'Visión AI respondió',
                          contenido: respuesta,
                          icono: Icons.auto_awesome_rounded,
                          color: const Color(0xFFB8A7FF),
                        ),
                      const SizedBox(height: 10),
                      Text(
                        'TECNOLOGÍA SIN BARRERAS',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.45),
                          letterSpacing: 3,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // AGREGADO: título superior de la app.
  Widget _encabezado() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.06),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withOpacity(0.08)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: const BoxDecoration(
                  color: Color(0xFF7CF7D4),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                'Asistente de accesibilidad',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.82),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // AGREGADO: título con degradado animado (brillo que se mueve).
        _tituloGradiente(),
        const SizedBox(height: 8),
        Text(
          'Escucha, responde y te acompaña',
          style: TextStyle(
            color: Colors.white.withOpacity(0.68),
            fontSize: 14,
            letterSpacing: 0.6,
          ),
        ),
      ],
    );
  }

  // AGREGADO: panel con los botones principales.
  Widget _panelAcciones(bool ocupado, _EstadoTema temaEstado) {
    // AGREGADO: true cuando el micrófono está escuchando.
    final escuchando = estado == Estado.escuchando;
    return _tarjetaVidrio(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.graphic_eq_rounded, color: temaEstado.color),
              const SizedBox(width: 10),
              const Text(
                'Control por voz',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              // AGREGADO: el mismo botón habla o detiene la escucha.
              onPressed: (ocupado && !escuchando)
                  ? null
                  : (escuchando ? detener : escucharUsuario),
              // AGREGADO: cambia el icono según el estado.
              icon: Icon(
                escuchando ? Icons.stop_circle_rounded : Icons.mic_rounded,
                size: 28,
              ),
              // AGREGADO: cambia el texto según el estado.
              label: Text(
                escuchando ? 'Detener escucha' : 'Hablar con Visión AI',
              ),
              style: ElevatedButton.styleFrom(
                // AGREGADO: rosa al escuchar, morado al hablar.
                backgroundColor: escuchando
                    ? const Color(0xFFEA6C8B)
                    : const Color(0xFF6C5CE7),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.white.withOpacity(0.08),
                disabledForegroundColor: Colors.white38,
                minimumSize: const Size.fromHeight(60),
                elevation: 0,
                shadowColor: Colors.transparent,
                textStyle: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  // AGREGADO: solo se activa mientras la app está hablando.
                  onPressed: estado == Estado.hablando ? detener : null,
                  icon: const Icon(Icons.volume_off_rounded),
                  label: const Text('Silenciar voz'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white30,
                    side: BorderSide(color: Colors.white.withOpacity(0.14)),
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  // AGREGADO: borra el texto reconocido y la respuesta.
                  onPressed: () {
                    setState(() {
                      reconocido = '';
                      respuesta = '';
                    });
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Limpiar'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withOpacity(0.14)),
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // AGREGADO: panel para escribir un texto y escucharlo.
  Widget _panelTexto(bool ocupado) {
    return _tarjetaVidrio(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.edit_note_rounded, color: Color(0xFF8BE7FF)),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Lector de texto',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                'Escribe y pulsa leer',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.45),
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // AGREGADO: caja donde el usuario escribe el texto a leer.
          TextField(
            controller: texto,
            minLines: 3,
            maxLines: 5,
            style: const TextStyle(fontSize: 18, height: 1.35),
            decoration: InputDecoration(
              hintText: 'Escribe aquí el texto que quieres escuchar...',
              hintStyle: TextStyle(color: Colors.white.withOpacity(0.28)),
              filled: true,
              fillColor: Colors.white.withOpacity(0.05),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 16,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.08)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide(color: Colors.white.withOpacity(0.10)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: const BorderSide(
                  color: Color(0xFF8B7CFF),
                  width: 1.4,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              // AGREGADO: lee en voz alta el texto escrito.
              onPressed: ocupado ? null : () => hablar(texto.text),
              icon: const Icon(Icons.volume_up_rounded),
              label: const Text('Leer texto en voz alta'),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2E335F),
                foregroundColor: Colors.white,
                disabledBackgroundColor: Colors.white.withOpacity(0.08),
                minimumSize: const Size.fromHeight(54),
                textStyle: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: Colors.white.withOpacity(0.08)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // AGREGADO: estilo de tarjeta semitransparente ("vidrio").
  Widget _tarjetaVidrio({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.10)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: child,
    );
  }

  // AGREGADO: tarjeta para mostrar lo que dijo el usuario o la respuesta.
  Widget tarjetaInfo({
    required String titulo,
    required String contenido,
    required IconData icono,
    required Color color,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.055),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color.withOpacity(0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: color.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icono, color: color, size: 20),
              ),
              const SizedBox(width: 10),
              Text(
                titulo,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: color,
                  fontSize: 14,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(contenido, style: const TextStyle(fontSize: 18, height: 1.35)),
        ],
      ),
    );
  }

  // AGREGADO: chip de estado ("Listo", "Escuchando", etc.).
  Widget _chipEstado(_EstadoTema temaEstado) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: temaEstado.color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: temaEstado.color.withOpacity(0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(temaEstado.icono, size: 18, color: temaEstado.color),
          const SizedBox(width: 8),
          Text(
            temaEstado.nombre,
            style: TextStyle(
              color: temaEstado.color,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  // AGREGADO: aviso informativo (por ejemplo, qué motor de voz está activo).
  Widget _avisoSistema(String textoAviso) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: Colors.white.withOpacity(0.72),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              textoAviso,
              style: TextStyle(
                color: Colors.white.withOpacity(0.72),
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // AGREGADO: fondo animado tipo aurora (se mueve y cambia de color).
  Widget _fondoAnimado(Color acento) {
    // AGREGADO: se redibuja junto con la animación de la esfera.
    return AnimatedBuilder(
      animation: animacion,
      builder: (context, child) {
        // AGREGADO: tiempo en radianes para mover las luces.
        final t = animacion.value * 2 * math.pi;
        // AGREGADO: desplazamiento horizontal suave del primer halo.
        final moverX = math.sin(t) * 55;
        // AGREGADO: desplazamiento vertical suave del segundo halo.
        final moverY = math.cos(t * 0.8) * 40;

        // AGREGADO: capas que forman el fondo.
        return Stack(
          fit: StackFit.expand,
          children: [
            // AGREGADO: base oscura del fondo.
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0B1233),
                    Color(0xFF060A17),
                    Color(0xFF0A0F22),
                  ],
                ),
              ),
            ),
            // AGREGADO: halo del color del estado, en movimiento.
            Positioned(
              // AGREGADO: posición inicial más el movimiento calculado.
              top: -170 + moverY,
              left: -140 + moverX,
              // AGREGADO: mancha grande con el color del estado actual.
              child: _mancha(acento, 520),
            ),
            // AGREGADO: segundo halo celeste, en movimiento opuesto.
            Positioned(
              // AGREGADO: se mueve al contrario que el primero.
              bottom: -200 - moverY,
              right: -160 - moverX,
              // AGREGADO: mancha celeste fija de 500 px.
              child: _mancha(const Color(0xFF2BC8D4), 500),
            ),
            // AGREGADO: brillo central detrás de la esfera.
            Positioned(
              top: 120,
              left: 0,
              right: 0,
              // AGREGADO: mancha centrada con el color del estado.
              child: Center(child: _mancha(acento, 400)),
            ),
          ],
        );
      },
    );
  }

  // AGREGADO: mancha circular difuminada que forma la aurora.
  Widget _mancha(Color color, double tamano) {
    // AGREGADO: no bloquea los toques del usuario.
    return IgnorePointer(
      child: Container(
        // AGREGADO: tamaño de la mancha.
        width: tamano,
        height: tamano,
        decoration: BoxDecoration(
          // AGREGADO: forma circular.
          shape: BoxShape.circle,
          // AGREGADO: degradado que se desvanece hacia los bordes.
          gradient: RadialGradient(
            colors: [
              // AGREGADO: centro con más intensidad.
              color.withValues(alpha: 0.32),
              // AGREGADO: zona intermedia suave.
              color.withValues(alpha: 0.10),
              // AGREGADO: borde transparente.
              Colors.transparent,
            ],
            // AGREGADO: dónde termina cada color.
            stops: const [0.0, 0.5, 1.0],
          ),
        ),
      ),
    );
  }

  // AGREGADO: título con degradado que se desplaza lentamente.
  Widget _tituloGradiente() {
    // AGREGADO: se redibuja con la animación para mover el brillo.
    return AnimatedBuilder(
      animation: animacion,
      builder: (context, child) {
        // AGREGADO: valor entre -1 y 1 para desplazar el degradado.
        final desplazamiento = math.sin(animacion.value * 2 * math.pi);
        // AGREGADO: pinta el degradado solo dentro de las letras.
        return ShaderMask(
          // AGREGADO: usa el degradado como color del texto.
          blendMode: BlendMode.srcIn,
          // AGREGADO: crea el degradado sobre el tamaño del título.
          shaderCallback: (bounds) {
            return LinearGradient(
              // AGREGADO: inicio y fin se mueven con el desplazamiento.
              begin: Alignment(-1.5 + desplazamiento, 0),
              end: Alignment(1.5 + desplazamiento, 0),
              // AGREGADO: colores lila y celeste del brillo.
              colors: const [
                Color(0xFFE3D9FF),
                Color(0xFF9C8CFF),
                Color(0xFF7CE7F6),
                Color(0xFF9C8CFF),
                Color(0xFFE3D9FF),
              ],
            ).createShader(bounds);
          },
          // AGREGADO: el texto que recibe el degradado.
          child: child,
        );
      },
      // AGREGADO: texto fijo; solo cambia el degradado encima.
      child: const Text(
        'VISIÓN AI',
        style: TextStyle(
          fontSize: 40,
          fontWeight: FontWeight.w800,
          letterSpacing: 7,
          height: 1,
        ),
      ),
    );
  }

  // AGREGADO: texto pequeño que acompaña al mensaje principal.
  String _subtituloEstado() {
    switch (estado) {
      case Estado.escuchando:
        return 'Habla con naturalidad, te estoy escuchando.';
      case Estado.procesando:
        return 'Un momento, estoy interpretando tu mensaje.';
      case Estado.hablando:
        return 'Puedes detener la lectura cuando quieras.';
      case Estado.reposo:
        return 'Accesibilidad clara, simple y cómoda.';
    }
  }

  // AGREGADO: color e icono que representan cada estado.
  _EstadoTema _temaEstado(Estado estadoActual) {
    switch (estadoActual) {
      case Estado.escuchando:
        return const _EstadoTema(
          nombre: 'Escuchando',
          color: Color(0xFF7CE7F6),
          icono: Icons.hearing_rounded,
        );
      case Estado.procesando:
        return const _EstadoTema(
          nombre: 'Procesando',
          color: Color(0xFFC9A7FF),
          icono: Icons.psychology_rounded,
        );
      case Estado.hablando:
        return const _EstadoTema(
          nombre: 'Hablando',
          color: Color(0xFF7EF2C4),
          icono: Icons.volume_up_rounded,
        );
      case Estado.reposo:
        return const _EstadoTema(
          nombre: 'Listo',
          color: Color(0xFF9EA8FF),
          icono: Icons.brightness_2_rounded,
        );
    }
  }
}

class _EstadoTema {
  final String nombre;
  final Color color;
  final IconData icono;

  const _EstadoTema({
    required this.nombre,
    required this.color,
    required this.icono,
  });
}

// AGREGADO: esfera animada que cambia según el estado y el micrófono.
class EsferaPainter extends CustomPainter {
  final double tiempo;
  final Estado estado;
  final double intensidad;

  EsferaPainter(this.tiempo, this.estado, this.intensidad);

  @override
  void paint(Canvas canvas, Size size) {
    final centro = Offset(size.width / 2, size.height / 2);
    final t = tiempo * 2 * math.pi;

    double amplitud;
    double tono;
    switch (estado) {
      case Estado.escuchando:
        amplitud = 10 + intensidad * 14;
        tono = 190;
        break;
      case Estado.procesando:
        amplitud = 12;
        tono = 280;
        break;
      case Estado.hablando:
        amplitud = 20;
        tono = 160;
        break;
      case Estado.reposo:
        amplitud = 4.5;
        tono = 235;
        break;
    }

    final radio = size.shortestSide * 0.27 + amplitud * math.sin(t * 4.2);
    final colorBase = HSVColor.fromAHSV(1, tono, 0.75, 1).toColor();

    final brilloExterior = Paint()
      ..shader =
          RadialGradient(
            colors: [
              colorBase.withOpacity(0.35),
              colorBase.withOpacity(0.12),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(
            Rect.fromCircle(center: centro, radius: size.shortestSide / 2),
          );
    canvas.drawCircle(centro, size.shortestSide / 2, brilloExterior);

    final halo = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withOpacity(0.25),
          colorBase.withOpacity(0.20),
          Colors.transparent,
        ],
      ).createShader(Rect.fromCircle(center: centro, radius: radio * 1.8));
    canvas.drawCircle(centro, radio * 1.5, halo);

    final nucleo = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withOpacity(0.72),
          colorBase.withOpacity(0.55),
          const Color(0xFF1A1440).withOpacity(0.0),
        ],
        stops: const [0.0, 0.35, 1.0],
      ).createShader(Rect.fromCircle(center: centro, radius: radio));
    canvas.drawCircle(centro, radio * 0.95, nucleo);

    for (int i = 0; i < 28; i++) {
      final path = Path();
      final color = HSVColor.fromAHSV(
        0.55 - (i * 0.008),
        (tono + i * 3.2 + 20 * math.sin(t)) % 360,
        0.78,
        1,
      ).toColor();

      final pincel = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = i % 4 == 0 ? 1.8 : 1.2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6);

      for (int j = 0; j <= 180; j++) {
        final angulo = j / 180 * 2 * math.pi;
        final onda =
            radio +
            i * 0.72 +
            amplitud * math.sin(angulo * 3 + t * 2 + i * 0.18) +
            5 * math.cos(angulo * 5 - t * 2.6);

        final x = centro.dx + onda * math.cos(angulo);
        final y = centro.dy + onda * math.sin(angulo) * 0.92;
        if (j == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      path.close();
      canvas.drawPath(path, pincel);
    }

    // Anillo interno suave para dar profundidad.
    final anillo = Paint()
      ..color = Colors.white.withOpacity(0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawCircle(centro, radio * 0.78, anillo);
  }

  @override
  bool shouldRepaint(covariant EsferaPainter oldDelegate) {
    return oldDelegate.tiempo != tiempo ||
        oldDelegate.estado != estado ||
        oldDelegate.intensidad != intensidad;
  }
}
