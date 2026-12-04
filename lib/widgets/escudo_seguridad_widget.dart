import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:animated_emoji/animated_emoji.dart';
import 'conversation_status_indicator.dart';
import 'rewarded_ad_prueba.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'modal_escudo_uber.dart'; // 🔥 NUEVO
import 'package:firebase_auth/firebase_auth.dart';

class EscudoSeguridadWidget extends StatefulWidget {
  final ConversationStatus? emojiDesdeEstado; // 🔥 NUEVO
  final ConversationStatus estado;
  final bool isActive;
  final bool videoVistoInicial; // 🔥 NUEVO
  final VoidCallback onToggle;
  final VoidCallback onAdCompleted;
  final VoidCallback onInfoTap;
  final bool infoCompacta;
  final VoidCallback? onCerrarTrato;        // 🔥 NUEVO
  final VoidCallback? onProponerEncuentro;  // 🔥 NUEVO
  final VoidCallback? onCancelarTrato;      // 🔥 NUEVO: cancelar el encuentro ya cerrado
  final bool hayPropuestaAceptada;
  final bool hayPropuestaPendiente;          // 🔥 NUEVO: oculta "Proponer encuentro"
  final bool tratoCerrado;                  // 🔥 NUEVO: si el trato ya está cerrado

  const EscudoSeguridadWidget({
    this.emojiDesdeEstado, // 🔥 NUEVO
    super.key,
    required this.estado,
    required this.isActive,
    this.videoVistoInicial = false, // 🔥 NUEVO
    required this.onToggle,
    required this.onAdCompleted,
    required this.onInfoTap,
    this.infoCompacta = false,
    this.onCerrarTrato,        // 🔥 NUEVO
    this.onProponerEncuentro,  // 🔥 NUEVO
    this.onCancelarTrato,      // 🔥 NUEVO
    this.hayPropuestaAceptada = false,
    this.hayPropuestaPendiente = false, // 🔥 NUEVO
    this.tratoCerrado = false,         // 🔥 NUEVO
  });

  @override
  State<EscudoSeguridadWidget> createState() => _EscudoSeguridadWidgetState();
}

