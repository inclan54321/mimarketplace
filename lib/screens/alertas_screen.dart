import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import '../widgets/rewarded_ad_prueba.dart';
import 'pantalla_verificacion_encuentro.dart';
import 'pantalla_verificar_identidad_otro.dart';
import '../l10n/generated/app_localizations.dart';

class AlertasScreen extends StatefulWidget {
  const AlertasScreen({super.key});

  @override
  State<AlertasScreen> createState() => _AlertasScreenState();
}

class _AlertasScreenState extends State<AlertasScreen> {
  // 🔥 Caché en memoria: sobrevive mientras la app esté abierta
  static List<Map<String, dynamic>>? _alertasCache;
  static Map<int, Map<String, dynamic>>? _estadosCache;

  List<Map<String, dynamic>> _alertas = [];
  bool _isLoading = true;
  final Map<int, Map<String, dynamic>> _estadosVerificacion = {};
  Timer? _refrescoTimer;

  @override
  void dispose() {
    _refrescoTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // 🔥 Mostrar caché para no ver pantalla vacía mientras carga
    if (_alertasCache != null) {
      _alertas = List.from(_alertasCache!);
    }
    // 🔥 PERO siempre pedir al backend. Si hay algo nuevo, el setState lo pinta.
    _cargarAlertas();

    // 🔥 Refrescar solo cada 6s mientras la pantalla está abierta
    _refrescoTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted) _cargarAlertas();
    });
  }

  Future<void> _cargarAlertas() async {
    print('>>> 🔍 _cargarAlertas INICIADO');
    try {
      final user = FirebaseAuth.instance.currentUser;
      print('>>> 🔍 user.uid: ${user?.uid}');
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/alertas/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      print('>>> 🔍 STATUS HTTP: ${response.statusCode}');
      print('>>> 🔍 BODY RAW: ${response.body}');

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        final nuevas = data.map((item) => Map<String, dynamic>.from(item)).toList();

        print('>>> 🔍 ALERTAS DEL BACKEND: ${nuevas.length}');
        for (final a in nuevas) {
          print('>>>   id=${a['id']} tipo=${a['tipo']} encuentro_id=${a['encuentro_id']} leida=${a['leida']}');
        }

        // 🔥 PRINT 1: cuántas alertas llegaron del backend
        print('>>> 🔍 ALERTAS DEL BACKEND: ${nuevas.length}');
        print('>>> 🔍 DETALLE:');
        for (final a in nuevas) {
          print('>>>   id=${a['id']} tipo=${a['tipo']} producto_id=${a['producto_id']} leida=${a['leida']} mensaje=${a['mensaje']}');
        }

        // 🔥 PRINT 2: cuántas alertas tiene la app ahora
        print('>>> 🔍 ALERTAS EN APP (antes): ${_alertas.length}');

        debugPrint('>>> 🔔 Alertas recibidas: ${nuevas.length} para ${user.uid}');

        if (!mounted) return;

        setState(() {
          _alertas = nuevas;
        });

        await _cargarEstadosVerificacion(silencioso: true);
        if (!mounted) return;

        _alertasCache = List.from(_alertas);

        setState(() {
          _isLoading = false;
        });

        // 🔥 Marcar todas como leídas (fire and forget: no bloquea la UI)
        FirebaseAuth.instance.currentUser?.getIdToken().then((idTokenMarcar) {
          http.put(
            Uri.parse(
                'https://mimarketplace-production.up.railway.app/api/alertas/marcar-leidas/${user.uid}'),
            headers: {
              if (idTokenMarcar != null) 'Authorization': 'Bearer $idTokenMarcar',
            },
          );
        });
      } else {
        debugPrint('>>> ❌ Alertas status ${response.statusCode}: ${response.body}');
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (e) {
      debugPrint('>>> ❌ Error cargando alertas: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _cargarEstadosVerificacion({bool silencioso = false}) async {
    final idsUnicos = <int>{};
    for (final a in _alertas) {
      final eid = (a['encuentro_id'] ?? 0) as int;
      if (eid > 0) idsUnicos.add(eid);
    }
    if (idsUnicos.isEmpty) return;

    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final headers = {if (idToken != null) 'Authorization': 'Bearer $idToken'};

    // 🔥 Paralelo: 2 requests por encuentro, todos a la vez
    await Future.wait(idsUnicos.map((eid) async {
      try {
        final resultados = await Future.wait([
          http.get(
            Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/$eid/mi-estado-verificacion'),
            headers: headers,
          ),
          http.get(
            Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/$eid/asistencia'),
            headers: headers,
          ),
        ]);

        final rVerif = resultados[0];
        final rAsist = resultados[1];

        if (rVerif.statusCode == 200) {
          final data = jsonDecode(rVerif.body) as Map<String, dynamic>;
          print('>>> 🔍 [VERIF $eid] body: ${rVerif.body}');
          print('>>> 🔍 [VERIF $eid] encuentro_caducado: ${data['encuentro_caducado']} | estado: ${data['estado_encuentro']}');
          bool yoAsist = false, otroAsist = false, ambosAsist = false;
          bool puedeConfirmar = false;
          if (rAsist.statusCode == 200) {
            final a = jsonDecode(rAsist.body) as Map<String, dynamic>;
            yoAsist = a['yo_confirmado'] == true;
            otroAsist = a['otro_confirmado'] == true;
            ambosAsist = a['ambos_confirmaron'] == true;
            puedeConfirmar = a['puede_confirmar'] == true;
          }

          _estadosVerificacion[eid] = {
            'mi_selfie': data['mi_selfie_existe'] == true,
            'otro_selfie': data['otro_selfie_existe'] == true,
            'confirmado': data['mi_confirmacion_cruzada'] == true,
            'rechazado': data['mi_rechazo_cruzado'] == true,
            'otro_confirmado': data['otro_confirmado'] == true,
            'otro_rechazo': data['otro_rechazo'] == true,
            'yo_asist': yoAsist,
            'otro_asist': otroAsist,
            'ambos_asist': ambosAsist,
            'puede_confirmar': puedeConfirmar,
            'encuentro_caducado': data['encuentro_caducado'] == true,
            'estado_encuentro': data['estado_encuentro'],
          };
        }
      } catch (e) {
        debugPrint('>>> Error cargando estado [$eid]: $e');
      }
    }));

    _estadosCache = Map.from(_estadosVerificacion);
    if (mounted && !silencioso) setState(() {});
  }

  Future<void> _confirmarAsistencia(int encuentroId) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/encuentro/$encuentroId/confirmar-asistencia'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        final ambos = data['ambos_confirmaron'] == true;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(ambos
                  ? AppLocalizations.of(context)!.ambosConfirmaronExito
                  : AppLocalizations.of(context)!.confirmasteAsistencia),
              backgroundColor: Colors.green,
            ),
          );
        }
        await _cargarEstadosVerificacion();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                AppLocalizations.of(context)!.errorGenericoAlerta(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Widget _buildBotonConfirmarAsistencia({required int encuentroId}) {
    final estado = _estadosVerificacion[encuentroId];
    final yoAsist = estado?['yo_asist'] == true;
    final otroAsist = estado?['otro_asist'] == true;

    if (yoAsist && otroAsist) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.check_circle, size: 16, color: Colors.green),
        label: Text(
            AppLocalizations.of(context)!.ambosConfirmaron,
            style: const TextStyle(color: Colors.green)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.green.shade50,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    if (yoAsist && !otroAsist) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.hourglass_top, size: 16, color: Colors.grey),
        label: Text(
            AppLocalizations.of(context)!.esperandoAlOtro,
            style: const TextStyle(color: Colors.grey)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.grey.shade200,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    return ElevatedButton.icon(
      onPressed: estado?['puede_confirmar'] == true
          ? () => _confirmarAsistencia(encuentroId)
          : null,
      icon: const Icon(Icons.check_circle_outline, size: 16),
      label: Text(AppLocalizations.of(context)!.confirmarEncuentro),
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFF0A5BE0),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        textStyle: const TextStyle(fontSize: 12),
      ),
    );
  }

  Widget _buildBotonVerificacion({required int encuentroId}) {
    final estado = _estadosVerificacion[encuentroId];

    if (estado == null) {
      if (!_isLoading) {
        return Text(AppLocalizations.of(context)!.alertMeetingStatusUnavailable);
      }

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(AppLocalizations.of(context)!.alertCheckingMeetingStatus),
            ),
          ],
        ),
      );
    }
    final estadoEnc = estado?['estado_encuentro'];
    final encuentroCaducado = estado?['encuentro_caducado'] == true ||
        estadoEnc == 'cancelado' ||
        estadoEnc == 'completado';
    print('>>> 🎨 [BOTON VERIF $encuentroId] estado: $estado | caducado: $encuentroCaducado');

    // 🔥 Si el encuentro ya caducó, mostrar "Encuentro caducado" y no dejar verificar
    if (encuentroCaducado) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.timer_off, size: 16, color: Colors.grey),
        label: Text(
          AppLocalizations.of(context)!.encuentroCaducado,
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.grey.shade200,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    final miSelfie = estado?['mi_selfie'] ?? false;
    final otroSelfie = estado?['otro_selfie'] ?? false;
    final confirmado = estado?['confirmado'] ?? false;
    final rechazado = estado?['rechazado'] ?? false;
    final otroConfirmado = estado?['otro_confirmado'] ?? false;
    final ambosConfirmaronIdentidad = confirmado && otroConfirmado;

    // 1. Yo no me tomé la selfie → "Verificar identidad"
    if (!miSelfie && !ambosConfirmaronIdentidad) {
      return ElevatedButton.icon(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PantallaVerificacionEncuentro(encuentroId: encuentroId),
            ),
          ).then((_) async {
            await _cargarEstadosVerificacion(silencioso: false);
          });
        },
        icon: const Icon(Icons.verified_user, size: 16),
        label: Text(AppLocalizations.of(context)!.verificarIdentidad),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF0A5BE0),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    // 2. Yo sí, el otro no → "Esperando al otro"
    if (!otroSelfie && !ambosConfirmaronIdentidad) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.hourglass_top, size: 16, color: Colors.grey),
        label: Text(
            AppLocalizations.of(context)!.esperandoAlOtro,
            style: const TextStyle(color: Colors.grey)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.grey.shade200,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    // 3. Ambos selfies, no confirmé → "Verificar identidad del otro"
    if (!confirmado && !rechazado) {
      return ElevatedButton.icon(
        onPressed: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => PantallaVerificarIdentidadOtro(encuentroId: encuentroId),
            ),
          ).then((_) async {
            await _cargarEstadosVerificacion(silencioso: false);
          });
        },
        icon: const Icon(Icons.face_retouching_natural, size: 16),
        label: Text(AppLocalizations.of(context)!.verificarIdentidadDelOtro),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF0A5BE0),
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    // 4. Ya rechacé → "Identidad rechazada" (deshabilitado)
    if (rechazado) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.cancel, size: 16, color: Colors.grey),
        label: Text(
            AppLocalizations.of(context)!.identidadRechazada,
            style: const TextStyle(color: Colors.grey)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.grey.shade200,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    // 5. Ya confirmé, el otro no → "Esperando que el otro verifique tu selfie"
    if (confirmado && !otroConfirmado) {
      return ElevatedButton.icon(
        onPressed: null,
        icon: const Icon(Icons.hourglass_top, size: 16, color: Colors.grey),
        label: Text(
          AppLocalizations.of(context)!.esperandoVerificacionDelOtro,
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.grey.shade200,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          textStyle: const TextStyle(fontSize: 12),
        ),
      );
    }

    // 6. Ambos verificaron → "Verificación completa"
    return ElevatedButton.icon(
      onPressed: null,
      icon: const Icon(Icons.check_circle, size: 16, color: Colors.green),
      label: Text(
        AppLocalizations.of(context)!.verificacionCompleta,
        style: const TextStyle(color: Colors.green, fontSize: 12),
      ),
      style: ElevatedButton.styleFrom(
        backgroundColor: Colors.green.shade50,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        textStyle: const TextStyle(fontSize: 12),
      ),
    );
  }

  // 🔥 Solo la alerta MÁS RECIENTE de cada encuentro muestra el botón
  bool _esAlertaMasRecienteParaEncuentro(int encuentroId, int index) {
    for (int i = 0; i < _alertas.length; i++) {
      final a = _alertas[i];
      if ((a['encuentro_id'] ?? 0) != encuentroId) continue;
      final tipo = a['tipo'] ?? '';
      if (tipo == 'recordatorio_10m' ||
          tipo == 'esperando_verificacion' ||
          tipo == 'verificar_identidad') {
        return i == index;
      }
    }
    return false;
  }

  Future<void> _renovarProducto(Map<String, dynamic> alerta) async {
    final productoId = alerta['producto_id'];
    if (productoId == null) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    if (!RewardedAdManager.isAdLoaded) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.cargandoAnuncio),
            backgroundColor: Colors.orange,
          ),
        );
      }

      // 🔥 Esperar a que el anuncio realmente termine de cargar
      final cargado = await RewardedAdManager.waitForAdLoaded();

      if (!cargado) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  AppLocalizations.of(context)!.noSePudoCargarAnuncio),
              backgroundColor: Colors.red,
            ),
          );
        }
        return;
      }
    }

    RewardedAdManager.showRewardedAd(
      onRewarded: () async {
        try {
          final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
          final response = await http.post(
            Uri.parse('https://mimarketplace-production.up.railway.app/api/productos/renovar/$productoId'),
            headers: {
              'Content-Type': 'application/json',
              if (idToken != null) 'Authorization': 'Bearer $idToken',
            },
            body: jsonEncode({'usuario_id': user.uid}),
          );

          if (response.statusCode == 200) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content:
                      Text(AppLocalizations.of(context)!.productoRenovado),
                  backgroundColor: Colors.green,
                ),
              );
            }
            await _cargarAlertas();
          } else {
            throw Exception('Error al renovar');
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(AppLocalizations.of(context)!
                    .errorAlRenovar(e.toString())),
                backgroundColor: Colors.red,
              ),
            );
          }
        }
      },
      onDismissed: () {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                  AppLocalizations.of(context)!.debesVerAnuncioCompleto),
              backgroundColor: Colors.red,
            ),
          );
        }
      },
    );
  }

  String _mensajeAlertaLocalizado(
    Map<String, dynamic> alerta,
    AppLocalizations l10n,
  ) {
    final original = alerta['mensaje']?.toString() ?? '';
    final limpio = _limpiarMensaje(original);
    final texto = limpio.toLowerCase();

    final localizado = switch (alerta['tipo']) {
      'recordatorio_encuentro' => l10n.alertMeetingInOneHour,
      'recordatorio_10m' => l10n.alertMeetingInTenMinutes,
      'confirmacion_asistencia' => l10n.alertAttendanceConfirmed,
      'esperando_verificacion' => l10n.alertWaitingForSelfie,
      'verificar_identidad' => l10n.alertCompareSelfie,
      'identidad_confirmada' => l10n.alertIdentityConfirmed,
      'tardanza' => l10n.alertLateArrival,
      'chat_desbloqueado' when texto.contains('plazo de comparación') =>
        l10n.alertChatUnlockedAfterDeadline,
      'chat_desbloqueado' => l10n.alertChatUnlocked,
      'trato_cancelado' when texto.contains('identidad') =>
        l10n.alertMeetingCancelledIdentity,
      'no_presentado' when texto.contains('el otro usuario no llegó') =>
        l10n.alertOtherUserMissedMeeting,
      'no_presentado' => l10n.alertMeetingMissed,
      'propuesta_encuentro' => l10n.alertMeetingProposed,
      'encuentro' when texto.contains('te propuso un encuentro') =>
        l10n.alertMeetingProposed,
      'encuentro' when texto.contains('quiere cerrar el trato') =>
        l10n.alertOtherWantsToCloseDeal,
      'encuentro' when texto.contains('aceptó tu propuesta de encuentro') ||
          texto.contains('aceptaste la propuesta de encuentro') =>
        l10n.chatProposalAcceptedNotice,
      'encuentro' when texto.contains('encuentro confirmado') =>
        l10n.alertMeetingConfirmedDetails,
      'encuentro' when texto.contains('canceló el encuentro') =>
        l10n.chatMeetingCancelledReopened,
      _ => null,
    };

    if (localizado == null) return limpio;

    final referencia = alerta['referencia_encuentro']?.toString().trim() ?? '';
    if (referencia.isNotEmpty) return localizado;

    // Las alertas antiguas pueden traer lugar y fecha solo en el cuerpo.
    final datos = original.split('\n').map((linea) => linea.trim()).where(
      (linea) => linea.startsWith('🕐 ') ||
          (linea.startsWith('📍 ') &&
              !linea.startsWith('📍 Se activará el GPS')),
    );

    return [localizado, ...datos].join('\n');
  }

  String _referenciaAlertaLocalizada(
    String referencia,
    AppLocalizations l10n,
  ) {
    return referencia.replaceFirstMapped(
      RegExp(r'(^| · )Con (?=[^·]+ · \d{2}/\d{2}/\d{4} \d{2}:\d{2})'),
      (match) => '${match.group(1)}${l10n.alertMeetingWith} ',
    );
  }

  String _limpiarMensaje(String mensaje) {
    final limpio = mensaje
        .replaceAll(
          RegExp(
            r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}\u{200D}]',
            unicode: true,
          ),
          '',
        )
        .replaceAll(RegExp(r'[ \t]+\n'), '\n')
        .trim();

    return limpio.isEmpty ? mensaje.trim() : limpio;
  }

  Future<void> _limpiarAlertas() async {
    if (_alertas.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.noHayAlertasParaLimpiar),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(AppLocalizations.of(context)!.limpiarAlertas),
          content: Text(
            AppLocalizations.of(context)!.confirmarLimpiarAlertas,
            style: const TextStyle(fontSize: 16),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(AppLocalizations.of(context)!.cancelar),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(AppLocalizations.of(context)!.eliminarTodo),
            ),
          ],
        );
      },
    );

    if (confirm != true) return;

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.delete(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/alertas/limpiar/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        setState(() {
          _alertas.clear();
        });
        _alertasCache = [];
        _estadosCache = {};
        _estadosVerificacion.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.todasLasAlertasEliminadas),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
      } else {
        throw Exception('Error al limpiar alertas');
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!
              .errorAlLimpiarAlertas(e.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    print('>>> 🎨 BUILD AlertasScreen: _isLoading=$_isLoading, _alertas.length=${_alertas.length}');
    return Scaffold(
      backgroundColor: const Color(0xFF0A1929),
      appBar: AppBar(
        title: Text(
          AppLocalizations.of(context)!.alertasTitulo,
          style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.3),
        ),
        flexibleSpace: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0F2A47), Color(0xFF0A1929)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
                blurRadius: 30,
                spreadRadius: 5,
              ),
            ],
          ),
        ),
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () async {
              // 🔥 Forzar recarga limpia: descartar caché y pedir fresco
              setState(() {
                _isLoading = true;
              });
              await _cargarAlertas();
            },
            tooltip: AppLocalizations.of(context)!.recargar,
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep, color: Colors.white),
            onPressed: _limpiarAlertas,
            tooltip: AppLocalizations.of(context)!.limpiarTodasLasAlertas,
          ),
        ],
      ),
      body: Stack(
        children: [
          // 🌄 Formas geométricas difusas (igual que Vender)
          Positioned.fill(
            child: Opacity(
              opacity: 0.6,
              child: const CustomPaint(
                painter: _GeometricBackgroundPainter(),
                size: Size.infinite,
              ),
            ),
          ),

          // 🌑 Degradado oscuro encima
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: RadialGradient(
                  center: Alignment(0.0, -0.5),
                  radius: 1.5,
                  colors: [
                    Color(0x990A1929),
                    Color(0xCC0F2447),
                    Color(0xFF0A1929),
                  ],
                  stops: [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),

          // 📱 Contenido
          _isLoading
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF3B82F6)))
              : _alertas.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 96,
                        height: 96,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF0F2447),
                          border: Border.all(
                            color: const Color(0xFF00E676).withValues(alpha: 0.7),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF00E676).withValues(alpha: 0.35),
                              blurRadius: 22,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.notifications_none_rounded,
                          size: 46,
                          color: Color(0xFF00E676),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        AppLocalizations.of(context)!.noTienesAlertas,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        AppLocalizations.of(context)!.aquiApareceranAvisos,
                        style: TextStyle(fontSize: 12, color: Colors.white.withValues(alpha: 0.6)),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: _alertas.length,
                  itemBuilder: (context, index) {
                    final alerta = _alertas[index];
                    final esLeida = alerta['leida'] ?? false;
                    final tipo = alerta['tipo'] ?? 'info';
                    final l10n = AppLocalizations.of(context)!;
                    final mensaje = _mensajeAlertaLocalizado(alerta, l10n);
                    final fecha = alerta['fecha'] != null
                        ? DateTime.parse(alerta['fecha'])
                            .toLocal()
                            .toString()
                            .substring(0, 16)
                        : '';
                    final productoId = alerta['producto_id'];

                    Color rayaColor = Colors.grey;
                    IconData icono = Icons.info;
                    Color iconoColor = Colors.grey;

                    if (tipo == 'exito') {
                      rayaColor = Colors.green;
                      icono = Icons.check_circle;
                      iconoColor = Colors.green;
                    } else if (tipo == 'error') {
                      rayaColor = Colors.red;
                      icono = Icons.error;
                      iconoColor = Colors.red;
                    } else if (tipo == 'pendiente') {
                      rayaColor = Colors.orange;
                      icono = Icons.hourglass_top;
                      iconoColor = Colors.orange;
                    } else if (tipo == 'caducado') {
                      rayaColor = Colors.red;
                      icono = Icons.timer_off;
                      iconoColor = Colors.red;
                    } else if (tipo == 'encuentro') {
                      rayaColor = Colors.blue;
                      icono = Icons.event_available;
                      iconoColor = Colors.blue;
                    } else if (tipo == 'recordatorio_encuentro') {
                      rayaColor = Colors.orange;
                      icono = Icons.alarm;
                      iconoColor = Colors.orange;
                    } else if (tipo == 'recordatorio_10m') {
                      rayaColor = Colors.deepOrange;
                      icono = Icons.face_retouching_natural;
                      iconoColor = Colors.deepOrange;
                    } else if (tipo == 'confirmacion_asistencia') {
                      rayaColor = Colors.green;
                      icono = Icons.check_circle_outline;
                      iconoColor = Colors.green;
                    } else if (tipo == 'esperando_verificacion') {
                      rayaColor = Colors.orange;
                      icono = Icons.hourglass_top;
                      iconoColor = Colors.orange;
                    } else if (tipo == 'verificar_identidad') {
                      rayaColor = const Color(0xFF0A5BE0);
                      icono = Icons.face_retouching_natural;
                      iconoColor = const Color(0xFF0A5BE0);
                    } else if (tipo == 'no_presentado') {
                      rayaColor = Colors.red;
                      icono = Icons.location_off;
                      iconoColor = Colors.red;
                    } else if (tipo == 'trato_cancelado') {
                      rayaColor = Colors.red;
                      icono = Icons.cancel;
                      iconoColor = Colors.red;
                    } else if (tipo == 'chat_desbloqueado') {
                      rayaColor = Colors.green;
                      icono = Icons.lock_open;
                      iconoColor = Colors.green;
                    }

                    return Container(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFF12294A),
                            Color(0xFF0C1E38),
                          ],
                        ),
                        border: Border.all(
                          color: rayaColor.withValues(alpha: 0.35),
                          width: 1.2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: rayaColor.withValues(alpha: 0.18),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            constraints: const BoxConstraints(minHeight: 70),
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  rayaColor,
                                  rayaColor.withValues(alpha: 0.55),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: rayaColor.withValues(alpha: 0.6),
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              child: Row(
                                children: [
                                  Container(
                                    width: 46,
                                    height: 46,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: iconoColor.withValues(alpha: 0.12),
                                      border: Border.all(
                                        color: iconoColor.withValues(alpha: 0.45),
                                        width: 1.5,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: iconoColor.withValues(alpha: 0.25),
                                          blurRadius: 10,
                                        ),
                                      ],
                                    ),
                                    child: Icon(icono, color: iconoColor, size: 24),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (alerta['referencia_encuentro']
                                            case final String referencia)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 5),
                                            child: Text(
                                              _referenciaAlertaLocalizada(
                                                referencia,
                                                l10n,
                                              ),
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Colors.white70,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        Text(
                                          mensaje,
                                          style: TextStyle(
                                            fontSize: 14,
                                            color: Colors.white,
                                            fontWeight: esLeida ? FontWeight.normal : FontWeight.w600,
                                          ),
                                          maxLines: (tipo == 'encuentro' || tipo == 'recordatorio_encuentro') ? 10 : 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          fecha,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.white70,
                                          ),
                                        ),
                                        if (tipo == 'caducado' && productoId != null)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 6),
                                            child: ElevatedButton.icon(
                                              onPressed: () => _renovarProducto(alerta),
                                              icon: const Icon(Icons.refresh, size: 16),
                                              label: Text(
                                                  AppLocalizations.of(context)!
                                                      .renovarPor30Dias),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: Colors.orange,
                                                foregroundColor: Colors.white,
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 4,
                                                ),
                                                textStyle: const TextStyle(fontSize: 12),
                                              ),
                                            ),
                                          ),
                                        // 🔥 BOTÓN DE CONFIRMAR ASISTENCIA (solo 1h y confirmación)
                                        if ((tipo == 'recordatorio_encuentro' ||
                                                tipo == 'confirmacion_asistencia') &&
                                            (alerta['encuentro_id'] ?? 0) > 0)
                                          Padding(
                                            padding: const EdgeInsets.only(top: 8),
                                            child: _buildBotonConfirmarAsistencia(
                                              encuentroId: (alerta['encuentro_id'] as num).toInt(),
                                            ),
                                          ),
                                        // 🔥 BOTÓN DE VERIFICACIÓN FACIAL (solo 10min, solo la alerta más reciente)
                                        if (tipo == 'recordatorio_10m' &&
                                            (alerta['encuentro_id'] ?? 0) > 0 &&
                                            _esAlertaMasRecienteParaEncuentro(
                                              (alerta['encuentro_id'] as num).toInt(),
                                              index,
                                            ))
                                          Padding(
                                            padding: const EdgeInsets.only(top: 8),
                                            child: _buildBotonVerificacion(
                                              encuentroId: (alerta['encuentro_id'] as num).toInt(),
                                            ),
                                          ),
                                        // 🔥 BOTÓN DE VERIFICACIÓN (solo la alerta más reciente)
                                        if ((tipo == 'encuentro' ||
                                                tipo == 'esperando_verificacion' ||
                                                tipo == 'verificar_identidad') &&
                                            (alerta['encuentro_id'] ?? 0) > 0 &&
                                            _esAlertaMasRecienteParaEncuentro(
                                              (alerta['encuentro_id'] as num).toInt(),
                                              index,
                                            ))
                                          Padding(
                                            padding: const EdgeInsets.only(top: 8),
                                            child: _buildBotonVerificacion(
                                              encuentroId: (alerta['encuentro_id'] as num).toInt(),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  if (!esLeida)
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF00E676),
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: const Color(0xFF00E676).withValues(alpha: 0.7),
                                            blurRadius: 8,
                                            spreadRadius: 1,
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ],
      ),
    );
  }
}