class _EscudoSeguridadWidgetState extends State<EscudoSeguridadWidget>
    with TickerProviderStateMixin {
  // 🔥 ANIMACIÓN DE REBOTE AL TOCAR EL ESCUDO
  late AnimationController _reboteController;
  late Animation<double> _reboteAnim;

  // 🔥 REPRODUCTOR PARA EL SONIDO DEL ESCUDO
  final AudioPlayer _uiSoundPlayer = AudioPlayer();
  final List<AnimatedEmoji> _emojis = const [
    AnimatedEmoji(AnimatedEmojis.joy, size: 42, repeat: true),          // 0: good
    AnimatedEmoji(AnimatedEmojis.smile, size: 42, repeat: true),        // 1: neutral
    AnimatedEmoji(AnimatedEmojis.heartEyes, size: 42, repeat: true),    // 2: (sin uso)
    AnimatedEmoji(AnimatedEmojis.sad, size: 42, repeat: true),          // 3: warning
    AnimatedEmoji(AnimatedEmojis.angry, size: 42, repeat: true),        // 4: danger
    AnimatedEmoji(AnimatedEmojis.dottedLineFace, size: 42, repeat: true), // 5: apagado
  ];

  // int _indiceEmoji = 0; // 🔥 Ya no se usa
  Timer? _timerEmoji;
  final bool _emojiVisible = true;
  final int _contadorCiclo = 0;      // 🔥 Cuenta cuántos "toggles" van
  final bool _enEspera = false;      // 🔥 Si está en los 15 segundos de espera
  final int _contadorEspera = 0;     // 🔥 Cuenta los 15 segundos

  // 🔥 EMOJI ESTÁTICO (para cuando no está animado)
  // Lo generamos con el mismo emoji pero sin animación
  // (usaremos Opacity para "pausar" visualmente)

  // 🔥 EL EMOJI DEPENDE DEL ESTADO QUE VIENE DEL PADRE
  int get _indiceEmojiSegunEstado {
    switch (widget.emojiDesdeEstado ?? widget.estado) {
      case ConversationStatus.good:
        return 0; // 😂 joy
      case ConversationStatus.warning:
        return 3; // 😢 sad (precaución)
      case ConversationStatus.danger:
        return 4; // 😡 angry (peligro)
      case ConversationStatus.neutral:
      default:
        return 1; // 🙂 smile
    }
  }

  late bool _videoVisto;

  // 🔥 Controllers para los efectos
  late AnimationController _ondasController;
  late AnimationController _destellosController;
  late AnimationController _vibracionController;

  @override
  void initState() {
    super.initState();
    // 🔥 NUEVO: Leer el estado inicial
    _videoVisto = widget.videoVistoInicial;
    print('>>> 🛡️ Escudo initState - videoVistoInicial: ${widget.videoVistoInicial}');


    // Controladores para efectos
    _ondasController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    _destellosController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    )..repeat();

    _vibracionController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
    )..repeat(reverse: true);

    // 🔥 REBOTE: sube y baja rápido
    _reboteController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _reboteAnim = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 1.25), weight: 40),
      TweenSequenceItem(tween: Tween(begin: 1.25, end: 0.92), weight: 30),
      TweenSequenceItem(tween: Tween(begin: 0.92, end: 1.0), weight: 30),
    ]).animate(CurvedAnimation(
      parent: _reboteController,
      curve: Curves.easeOut,
    ));
  }

  @override
  void didUpdateWidget(covariant EscudoSeguridadWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    print('>>> 🛡️ didUpdateWidget - old: ${oldWidget.videoVistoInicial}, new: ${widget.videoVistoInicial}');
    // 🔥 Si el estado del video cambió desde el padre, actualizar
    if (widget.videoVistoInicial != oldWidget.videoVistoInicial) {
      setState(() {
        _videoVisto = widget.videoVistoInicial;
      });
      print('>>> 🛡️ _videoVisto actualizado a: $_videoVisto');
    }
  }

  @override
  void dispose() {
    // _timerEmoji?.cancel(); // 🔥 Ya no se usa
    _uiSoundPlayer.dispose();
    _reboteController.dispose();
    _ondasController.dispose();
    _destellosController.dispose();
    _vibracionController.dispose();
    super.dispose();
  }

  // 🔥 MODAL DE ANUNCIO - ESTILO UBER CON 3 PASOS
  void _mostrarModalAnuncio() {
    final PageController pageController = PageController();
    int paginaActual = 0;
    bool noMostrarMas = false;

    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.85),
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Dialog(
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 30),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: double.infinity,
                  height: 620,
                  color: Colors.white,
                  child: Stack(
                    children: [
                      // 🔥 CONTENIDO
                      Column(
                        children: [
                          // 🔥 CONTENIDO PAGINADO
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 40),
                              child: PageView(
                                controller: pageController,
                                onPageChanged: (index) {
                                  setDialogState(() {
                                    paginaActual = index;
                                  });
                                },
                                children: [
                                _buildPaso(
                                  imagen: 'assets/images/escudo/paso1.jpg',
                                  titulo: 'Bloqueo de enlaces y teléfonos',
                                  descripcion:
                                      'Detectamos y bloqueamos automáticamente números de teléfono y enlaces externos en los mensajes. Así evitamos que compartas datos de contacto fuera de la app y reduces el riesgo de fraudes o estafas.',
                                ),
                                _buildPaso(
                                  imagen: 'assets/images/escudo/paso2.jpg',
                                  titulo: 'Seguimiento GPS',
                                  descripcion:
                                      'El día del encuentro activamos el GPS para confirmar que ambos llegaron al lugar acordado. Si alguien llega tarde o no aparece, queda registrado y puede ser sancionado según las reglas de MiMarketplace.',
                                ),
                                _buildPaso(
                                  imagen: 'assets/images/escudo/paso3.jpg',
                                  titulo: 'Reconocimiento facial',
                                  descripcion:
                                      'Antes de abrir el chat del encuentro, verificamos tu identidad con reconocimiento facial. Así confirmamos que sos vos y evitamos que alguien más use tu cuenta.',
                                ),
                                ],
                              ),
                            ),
                          ),

                          // 🔥 INDICADOR DE PÁGINA
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(3, (i) {
                                return AnimatedContainer(
                                  duration: const Duration(milliseconds: 250),
                                  margin:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  width: paginaActual == i ? 20 : 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: paginaActual == i
                                        ? Colors.black
                                        : Colors.grey.shade300,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                );
                              }),
                            ),
                          ),

                          // 🔥 CHECKBOX "NO MOSTRAR MÁS"
                          if (paginaActual == 2)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: Checkbox(
                                      value: noMostrarMas,
                                      onChanged: (value) {
                                        setDialogState(() {
                                          noMostrarMas = value ?? false;
                                        });
                                      },
                                      activeColor: Colors.black,
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(4),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  const Expanded(
                                    child: Text(
                                      'No mostrar más',
                                      style: TextStyle(
                                        fontSize: 14,
                                        color: Colors.black87,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                          // 🔥 BOTÓN PRINCIPAL
                          Padding(
                            padding:
                                const EdgeInsets.fromLTRB(24, 0, 24, 24),
                            child: SizedBox(
                              width: double.infinity,
                              height: 50,
                              child: ElevatedButton(
                                onPressed: () async {
                                  if (paginaActual < 2) {
                                    pageController.nextPage(
                                      duration: const Duration(
                                          milliseconds: 300),
                                      curve: Curves.easeInOut,
                                    );
                                  } else {
                                    if (noMostrarMas) {
                                      final prefs =
                                          await SharedPreferences.getInstance();
                                      await prefs.setBool(
                                          'escudo_no_mostrar_mas', true);
                                    }
                                    if (dialogContext.mounted) {
                                      Navigator.pop(dialogContext);
                                    }
                                    _verAnuncioYActivar();
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.black,
                                  foregroundColor: Colors.white,
                                  elevation: 0,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                child: Text(
                                  paginaActual < 2
                                      ? 'Siguiente'
                                      : (FirebaseAuth.instance.currentUser?.email?.trim().toLowerCase() == 'universo3dcr@gmail.com'
                                          ? 'Iniciar'
                                          : 'Ver video'),
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      // 🔥 BOTÓN X FLOTANDO ARRIBA A LA DERECHA
                      Positioned(
                        top: 12,
                        right: 12,
                        child: GestureDetector(
                          onTap: () => Navigator.pop(dialogContext),
                          child: Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.2),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                            child: Icon(
                              Icons.close,
                              size: 18,
                              color: Colors.grey.shade800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  // 🔥 PÁGINA DEL PASO ESTILO UBER CON IMAGEN
  Widget _buildPaso({
    required String imagen,
    required String titulo,
    required String descripcion,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        // 🔥 IMAGEN FULL WIDTH ARRIBA
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.asset(
            imagen,
            width: double.infinity,
            height: 200,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Container(
              width: double.infinity,
              height: 200,
              color: Colors.grey.shade200,
              child: Icon(
                Icons.image_not_supported,
                size: 48,
                color: Colors.grey.shade500,
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        // 🔥 TÍTULO ESTILO UBER
        Text(
          titulo,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: Colors.black,
            letterSpacing: -0.3,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 16),
        // 🔥 DESCRIPCIÓN ESTILO UBER
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            descripcion,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 15,
              height: 1.5,
              color: Colors.grey.shade700,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFuncionItem(
    IconData icono,
    String titulo,
    String descripcion,
    Color color,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icono, color: color, size: 16),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(titulo,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold)),
              Text(descripcion,
                  style: TextStyle(
                      fontSize: 11, color: Colors.grey.shade600)),
            ],
          ),
        ),
      ],
    );
  }

  void _verAnuncioYActivar() {
  if (FirebaseAuth.instance.currentUser?.email?.trim().toLowerCase() == 'universo3dcr@gmail.com') {
    setState(() => _videoVisto = true);
    widget.onAdCompleted();
    return;
  }
    if (!RewardedAdManager.isAdLoaded) {
      RewardedAdManager.loadRewardedAd();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('⏳ Cargando anuncio... espera un momento'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    RewardedAdManager.showRewardedAd(
      onRewarded: () {
        setState(() {
          _videoVisto = true;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('✅ Escudo activado correctamente'),
            backgroundColor: Colors.green,
          ),
        );
        widget.onAdCompleted();
      },
      onDismissed: () {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('❌ Debes ver el anuncio completo para activar el Escudo'),
            backgroundColor: Colors.red,
          ),
        );
      },
    );
  }

  // 🔥 CONSTRUIR EL EFECTO SEGÚN EL EMOJI ACTUAL
  Widget _buildEfectoAura(Color color) {
    switch (_indiceEmojiSegunEstado) {
      case 0: // joy → Destellos girando
        return _buildDestellos(color);
      case 1: // smile → Ondas expansivas
        return _buildOndas(color);
      case 3: // sad → Ondas expansivas
        return _buildOndas(color);
      case 4: // angry → Destellos girando (más agresivo)
        return _buildDestellos(color);
      default:
        return _buildOndas(color);
    }
  }

  // 🔥 ONDAS EXPANSIVAS
  Widget _buildOndas(Color color) {
    return AnimatedBuilder(
      animation: _ondasController,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: [
            _buildOnda(progreso: _ondasController.value, color: color),
            _buildOnda(
              progreso: (_ondasController.value + 0.5) % 1.0,
              color: color,
            ),
          ],
        );
      },
    );
  }

  Widget _buildOnda({required double progreso, required Color color}) {
    final double tamano = 64 + (88 - 64) * progreso;
    final double opacidad = (1.0 - progreso) * 0.6;
    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: color.withValues(alpha: opacidad),
          width: 2.5,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: opacidad * 0.5),
            blurRadius: 12,
            spreadRadius: 2,
          ),
        ],
      ),
    );
  }

  // 🔥 ARO DISCONTINUO GIRANDO (3 ARCOS IGUALES)
  Widget _buildDestellos(Color color) {
    return AnimatedBuilder(
      animation: _destellosController,
      builder: (context, child) {
        return Transform.rotate(
          angle: _destellosController.value * 2 * math.pi,
          child: CustomPaint(
            size: const Size(64, 64),
            painter: _AroDiscontinuoPainter(color: color),
          ),
        );
      },
    );
  }

  // 🔥 CORAZONES FLOTANDO
  Widget _buildCorazones(Color color) {
    return AnimatedBuilder(
      animation: _destellosController,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: List.generate(4, (i) {
            final progreso = (_destellosController.value + i * 0.25) % 1.0;
            final y = -30 * (1 - progreso);
            final opacidad = math.sin(progreso * math.pi);
            final x = math.sin(progreso * math.pi * 2 + i) * 15;
            return Transform.translate(
              offset: Offset(x, y),
              child: Icon(
                Icons.favorite,
                color: Colors.pinkAccent.withValues(alpha: opacidad),
                size: 14,
              ),
            );
          }),
        );
      },
    );
  }

  // 🔥 ZZZ FLOTANDO
  Widget _buildZzz(Color color) {
    return AnimatedBuilder(
      animation: _destellosController,
      builder: (context, child) {
        return Stack(
          alignment: Alignment.center,
          children: List.generate(3, (i) {
            final progreso = (_destellosController.value + i * 0.33) % 1.0;
            final y = -40 * progreso;
            final x = 20 * progreso;
            final opacidad = (1 - progreso) * 0.8;
            return Transform.translate(
              offset: Offset(x, y),
              child: Text(
                'Z',
                style: TextStyle(
                  color: Colors.lightBlueAccent.withValues(alpha: opacidad),
                  fontSize: 16 + i * 4,
                  fontWeight: FontWeight.bold,
                ),
              ),
            );
          }),
        );
      },
    );
  }

  // 🔥 EMOJI ESTÁTICO SEGÚN EL ESTADO
  String _emojiEstatico(int indice) {
    switch (indice) {
      case 0:
        return '😂'; // good
      case 3:
        return '😢'; // warning
      case 4:
        return '😡'; // danger
      case 1:
      default:
        return '🙂'; // neutral
    }
  }

  // 🔥 ACCIONES CUANDO EL ESCUDO ESTÁ EN ON
  void _mostrarAccionesEscudoOn() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                widget.tratoCerrado ? 'Trato cerrado' : 'Escudo activo',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 16),

            // 🔥 SI EL TRATO YA ESTÁ CERRADO: solo "Cancelar trato"
            if (widget.tratoCerrado) ...[
              ListTile(
                leading: const Icon(Icons.event_busy, color: Colors.red, size: 28),
                title: const Text(
                  'Cancelar trato',
                  style: TextStyle(fontSize: 16),
                ),
                subtitle: const Text(
                  'Cancelar el encuentro agendado',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onCancelarTrato?.call();
                },
              ),
            ]

            // 🔥 SI EL TRATO NO ESTÁ CERRADO: flujo normal (cerrar / proponer)
            else ...[
              ListTile(
                enabled: !widget.hayPropuestaPendiente &&
                    widget.onCerrarTrato != null,
                leading: Opacity(
                  opacity: (widget.hayPropuestaPendiente ||
                          widget.onCerrarTrato == null)
                      ? 0.4
                      : 1.0,
                  child: Image.asset(
                    'assets/icon/icon.png',
                    width: 28,
                    height: 28,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) =>
                        const Icon(Icons.sell, color: Colors.green, size: 28),
                  ),
                ),
                title: Text(
                  'Cerrar trato',
                  style: TextStyle(
                    fontSize: 16,
                    color: (widget.hayPropuestaPendiente ||
                            widget.onCerrarTrato == null)
                        ? Colors.grey
                        : null,
                  ),
                ),
                subtitle: Text(
                  widget.onCerrarTrato == null
                      ? 'Ya confirmaste cerrar el trato'
                      : widget.hayPropuestaPendiente
                          ? 'Esperá a que se resuelva la propuesta de encuentro'
                          : 'Confirmar que el trato está cerrado',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                onTap: (widget.hayPropuestaPendiente ||
                        widget.onCerrarTrato == null)
                    ? null
                    : () {
                        Navigator.pop(ctx);
                        widget.onCerrarTrato?.call();
                      },
              ),
              // 🔥 Mostrar "Proponer encuentro" SIEMPRE, pero si ya hay una
              // propuesta pendiente/aceptada, avisar en vez de abrir el formulario.
              const Divider(height: 1),
              Builder(builder: (context) {
                final bloqueado = widget.hayPropuestaAceptada || widget.hayPropuestaPendiente;
                return ListTile(
                  enabled: !bloqueado,
                  leading: Icon(
                    Icons.event,
                    color: bloqueado ? Colors.grey : Colors.blue,
                    size: 28,
                  ),
                  title: Text(
                    'Proponer encuentro',
                    style: TextStyle(
                      fontSize: 16,
                      color: bloqueado ? Colors.grey : null,
                    ),
                  ),
                  subtitle: Text(
                    bloqueado
                        ? 'Ya hay una propuesta de encuentro pendiente o aceptada'
                        : 'Elegir lugar y fecha para verse',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    if (bloqueado) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Ya hay una propuesta de encuentro pendiente por decidir. Esperá a que se resuelva.',
                          ),
                          backgroundColor: Colors.orange,
                          duration: Duration(seconds: 3),
                        ),
                      );
                      return;
                    }
                    widget.onProponerEncuentro?.call();
                  },
                );
              }),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.menu_book, color: Colors.blue, size: 28),
                title: const Text('Instrucciones', style: TextStyle(fontSize: 16)),
                subtitle: const Text(
                  'Ver cómo funciona el Escudo de Seguridad',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  ModalEscudoUber.mostrar(context);
                },
              ),
            ],
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Color colorCarita;
    switch (widget.estado) {
      case ConversationStatus.good:
        colorCarita = Colors.greenAccent;
        break;
      case ConversationStatus.warning:
        colorCarita = Colors.orangeAccent;
        break;
      case ConversationStatus.danger:
        colorCarita = Colors.redAccent;
        break;
      default:
        colorCarita = Colors.white;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform.translate(
          offset: const Offset(8, -4),
          child: SizedBox(
            width: 100,
            height: 100,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  // 🔥 EFECTO SEGÚN EL EMOJI ACTUAL (solo si el Escudo está activo)
                  if (widget.isActive && _indiceEmojiSegunEstado != 3)
                    Transform.translate(
                      offset: Offset(widget.infoCompacta ? 20 : 16, 1),
                      child: Transform.scale(
                        scale: widget.infoCompacta ? 0.65 : 0.85,
                        child: _buildEfectoAura(colorCarita),
                      ),
                    ),

                  // 🔥 BOTÓN DE INFORMACIÓN CON ARO LUMINOSO
                  Positioned(
                    top: 30,
                    right: widget.infoCompacta ? 8 : 12,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: widget.onInfoTap,
                      child: SizedBox(
                        width: 42,
                        height: 42,
                        child: Center(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 400),
                            width: widget.infoCompacta ? 32 : 42,
                            height: widget.infoCompacta ? 32 : 42,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.black.withValues(alpha: 0.3),
                              border: Border.all(
                                color: widget.isActive
                                    ? colorCarita
                                    : Colors.grey.shade600,
                                width: widget.infoCompacta ? 1.5 : 2,
                              ),
                              boxShadow: widget.isActive
                                  ? [
                                      BoxShadow(
                                        color: colorCarita.withValues(alpha: 0.6),
                                        blurRadius: widget.infoCompacta ? 6 : 12,
                                        spreadRadius: widget.infoCompacta ? 0 : 1,
                                      ),
                                      BoxShadow(
                                        color: colorCarita.withValues(alpha: 0.3),
                                        blurRadius: widget.infoCompacta ? 12 : 22,
                                        spreadRadius: widget.infoCompacta ? 1 : 4,
                                      ),
                                    ]
                                  : [],
                            ),
                            child: Icon(
                              Icons.info_outline,
                              color: widget.isActive
                                  ? colorCarita
                                  : Colors.grey.shade500,
                              size: widget.infoCompacta ? 16 : 20,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),



                  // 🔥 BADGE ROJO
                  if (widget.isActive &&
                      widget.estado == ConversationStatus.danger)
                    Positioned(
                      top: 6,
                      right: 6,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: Colors.red,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 1.5),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: () async {
            // 🔥 Sonido de click (archivo real)
            _uiSoundPlayer.stop();
            _uiSoundPlayer.play(AssetSource('sounds/click.wav'));

            // 🔥 REBOTE al tocar
            _reboteController.forward(from: 0);

            if (!_videoVisto) {
              final prefs = await SharedPreferences.getInstance();
              final noMostrar = prefs.getBool('escudo_no_mostrar_mas') ?? false;
              if (noMostrar) {
                // 🔥 Ya marcó "no mostrar más", ir directo al anuncio
                _verAnuncioYActivar();
              } else {
                // 🔥 Usar el modal compartido
                ModalEscudoUber.mostrar(
                  context,
                  onVerVideo: () => _verAnuncioYActivar(),
                );
              }
            } else {
              // 🔥 ESCUDO EN ON: mostrar los dos botones
              _mostrarAccionesEscudoOn();
            }
          },
          child: ScaleTransition(
            scale: _reboteAnim,
            child: AnimatedBuilder(
            animation: _ondasController,
            builder: (context, _) {
              // 🔥 Pulso 0..1 que sube y baja suavemente
              final pulso =
                  (math.sin(_ondasController.value * 2 * math.pi) + 1) / 2;
              return Stack(
                clipBehavior: Clip.none,
                children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: const Color(0xFF0F2447),
              borderRadius: BorderRadius.circular(10),
              // 🔥 Borde verde que late cuando el escudo está activo
              border: _videoVisto
                  ? Border.all(
                      color: const Color(0xFF00E676)
                          .withValues(alpha: 0.5 + pulso * 0.5),
                      width: 2,
                    )
                  : null,
              boxShadow: _videoVisto
                  ? [
                      BoxShadow(
                        color: const Color(0xFF00E676)
                            .withValues(alpha: 0.25 + pulso * 0.35),
                        blurRadius: 8 + pulso * 10,
                        spreadRadius: 1 + pulso * 2,
                      ),
                    ]
                  : [],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Opacity(
                  // 🔥 Apagado: la imagen se ve atenuada. Encendido: a todo color.
                  opacity: _videoVisto ? 1.0 : 0.45,
                  child: Image.asset(
                    'assets/images/escudo/logoescudo.png',
                    width: 38,
                    height: 38,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) {
                      debugPrint('>>> ❌ No cargó la imagen del escudo: $error');
                      return Icon(
                        Icons.verified_user,
                        color: _videoVisto
                            ? const Color(0xFF00E676)
                            : Colors.grey.shade400,
                        size: 22,
                      );
                    },
                  ),
                ),

              ],
            ),
          ),
          // 🔥 Insignia con check: solo cuando el escudo está activo
          if (_videoVisto)
            Positioned(
              bottom: -6,
              right: -6,
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  color: const Color(0xFF00E676),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF00E676).withValues(alpha: 0.6),
                      blurRadius: 6,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.check,
                  size: 13,
                  color: Color(0xFF0F2447),
                ),
              ),
            ),
                ],
              );
            },
          ),
          ),
        ),
      ],
    );
  }
}