// ============================================================
// 🎨 GEOMETRIC BACKGROUND PAINTER (copiado de SellScreen)
// ============================================================
class _GeometricBackgroundPainter extends CustomPainter {
  const _GeometricBackgroundPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;

    _drawHexagon(
      canvas,
      center: Offset(width * 0.75, height * 0.35),
      radius: width * 0.6,
      color: const Color(0xFF3B82F6),
      alpha: 0.9,
    );

    _drawHexagon(
      canvas,
      center: Offset(width * 0.15, height * 0.2),
      radius: width * 0.45,
      color: const Color(0xFF06B6D4),
      alpha: 0.7,
    );

    _drawHexagon(
      canvas,
      center: Offset(width * 0.5, height * 0.85),
      radius: width * 0.55,
      color: const Color(0xFF8B5CF6),
      alpha: 0.6,
    );

    _drawTriangle(
      canvas,
      center: Offset(width * 0.5, height * 0.1),
      radius: width * 0.4,
      color: const Color(0xFF60A5FA),
      alpha: 0.5,
    );

    _drawDiamond(
      canvas,
      center: Offset(width * 0.9, height * 0.75),
      radius: width * 0.35,
      color: const Color(0xFF0891B2),
      alpha: 0.6,
    );
  }

  void _drawHexagon(Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final path = Path();
    for (int i = 0; i < 6; i++) {
      final angle = (i * 60 - 90) * (math.pi / 180);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(path, paint);
  }

  void _drawTriangle(Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final path = Path();
    for (int i = 0; i < 3; i++) {
      final angle = (i * 120 - 90) * (math.pi / 180);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(path, paint);
  }

  void _drawDiamond(Canvas canvas, {
    required Offset center,
    required double radius,
    required Color color,
    required double alpha,
  }) {
    final path = Path();
    path.moveTo(center.dx, center.dy - radius);
    path.lineTo(center.dx + radius, center.dy);
    path.lineTo(center.dx, center.dy + radius);
    path.lineTo(center.dx - radius, center.dy);
    path.close();

    final paint = Paint()
      ..shader = RadialGradient(
        colors: [
          color.withValues(alpha: alpha),
          color.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(CustomPainter oldDelegate) => false;
}