// 🔥 PAINTER PARA EL CÍRCULO PUNTEADO (ESCUDO APAGADO)
class _CirculoPunteadoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 2;

    final paint = Paint()
      ..color = Colors.grey.shade500
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;

    const dashCount = 16;
    const dashAngle = 2 * math.pi / dashCount;
    final dashLength = dashAngle * 0.55;

    for (int i = 0; i < dashCount; i++) {
      final startAngle = i * dashAngle;
      final endAngle = startAngle + dashLength;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        endAngle - startAngle,
        false,
        paint,
      );
    }

    final fillPaint = Paint()
      ..color = Colors.grey.shade200.withValues(alpha: 0.3)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius - 2, fillPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
// 🔥 PAINTER PARA EL ARO DISCONTINUO (3 ARCOS IGUALES GIRANDO)
class _AroDiscontinuoPainter extends CustomPainter {
  final Color color;

  _AroDiscontinuoPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 2;

    // 🔥 3 ARCOS IGUALES. Cada arco ocupa 1/3 de la circunferencia.
    // 2π / 3 = 120 grados = 2.0944 radianes por arco.
    const int cantidadArcos = 3;
    final double arcoCompleto = 2 * math.pi / cantidadArcos;
    // 🔥 El arco visible ocupa el 60% del espacio (40% es el "hueco").
    final double longitudArco = arcoCompleto * 0.6;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    // 🔥 CAPA 1: Glow exterior
    final glowPaint = Paint()
      ..color = color.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

    for (int i = 0; i < cantidadArcos; i++) {
      final double inicio = i * arcoCompleto;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        inicio,
        longitudArco,
        false,
        glowPaint,
      );
    }

    // 🔥 CAPA 2: Arco sólido encima
    for (int i = 0; i < cantidadArcos; i++) {
      final double inicio = i * arcoCompleto;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        inicio,
        longitudArco,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AroDiscontinuoPainter oldDelegate) =>
      oldDelegate.color != color;
}
