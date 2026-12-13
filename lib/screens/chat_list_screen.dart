import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:uuid/uuid.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:http/http.dart' as http;
import 'dart:async';
import 'dart:convert';
import 'chat_screen.dart';
import 'portafolio_vendedor_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:mimarketplace/l10n/generated/app_localizations.dart';

class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  List<Map<String, dynamic>> _conversaciones = [];
  String? _chatPresionadoId;
  List<Map<String, dynamic>> _agenda = [];
  List<Map<String, dynamic>> _encuentrosSemana = [];
  bool _isLoading = true;
  List<String> _bloqueados = [];
  late TabController _tabController;

  // 🔍 Búsqueda en agenda
  final TextEditingController _busquedaAgendaController =
      TextEditingController();
  String _busquedaAgenda = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _cargarDatos();
    _cargarAgenda();
    _cargarEncuentrosSemana();

    WidgetsBinding.instance.addObserver(this);
    _avisosDeChat = FirebaseMessaging.onMessage.listen((mensaje) {
      final tipo = mensaje.data['tipo'];

      if (tipo == 'producto_eliminado_bandeja') {
        final productoId = mensaje.data['producto_id']?.toString() ?? '';
        if (mounted &&
            productoId.isNotEmpty &&
            !_productosEliminadosEnVivo.contains(productoId)) {
          setState(() => _productosEliminadosEnVivo.add(productoId));
        }
        return;
      }

      final conversacionId = mensaje.data['conversacionId'];
      if (conversacionId == null ||
          (tipo != 'texto' && tipo != 'imagen' && tipo != 'chat_desbloqueado')) {
        return;
      }

      _programarActualizacionBandeja();
    });
  }

  bool _pestanaChatsActiva = false;
  bool _visibilidadChatsInicializada = false;
  StreamSubscription<RemoteMessage>? _avisosDeChat;
  final Set<String> _productosEliminadosEnVivo = <String>{};

  void _programarActualizacionBandeja() {
    if (!mounted || !_pestanaChatsActiva) return;

    _timerBandeja?.cancel();
    _timerBandeja = Timer(const Duration(milliseconds: 200), () {
      if (!mounted ||
          !_pestanaChatsActiva ||
          _tabController.index != 0 ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      unawaited(_cargarConversaciones());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final estabaActiva = _pestanaChatsActiva;
    _pestanaChatsActiva = TickerMode.of(context);

    if (!_visibilidadChatsInicializada) {
      _visibilidadChatsInicializada = true;
      return;
    }

    if (!estabaActiva && _pestanaChatsActiva) {
      _programarActualizacionBandeja();
    } else if (!_pestanaChatsActiva) {
      _timerBandeja?.cancel();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _programarActualizacionBandeja();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _avisosDeChat?.cancel();
    _timerBandeja?.cancel();
    _tabController.dispose();
    _busquedaAgendaController.dispose();
    super.dispose();
  }

  // ===== CARGAR DATOS =====
  Future<void> _cargarDatos() async {
    setState(() => _isLoading = true);
    await Future.wait([
      _cargarConversaciones(),
      _cargarBloqueados(),
    ]);
    if (mounted) setState(() => _isLoading = false);
  }

  static const _uidRevisorGoogle = 'EZMe6wgaX2W0D7sGUxHowHz5wDA2';
  static final String _arranqueEscudoRevision = const Uuid().v4();
  static Future<void>? _preparacionEscudoRevision;

  Future<void> _prepararEscudoRevision(String uid, String? idToken) async {
    if (uid != _uidRevisorGoogle || idToken == null) return;

    final preparacion = _preparacionEscudoRevision ??= () async {
      final respuesta = await http.post(
        Uri.https(
          'mimarketplace-production.up.railway.app',
          '/api/demo-google/preparar-escudo',
        ),
        headers: {
          'Authorization': 'Bearer $idToken',
          'X-Demo-Arranque': _arranqueEscudoRevision,
        },
      ).timeout(const Duration(seconds: 10));

      if (respuesta.statusCode != 200) {
        throw StateError('Preparación del escudo: HTTP ${respuesta.statusCode}');
      }

      final datos = jsonDecode(respuesta.body);
      final conversacionId = datos['conversacion_id']?.toString();
      if (datos['reiniciado'] == true &&
          conversacionId != null &&
          conversacionId.isNotEmpty) {
        await ChatScreen.descartarCacheDemo(uid, conversacionId);
      }
    }();

    try {
      await preparacion;
    } catch (error) {
      debugPrint('[DEMO GOOGLE] $error');
    } finally {
      if (identical(_preparacionEscudoRevision, preparacion)) {
        _preparacionEscudoRevision = null;
      }
    }
  }

  Timer? _timerBandeja;
  Future<void>? _cargaBandejaEnCurso;
  String? _ultimaRespuestaBandeja;
  static const _duracionCacheEncuentro = Duration(seconds: 60);

  final _cacheEncuentrosParaBorrar = <String, ({
    DateTime consultado,
    Map<String, dynamic>? encuentro,
  })>{};

  // ===== CARGAR CONVERSACIONES =====
  Future<void> _cargarConversaciones({bool soloSiCambio = false}) async {
    final enCurso = _cargaBandejaEnCurso;
    if (enCurso != null) {
      await enCurso;
      if (soloSiCambio || !mounted) return;
      return _cargarConversaciones();
    }

    final carga = _consultarConversaciones(soloSiCambio: soloSiCambio);
    _cargaBandejaEnCurso = carga;
    try {
      await carga;
    } finally {
      _cargaBandejaEnCurso = null;
    }
  }

  Future<void> _consultarConversaciones({required bool soloSiCambio}) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await user.getIdToken();
      await _prepararEscudoRevision(user.uid, idToken);

      final response = await http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/conversaciones/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) {
          return;
        }

        if (soloSiCambio && response.body == _ultimaRespuestaBandeja) {
          return;
        }
        final List data = jsonDecode(response.body);
        final todas =
            data.map((item) => Map<String, dynamic>.from(item)).toList();
        print('>>> 📋 CONVERSACIONES DEL SERVER: ${todas.length}');
        for (final c in todas) {
          print('>>> 📋 id=${c['id']} producto=${c['producto_nombre']} ultimo=${c['ultimo_mensaje']} ultima_fecha=${c['ultima_fecha']}');
        }

        final conversacionesFiltradas = todas.where((chat) {
          final otroId = chat['usuario1_id'] == user.uid
              ? chat['usuario2_id']
              : chat['usuario1_id'];
          return !_bloqueados.contains(otroId);
        }).toList();

        // 🔥 ORDENAR: PRIMERO LOS FIJADOS, LUEGO POR FECHA
        conversacionesFiltradas.sort((a, b) {
          final fijadaA = a['fijada'] == true || a['fijada'] == 'true';
          final fijadaB = b['fijada'] == true || b['fijada'] == 'true';
          if (fijadaA && !fijadaB) return -1;
          if (!fijadaA && fijadaB) return 1;
          final fechaA = a['ultima_fecha'] ?? a['fecha_creacion'];
          final fechaB = b['ultima_fecha'] ?? b['fecha_creacion'];
          if (fechaA == null || fechaB == null) return 0;
          return DateTime.parse(fechaB.toString())
              .compareTo(DateTime.parse(fechaA.toString()));
        });

        // 🔥 CONSULTAR EN PARALELO SI CADA CHAT TIENE ENCUENTRO PENDIENTE
        await Future.wait(conversacionesFiltradas.map((chat) async {
          try {
            final convId = chat['id'].toString();
            final r = await http.get(
              Uri.parse(
                'https://mimarketplace-production.up.railway.app/api/encuentro/agendado/$convId?para_borrar=1',
              ),
              headers: {
                if (idToken != null) 'Authorization': 'Bearer $idToken',
              },
            );
            print('>>> 🟢 conv=$convId status=${r.statusCode} body=${r.body}');
            if (r.statusCode == 200) {
              final data = jsonDecode(r.body);
              final encuentro = data['encuentro'] as Map<String, dynamic>?;
              if (mounted && FirebaseAuth.instance.currentUser?.uid == user.uid) {
                _cacheEncuentrosParaBorrar['${user.uid}:$convId'] = (
                  consultado: DateTime.now(),
                  encuentro: encuentro,
                );
              }
              print('>>> 🟢 conv=$convId encuentro=$encuentro estado=${encuentro?['estado']} fechaRaw=${encuentro?['fecha_encuentro']}');
              if (encuentro != null) {
                final estado = (encuentro['estado'] ?? '').toString();
                // 🔥 OJO: este endpoint devuelve la propuesta (estado "aceptada")
                //    cuando todavía NO hay encuentro agendado. Eso NO debe
                //    disparar el contador. Solo debe dispararse cuando la fila
                //    viene de encuentros_agendados (que solo existe cuando
                //    ambos cierran trato).
                //    El backend marca las agendadas con estado distinto a la
                //    propuesta: 'agendado'/'tarde'/'no_presentado'/etc.
                // Solo 'agendado' y 'tarde' son encuentros reales con temporizador.
                // 'cancelado' y 'no_presentado' NO deben mostrar cuenta regresiva.
                final esEncuentroAgendado = estado == 'agendado' || estado == 'tarde';

                // 🔥 Si ya pasaron 15 minutos de la hora del encuentro,
                //    dejar de mostrarlo como pendiente.
                bool yaPaso = false;
                final fechaStr = encuentro['fecha_encuentro']?.toString();
                if (fechaStr != null) {
                  final limpio = fechaStr.replaceAll('Z', '').replaceFirst(' ', 'T');
                  final fecha = DateTime.tryParse(limpio);
                  if (fecha != null) {
                    yaPaso = fecha.add(const Duration(minutes: 15)).isBefore(DateTime.now());
                  }
                }

                chat['encuentroPendiente'] = esEncuentroAgendado && !yaPaso;
                chat['encuentroAceptado'] = esEncuentroAgendado && !yaPaso;
                chat['fechaEncuentro'] = (esEncuentroAgendado && !yaPaso)
                    ? encuentro['fecha_encuentro']?.toString()
                    : null;
                chat['encuentroAceptado'] = esEncuentroAgendado;
                chat['fechaEncuentro'] = esEncuentroAgendado
                    ? encuentro['fecha_encuentro']?.toString()
                    : null;
                print('>>> 🔥 RESULTADO conv=$convId → pendiente=$esEncuentroAgendado fechaEncuentro=${chat['fechaEncuentro']}');
              } else {
                chat['encuentroPendiente'] = false;
                chat['encuentroAceptado'] = false;
                chat['fechaEncuentro'] = null;
              }
            }
          } catch (_) {
            chat['encuentroPendiente'] = false;
            chat['encuentroAceptado'] = false;
            chat['fechaEncuentro'] = null;
          }
        }));

        if (mounted && FirebaseAuth.instance.currentUser?.uid == user.uid) {
          _ultimaRespuestaBandeja = response.body;
          setState(() {
            _conversaciones = conversacionesFiltradas;
          });
        }
      }
    } catch (e) {
      print('Error al cargar conversaciones: $e');
    }
  }

  // ===== CARGAR BLOQUEADOS =====
  Future<void> _cargarBloqueados() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/bloquear/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        if (mounted) {
          setState(() {
            _bloqueados =
                data.map((e) => e['usuario_bloqueado'].toString()).toList();
          });
        }
      }
    } catch (e) {
      print('Error al cargar bloqueados: $e');
    }
  }

  // ===== CARGAR AGENDA DESDE EL BACKEND =====
  Future<void> _cargarAgenda() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/agenda/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        if (mounted) {
          setState(() {
            _agenda = data
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
          });
        }
        print('>>> ✅ Agenda cargada: ${data.length} items');
        // 🔥 DEBUG: ver la estructura completa
        if (data.isNotEmpty) {
          final item = Map<String, dynamic>.from(data[0]);
          print('>>> 🔥 CAMPOS DEL ITEM: ${item.keys.toList()}');
          print('>>> 🔥 productos? ${item["productos"]}');
          print('>>> 🔥 productos_lista? ${item["productos_lista"]}');
          print('>>> 🔥 cantidad_productos? ${item["cantidad_productos"]}');
          print('>>> 🔥 producto_nombre? ${item["producto_nombre"]}');
        }
      }
    } catch (e) {
      print('Error al cargar agenda: $e');
    }
  }

  // ===== GUARDAR EN AGENDA (BACKEND) =====
  Future<void> _guardarEnAgenda(Map<String, dynamic> chat) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final otroUsuarioId = chat['otroUsuarioId']?.toString() ?? '';
      if (otroUsuarioId.isEmpty) return;

      // 🔥 Buscar TODAS las conversaciones con este vendedor
      final chatsDelVendedor = _conversaciones.where((c) {
        final usuario1 = c['usuario1_id'] ?? '';
        final usuario2 = c['usuario2_id'] ?? '';
        final otroId = usuario1 == user.uid ? usuario2 : usuario1;
        return otroId == otroUsuarioId;
      }).toList();

      // 🔥 Construir lista de productos sin duplicados
      final List<Map<String, dynamic>> productos = [];
      final Set<String> idsVistos = {};
      for (final c in chatsDelVendedor) {
        final productoId = c['producto_id']?.toString() ?? '';
        if (productoId.isEmpty || idsVistos.contains(productoId)) continue;
        idsVistos.add(productoId);

        productos.add({
          'productoId': productoId,
          'productoNombre': c['producto_nombre'] ?? 'Producto',
          'productoImagen': c['producto_imagen'] ?? '',
          'productoImagenMiniatura': c['producto_imagen_miniatura'] ?? '',
          'productoPrecio': c['producto_precio']?.toString() ?? '0',
          'productoCategoria': c['productoCategoria'] ?? '',
          'productoDescripcion': c['productoDescripcion'] ?? '',
          'productoDireccion': c['productoDireccion'] ?? '',
          'productoImagenesReales': c['producto_imagenes_reales'] ?? '',
          'conversacionId': c['id'].toString(),
        });
      }

      // 🔥 DEBUG: ver qué estamos enviando
      print('>>> 🔥 DATOS A ENVIAR:');
      print('>>> chat completo: $chat');
      print('>>> productos encontrados: $productos');
      print('>>> otroUsuarioId: $otroUsuarioId');
      print('>>> chatsDelVendedor.length: ${chatsDelVendedor.length}');

      // 🔥 Enviar al backend CON TODOS LOS PRODUCTOS
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/agenda'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario_id': user.uid,
          'otro_usuario': chat['otroUsuario'] ?? 'Usuario',
          'producto_nombre': productos.isNotEmpty
              ? productos.map((p) => p['productoNombre']).join(', ')
              : 'Producto',
          'ultimo_mensaje': chat['ultimoMensaje'] ?? 'Sin mensajes',
          'producto_imagen': productos.isNotEmpty
              ? productos.first['productoImagen'] ?? ''
              : '',
          'conversacion_id': chat['conversacionId'] ?? '',
'productos_lista': productos,
'foto_perfil': chat['fotoPerfil'] ?? '',
'vendedor_id': otroUsuarioId,
        }),
      );

      print('>>> 🔥 STATUS: ${response.statusCode}');
      print('>>> 🔥 BODY: ${response.body}');

      if (response.statusCode == 200 || response.statusCode == 201) {
        // Recargar agenda desde el backend
        await _cargarAgenda();

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!
                .guardadoConProductos(productos.length)),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 1),
          ),
        );
      } else {
        throw Exception('Error ${response.statusCode}');
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
              AppLocalizations.of(context)!.errorGenerico(e.toString())),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  // ===== ELIMINAR DE AGENDA (BACKEND) =====
  Future<void> _eliminarDeAgenda(dynamic id) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.delete(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/agenda/$id'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        if (mounted) {
          setState(() {
            _agenda.removeWhere((item) => item['id'].toString() == id.toString());
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!.eliminado),
              backgroundColor: Colors.grey,
              duration: const Duration(seconds: 1),
            ),
          );
        }
      }
    } catch (e) {
      print('Error al eliminar: $e');
    }
  }

  // ===== MENÚ AL DEJAR PRESIONADO UN CHAT =====
  void _mostrarMenuChat(
      Map<String, dynamic> chat, String nombreUsuario, String conversacionId) {
    final estaFijada = chat['fijada'] == true;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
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
                  nombreUsuario,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: Icon(
                  estaFijada ? Icons.push_pin : Icons.push_pin_outlined,
                  color: const Color(0xFF3B82F6),
                  size: 28,
                ),
                title: Text(
                  estaFijada
                      ? AppLocalizations.of(context)!.desfijarChat
                      : AppLocalizations.of(context)!.fijarChat,
                  style: const TextStyle(fontSize: 16),
                ),
                subtitle: Text(
                  estaFijada
                      ? AppLocalizations.of(context)!.quitarDeLaParteSuperior
                      : AppLocalizations.of(context)!.mantenerEnLaParteSuperior,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _fijarChat(conversacionId, !estaFijada);
                },
              ),
              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }

  // ===== FIJAR/DESFIJAR CHAT =====
  Future<void> _fijarChat(String conversacionId, bool fijar) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.put(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/conversaciones/$conversacionId/fijar'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({'fijada': fijar}),
      );

      print('>>> 📌 Fijar chat $conversacionId → $fijar | status: ${response.statusCode}');
      print('>>> 📌 Body: ${response.body}');

      if (response.statusCode == 200) {
        if (mounted) {
          setState(() {
            final index = _conversaciones
                .indexWhere((c) => c['id'].toString() == conversacionId);
            if (index != -1) {
              _conversaciones[index]['fijada'] = fijar;
            }
            // 🔥 REORDENAR: PRIMERO LOS FIJADOS, LUEGO POR FECHA
            _conversaciones.sort((a, b) {
              final fijadaA = a['fijada'] == true || a['fijada'] == 'true';
              final fijadaB = b['fijada'] == true || b['fijada'] == 'true';
              if (fijadaA && !fijadaB) return -1;
              if (!fijadaA && fijadaB) return 1;
              final fechaA = a['ultima_fecha'] ?? a['fecha_creacion'];
              final fechaB = b['ultima_fecha'] ?? b['fecha_creacion'];
              if (fechaA == null || fechaB == null) return 0;
              return DateTime.parse(fechaB.toString())
                  .compareTo(DateTime.parse(fechaA.toString()));
            });
          });
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(fijar
                  ? AppLocalizations.of(context)!.chatFijado
                  : AppLocalizations.of(context)!.chatDesfijado),
              backgroundColor: Colors.blue,
              duration: const Duration(seconds: 1),
            ),
          );
        }
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(AppLocalizations.of(context)!
                  .errorAlFijar(response.statusCode.toString())),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  // ===== ELIMINAR CHAT (solo para este usuario) =====
  final Set<String> _chatsGestionandoBorrado = {};
  final Set<String> _papelerasResaltadas = {};

  Future<void> _tocarPapelera(
    String conversacionId,
    String nombreUsuario,
  ) async {
    if (_chatsGestionandoBorrado.contains(conversacionId) ||
        _papelerasResaltadas.contains(conversacionId)) {
      return;
    }

    setState(() {
      _papelerasResaltadas.add(conversacionId);
    });

    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;

    setState(() {
      _papelerasResaltadas.remove(conversacionId);
    });

    await _eliminarChat(conversacionId, nombreUsuario);
  }

  Future<void> _eliminarChat(String conversacionId, String nombreUsuario) async {
    if (_chatsGestionandoBorrado.contains(conversacionId)) return;

    setState(() {
      _chatsGestionandoBorrado.add(conversacionId);
    });

    try {
      final puedeBorrar = await _resolverEncuentroParaBorrar(conversacionId);
      if (mounted && puedeBorrar) {
        await _confirmarEliminarChat(conversacionId, nombreUsuario);
      }
    } finally {
      if (mounted) {
        setState(() {
          _chatsGestionandoBorrado.remove(conversacionId);
        });
      }
    }
  }

  Future<bool?> _mostrarAvisoEncuentroAlBorrar({
    required bool dentroDeUnaHora,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final l10n = AppLocalizations.of(dialogContext)!;

        return AlertDialog(
          title: Text(l10n.eliminarChat),
          content: Text(
            dentroDeUnaHora
                ? l10n.chatDeleteWaitForMeetingExpiry
                : l10n.chatDeleteCancelMeetingFirst,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                dentroDeUnaHora ? l10n.chatUnderstood : l10n.chatGoBack,
              ),
            ),
            if (!dentroDeUnaHora)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(l10n.chatYesCancelMeeting),
              ),
          ],
        );
      },
    );
  }

  Future<bool> _resolverEncuentroParaBorrar(String conversacionId) async {
    const base = 'https://mimarketplace-production.up.railway.app';
    const espera = Duration(seconds: 12);

    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return false;

      final clave = '${user.uid}:$conversacionId';
      final cache = _cacheEncuentrosParaBorrar[clave];
      final Map<String, dynamic>? encuentro;

      if (cache != null &&
          DateTime.now().difference(cache.consultado) < _duracionCacheEncuentro) {
        encuentro = cache.encuentro;
      } else {
        final token = await user.getIdToken();
        if (!mounted || token == null) return false;

        final consulta = await http
            .get(
              Uri.parse(
                '$base/api/encuentro/agendado/$conversacionId?para_borrar=1',
              ),
              headers: {'Authorization': 'Bearer $token'},
            )
            .timeout(espera);

        if (!mounted || FirebaseAuth.instance.currentUser?.uid != user.uid) {
          return false;
        }
        if (consulta.statusCode != 200) {
          throw Exception('HTTP ${consulta.statusCode}');
        }

        final datos = jsonDecode(consulta.body) as Map<String, dynamic>;
        encuentro = datos['encuentro'] as Map<String, dynamic>?;
        _cacheEncuentrosParaBorrar[clave] = (
          consultado: DateTime.now(),
          encuentro: encuentro,
        );
      }

      if (encuentro == null) return true;

      final aceptaCancelar = await _mostrarAvisoEncuentroAlBorrar(
        dentroDeUnaHora: encuentro['borrado_dentro_de_una_hora'] != false,
      );
      if (!mounted || aceptaCancelar != true) return false;
      if (FirebaseAuth.instance.currentUser?.uid != user.uid) return false;

      final token = await user.getIdToken();
      if (!mounted ||
          token == null ||
          FirebaseAuth.instance.currentUser?.uid != user.uid) {
        return false;
      }

      final headers = {'Authorization': 'Bearer $token'};
      _cacheEncuentrosParaBorrar.remove(clave);

      final respuesta = await http
          .post(
            Uri.parse('$base/api/encuentro/cancelar/${encuentro['id']}'),
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode({'desde_borrar_chat': true}),
          )
          .timeout(espera);

      if (!mounted) return false;
      if (respuesta.statusCode == 200) {
        _programarActualizacionBandeja();
        return true;
      }

      final error = jsonDecode(respuesta.body) as Map<String, dynamic>;
      final codigo = error['codigo'];
      if (codigo == 'BORRADO_ENCUENTRO_INMINENTE') {
        await _mostrarAvisoEncuentroAlBorrar(dentroDeUnaHora: true);
        return false;
      }

      final l10n = AppLocalizations.of(context)!;
      final mensaje = switch (codigo) {
        'CANCELACION_BLOQUEADA_AMBOS_CONFIRMARON' =>
          l10n.chatBothConfirmedCannotCancel,
        'CANCELACION_PERDIDA_POR_NO_CONFIRMAR' =>
          l10n.chatOnlyOtherCanCancel,
        _ => l10n.chatCannotCancelMeeting,
      };

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(mensaje)),
      );
      return false;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.errorGenerico('$e')),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _confirmarEliminarChat(
    String conversacionId,
    String nombreUsuario,
  ) async {
    print('>>> 🗑️🗑️🗑️ _eliminarChat LLAMADO - conversacionId: "$conversacionId" - nombre: $nombreUsuario');
    
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppLocalizations.of(context)!.eliminarChat),
        content: Text(AppLocalizations.of(context)!
            .confirmarEliminarChat(nombreUsuario)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppLocalizations.of(context)!.cancelar),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              AppLocalizations.of(context)!.eliminar,
              style: const TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        final user = FirebaseAuth.instance.currentUser;
        if (user == null) return;

        final url = 'https://mimarketplace-production.up.railway.app/api/conversaciones/$conversacionId/ocultar';
        print('>>> 🗑️🗑️🗑️ URL: $url');
        print('>>> 🗑️🗑️🗑️ BODY: {"usuario_id": "${user.uid}"}');

        final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
        final response = await http.post(
          Uri.parse(
              'https://mimarketplace-production.up.railway.app/api/conversaciones/$conversacionId/ocultar'),
          headers: {
            'Content-Type': 'application/json',
            if (idToken != null) 'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({'usuario_id': user.uid}),
        );

        print('>>> 🗑️🗑️🗑️ STATUS: ${response.statusCode}');
        print('>>> 🗑️🗑️🗑️ BODY: ${response.body}');
        _cacheEncuentrosParaBorrar.remove('${user.uid}:$conversacionId');

        if (!mounted) return;
        if (response.statusCode == 409) {
          final puedeBorrar = await _resolverEncuentroParaBorrar(conversacionId);
          if (mounted && puedeBorrar) {
            await _confirmarEliminarChat(conversacionId, nombreUsuario);
          }
          return;
        }

        if (response.statusCode != 200) {
          throw Exception('HTTP ${response.statusCode}');
        }

        if (response.statusCode == 200) {
          if (!mounted) return;
          setState(() {
            _conversaciones
                .removeWhere((c) => c['id'].toString() == conversacionId);
          });
          print('>>> 🗑️ BORRADO LOCAL: $conversacionId. Quedan ${_conversaciones.length} conversaciones');

          // 🔥 BORRAR LA CACHÉ LOCAL DE ESTE CHAT
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove('chat_cache_$conversacionId');
          print('>>> 🗑️ Caché local borrada para chat $conversacionId');

          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
                content:
                    Text(AppLocalizations.of(context)!.chatEliminado),
                backgroundColor: Colors.grey),
          );
        }
      } catch (e) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
                AppLocalizations.of(context)!.errorGenerico(e.toString())),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(190),
        child: ClipPath(
          clipper: _BottomWaveClipper(),
          child: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF0F2A47),
                  Color(0xFF0A1929),
                ],
              ),
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [
                                Color(0xFF3B82F6),
                                Color(0xFF1A56DB)
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF3B82F6)
                                    .withValues(alpha: 0.6),
                                blurRadius: 15,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.chat_bubble_outline,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                AppLocalizations.of(context)!.mensajes,
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                              Text(
                                AppLocalizations.of(context)!
                                    .chateaConCompradoresVendedores,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.white.withValues(alpha: 0.6),
                                ),
                              ),
                            ],
                          ),
                        ),
                        _buildTabChip(
                            AppLocalizations.of(context)!.tabChats, 0),
                        const SizedBox(width: 6),
                        _buildTabChip(
                            AppLocalizations.of(context)!.tabAgenda, 1),
                      ],
                    ),

                    Transform.translate(
                      offset: const Offset(0, -8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _buildTabChip(
                              AppLocalizations.of(context)!.tabEncuentros, 2),
                          const SizedBox(width: 30),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: Image.asset(
                'assets/images/fondo_montanas.jpg',
                fit: BoxFit.cover,
                cacheWidth: 800,
                opacity: const AlwaysStoppedAnimation(0.35),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
          Positioned.fill(
            child: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xCC0A1628),
                    Color(0xAA0F2447),
                    Color(0xEE0A1628),
                  ],
                  stops: [0.0, 0.5, 1.0],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 190),
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  )
                : TabBarView(
                    controller: _tabController,
                    children: [
                      RepaintBoundary(child: _buildTabChats(user)),
                      RepaintBoundary(child: _buildTabAgenda()),
                      RepaintBoundary(child: _buildTabEncuentros()),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  // ===== TAB CHIP =====
  Widget _buildTabChip(String label, int index) {
    return AnimatedBuilder(
      animation: _tabController.animation!,
      builder: (context, _) => _buildTabChipInterno(label, index),
    );
  }

  Widget _buildTabChipInterno(String label, int index) {
    final animValue = _tabController.animation?.value ?? 0.0;
    final isActive = animValue.round() == index;
    return GestureDetector(
      onTap: () {
        _tabController.animateTo(index);
        if (index == 2) {
          _cargarEncuentrosSemana();
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: isActive
              ? const LinearGradient(
                  colors: [Color(0xFF3B82F6), Color(0xFF1A56DB)],
                )
              : null,
          color: isActive ? null : Colors.transparent,
          boxShadow: isActive
              ? [
                  BoxShadow(
                    color: const Color(0xFF3B82F6).withValues(alpha: 0.6),
                    blurRadius: 15,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isActive
                ? Colors.white
                : Colors.white.withValues(alpha: 0.6),
            fontSize: 13,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }

  // ===== TAB CHATS =====
  String _textoVistaPrevia(String? texto, AppLocalizations l10n) {
    if (texto == null || texto.trim().isEmpty) return l10n.sinMensajes;

    return switch (texto.split('||').elementAtOrNull(1)) {
      'ENCUENTRO_PROPUESTA' ||
      'ENCUENTRO_CONTRAPROPUESTA' => l10n.chatMeetingProposalTitle,
      'ENCUENTRO_ACEPTADO' => l10n.chatProposalAcceptedNotice,
      'ENCUENTRO_RECHAZADO' => l10n.chatProposalRejected,
      'CERRAR_TRATO' => l10n.chatWaitingDealConfirmation,
      'TRATO_CERRADO' => l10n.chatDealClosedTitle,
      'TRATO_CANCELADO' => l10n.chatMeetingCancelledReopened,
      'ENCUENTRO_NO_PRESENTADO' => l10n.chatMeetingNotHeld,
      'ESCUDO_RECHAZADO' => l10n.chatShieldRejected,
      'SEGUIR_CONVERSANDO' => l10n.chatUserWantsToContinueTalking,
      'AMBOS_SEGUIR_CONVERSANDO' => l10n.chatBothContinueTalking,
      'ARTICULO_VENDIDO' => l10n.chatItemSold,
      'UBICACION' => l10n.chatLocationShared,
      'PORTAFOLIO' => l10n.chatPortfolioShared,
      'CALIFICACION_REALIZADA' => l10n.chatRatingThankYou,
      _ => texto,
    };
  }

  Widget _buildTabChats(User? user) {
    if (_conversaciones.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.chat_bubble_outline,
                size: 80, color: Colors.white.withValues(alpha: 0.3)),
            const SizedBox(height: 16),
            Text(
              AppLocalizations.of(context)!.noTienesConversaciones,
              style: TextStyle(
                  fontSize: 16, color: Colors.white.withValues(alpha: 0.6)),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: _conversaciones.length,
      itemBuilder: (context, index) {
        final chat = _conversaciones[index];
        final l10n = AppLocalizations.of(context)!;
        final otroUsuario = (chat['usuario1_id'] == user?.uid
                ? chat['nombre2']
                : chat['nombre1']) ??
            l10n.usuario;
        final otroUsuarioId = (chat['usuario1_id'] == user?.uid
                ? chat['usuario2_id']
                : chat['usuario1_id'])
            ?.toString() ?? '';
        final productoNombre = chat['producto_nombre'] ?? l10n.producto;
        final ultimoMensaje = ChatScreen.textoMensajeRevision(
          l10n,
          _textoVistaPrevia(chat['ultimo_mensaje']?.toString(), l10n),
          chat['ultimo_mensaje_usuario_id']?.toString(),
          otroUsuarioId,
        );
        final conversacionId = chat['id'].toString();

        // 🔥 DETECTAR SI HAY MENSAJES NUEVOS
        bool hayMensajesNuevos = false;
        bool esArticuloVendido = false;
        final bool hayEncuentroPendiente = chat['encuentroPendiente'] == true;
        try {
          final ultimaFechaStr = chat['ultima_fecha']?.toString();
          final miUltimoLeidoStr = chat['mi_ultimo_leido']?.toString();

          if (ultimaFechaStr != null && miUltimoLeidoStr != null) {
            final ultimaFecha = DateTime.parse(ultimaFechaStr);
            final miUltimoLeido = DateTime.parse(miUltimoLeidoStr);

            final ultimoMensajeEsMio = chat['ultimo_mensaje_usuario_id'] == user?.uid;
            hayMensajesNuevos = ultimaFecha.isAfter(miUltimoLeido) && !ultimoMensajeEsMio;

            // 🔥 DETECTAR SI EL ÚLTIMO MENSAJE ES DE ARTÍCULO VENDIDO
            final ultimoTexto = chat['ultimo_mensaje']?.toString() ?? '';
            if (ultimoTexto.startsWith('||ARTICULO_VENDIDO||')) {
              esArticuloVendido = true;
            }
          }
        } catch (e) {
          print('Error al calcular mensajes nuevos: $e');
        }

        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: GestureDetector(
            onTapDown: (_) {
              setState(() => _chatPresionadoId = conversacionId);
            },
            onTapCancel: () {
              if (_chatPresionadoId == conversacionId) {
                setState(() => _chatPresionadoId = null);
              }
            },
            onLongPress: () {
              if (_chatPresionadoId == conversacionId) {
                setState(() => _chatPresionadoId = null);
              }
              _mostrarMenuChat(chat, otroUsuario, conversacionId);
            },
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => ChatScreen(
                    cierrePendienteInicial:
                        chat['cierre_pendiente_otro'] == true,
                    conversacionId: conversacionId,
                    otroUsuario: otroUsuario,
                    otroUsuarioId: otroUsuarioId,
                    nombreProducto: productoNombre,
                    productoImagen: chat['producto_imagen'] ?? '',
                    productoId: chat['producto_id']?.toString() ?? '',
                    productoPrecio:
                        chat['producto_precio']?.toString() ?? '0',
                    productoCategoria: chat['productoCategoria'] ?? '',
                    productoDescripcion: chat['productoDescripcion'] ?? '',
                    productoDireccion: chat['productoDireccion'] ?? '',
                    fotoPerfil: chat['usuario1_id'] == user?.uid
                        ? chat['foto_perfil2'] ?? ''
                        : chat['foto_perfil1'] ?? '',
                    productoImagenesReales:
                        chat['producto_imagenes_reales'] ?? '',
                  ),
                ),
              );

              // 🔥 AL VOLVER DEL CHAT, RECARGAR CONVERSACIONES
              if (mounted) {
                if (_chatPresionadoId == conversacionId) {
                  setState(() => _chatPresionadoId = null);
                }
                await _cargarConversaciones();
              }
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
              foregroundDecoration: _chatPresionadoId == conversacionId
                  ? BoxDecoration(
                      color: const Color(0xFF60A5FA).withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                    )
                  : null,
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                // 🔥 PRIORIDAD: encuentro pendiente (rojo) > mensajes nuevos (azul)
                color: hayEncuentroPendiente
                    ? const Color(0xFFEF4444).withValues(alpha: 0.15)
                    : hayMensajesNuevos
                        ? const Color(0xFF3B82F6).withValues(alpha: 0.15)
                        : Colors.white.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: hayEncuentroPendiente
                      ? const Color(0xFFEF4444)
                      : hayMensajesNuevos
                          ? const Color(0xFF60A5FA)
                          : const Color(0xFF3B82F6).withValues(alpha: 0.4),
                  width: hayEncuentroPendiente
                      ? 2.5
                      : hayMensajesNuevos
                          ? 2.5
                          : 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: hayEncuentroPendiente
                        ? const Color(0xFFEF4444).withValues(alpha: 0.6)
                        : hayMensajesNuevos
                            ? const Color(0xFF3B82F6).withValues(alpha: 0.6)
                            : const Color(0xFF3B82F6).withValues(alpha: 0.2),
                    blurRadius: hayEncuentroPendiente
                        ? 25
                        : hayMensajesNuevos
                            ? 25
                            : 15,
                    spreadRadius: hayEncuentroPendiente
                        ? 3
                        : hayMensajesNuevos
                            ? 3
                            : 1,
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (chat['producto_eliminado'] == true ||
                      _productosEliminadosEnVivo.contains(
                        chat['producto_id']?.toString(),
                      ))
                    Container(
                      margin: const EdgeInsets.only(bottom: 8, left: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.red.shade700,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'Eliminado',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  // 🔥 AVISO DE ENCUENTRO PENDIENTE TIENE PRIORIDAD
                  if (hayEncuentroPendiente || hayMensajesNuevos || esArticuloVendido)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8, left: 4, right: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: hayEncuentroPendiente
                                  ? const Color(0xFFEF4444)
                                  : esArticuloVendido
                                      ? Colors.red
                                      : const Color(0xFF3B82F6),
                              borderRadius: BorderRadius.circular(8),
                              boxShadow: [
                                BoxShadow(
                                  color: (hayEncuentroPendiente
                                          ? const Color(0xFFEF4444)
                                          : esArticuloVendido
                                              ? Colors.red
                                              : const Color(0xFF3B82F6))
                                      .withValues(alpha: 0.7),
                                  blurRadius: 10,
                                  spreadRadius: 1,
                                ),
                              ],
                            ),
                            child: Text(
                              hayEncuentroPendiente
                                  ? AppLocalizations.of(context)!
                                      .encuentroAceptado
                                  : esArticuloVendido
                                      ? AppLocalizations.of(context)!
                                          .articuloVendido
                                      : AppLocalizations.of(context)!
                                          .nuevoMensaje,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                          // 🔥 TEMPORIZADOR A LA DERECHA (solo si hay encuentro aceptado)
                          if (hayEncuentroPendiente &&
                              chat['fechaEncuentro'] != null)
                            Builder(builder: (context) {
                              final fechaStr =
                                  chat['fechaEncuentro']?.toString();
                              // fechaEncuentro viene como "2026-11-08T07:00:00.000Z"
                              // (UTC, pero en realidad es hora CR naive).
                              // Le quitamos la Z y normalizamos el espacio para
                              // que tryParse no falle si viene como "2026-11-08 07:00:00".
                              DateTime? fecha;
                              if (fechaStr != null && fechaStr.isNotEmpty) {
                                final limpio = fechaStr
                                    .replaceAll('Z', '')
                                    .replaceFirst(' ', 'T');
                                fecha = DateTime.tryParse(limpio);
                              }
                              if (fecha == null) return const SizedBox.shrink();
                              return _TemporizadorEncuentro(
                                  fechaEncuentro: fecha);
                            }),
                        ],
                      ),
                    ),
                  Row(
                children: [
                  Stack(
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        padding: const EdgeInsets.all(2),
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [
                              Color(0xFF60A5FA),
                              Color(0xFF3B82F6),
                              Color(0xFF1A56DB),
                            ],
                          ),
                        ),
                        child: Container(
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFF0A1628),
                          ),
                          child: ClipOval(
                            child: chat['producto_imagen'] != null &&
                                    chat['producto_imagen']
                                        .toString()
                                        .isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: chat[
                                                    'producto_imagen_miniatura'] !=
                                                null &&
                                            chat['producto_imagen_miniatura']
                                                .toString()
                                                .isNotEmpty
                                        ? 'https://mimarketplace-production.up.railway.app${chat['producto_imagen_miniatura']}'
                                        : 'https://mimarketplace-production.up.railway.app${chat['producto_imagen']}',
                                    width: 46,
                                    height: 46,
                                    fit: BoxFit.cover,
                                    placeholder: (context, url) => Container(
                                      color: Colors.grey.shade800,
                                      child: const Icon(Icons.image,
                                          color: Colors.grey),
                                    ),
                                    errorWidget: (context, url, error) =>
                                        Container(
                                      color: Colors.grey.shade800,
                                      child: const Icon(Icons.broken_image,
                                          color: Colors.grey),
                                    ),
                                  )
                                : Container(
                                    color: Colors.grey.shade800,
                                    child: const Icon(Icons.person,
                                        color: Colors.white, size: 28),
                                  ),
                          ),
                        ),
                      ),
                      Positioned(
                        bottom: 2,
                        right: 2,
                        child: Container(
                          width: 16,
                          height: 16,
                          decoration: BoxDecoration(
                            color: const Color(0xFF22C55E),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF0A1628),
                              width: 2.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF22C55E)
                                    .withValues(alpha: 0.7),
                                blurRadius: 8,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          otroUsuario,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                            color: Colors.white,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          productoNombre,
                          style: const TextStyle(
                            fontSize: 14,
                            color: Colors.white,
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          ultimoMensaje,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.5),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.15),
                          ),
                        ),
                        child: InkWell(
                          onTap: () {
                            final fotoVendedor =
                                chat['usuario1_id'] == user?.uid
                                    ? chat['foto_perfil2'] ?? ''
                                    : chat['foto_perfil1'] ?? '';
                            _guardarEnAgenda({
                              'otroUsuario': otroUsuario,
                              'otroUsuarioId': otroUsuarioId,
                              'productoNombre': productoNombre,
                              'ultimoMensaje': chat['ultimo_mensaje'],
                              'productoImagen':
                                  chat['producto_imagen'] ?? '',
                              'productoImagenMiniatura':
                                  chat['producto_imagen_miniatura'] ?? '',
                              'conversacionId': conversacionId,
                              'fotoPerfil': fotoVendedor,
                            });
                          },
                          child: const Icon(
                            Icons.bookmark_add,
                            color: Color(0xFF60A5FA),
                            size: 22,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _tocarPapelera(conversacionId, otroUsuario),
                        child: AnimatedScale(
                          duration: const Duration(milliseconds: 45),
                          curve: Curves.easeOut,
                          scale: _papelerasResaltadas.contains(conversacionId)
                              ? 0.88
                              : 1.0,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 45),
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: _papelerasResaltadas.contains(conversacionId)
                                  ? const Color(0xFF991B1B)
                                  : Colors.white.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _papelerasResaltadas.contains(conversacionId)
                                    ? const Color(0xFFFFA5A5)
                                    : Colors.white.withValues(alpha: 0.15),
                              ),
                            ),
                            child: Icon(
                              Icons.delete_outline,
                              color: _papelerasResaltadas.contains(conversacionId)
                                  ? Colors.white
                                  : const Color(0xFFEF4444),
                              size: 22,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.chevron_right,
                    color: Colors.white54,
                    size: 22,
                  ),
                ],
              ),
                ],
              ),
            ),
                // 🔥 ÍCONO DE FIJADO EN LA ESQUINA SUPERIOR IZQUIERDA DE LA TARJETA
                if (chat['fijada'] == true)
                  Positioned(
                    top: -8,
                    left: -8,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3B82F6),
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            blurRadius: 4,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.push_pin,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // ===== TAB AGENDA =====
  Widget _buildTabAgenda() {
    final query = _busquedaAgenda.toLowerCase().trim();

    final agendaFiltrada = query.isEmpty
        ? _agenda
        : _agenda.where((item) {
            // 🔥 El backend devuelve snake_case: otro_usuario
            final nombre =
                (item['otro_usuario'] ?? item['otroUsuario'] ?? '')
                    .toString()
                    .toLowerCase();

            // 🔥 El backend devuelve productos_lista
            final lista = item['productos_lista'] ?? item['productos'];
            final nombresProductos = lista is List
                ? lista
                    .map((p) => (p['productoNombre'] ??
                            p['producto_nombre'] ??
                            '')
                        .toString()
                        .toLowerCase())
                    .join(' ')
                : (item['producto_nombre'] ?? '').toString().toLowerCase();

            return nombre.contains(query) ||
                nombresProductos.contains(query);
          }).toList();

    return Column(
      children: [
        // 🔍 Barra de búsqueda
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                  blurRadius: 15,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: Row(
              children: [
                Icon(
                  Icons.search,
                  color: Colors.white.withValues(alpha: 0.7),
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _busquedaAgendaController,
                    onChanged: (value) {
                      setState(() {
                        _busquedaAgenda = value;
                      });
                    },
                    style: const TextStyle(
                        color: Colors.white, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: AppLocalizations.of(context)!
                          .buscarContactosProductos,
                      hintStyle: TextStyle(
                        color: Colors.white.withValues(alpha: 0.5),
                        fontSize: 14,
                      ),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding:
                          const EdgeInsets.symmetric(vertical: 12),
                    ),
                  ),
                ),
                if (_busquedaAgenda.isNotEmpty)
                  GestureDetector(
                    onTap: () {
                      _busquedaAgendaController.clear();
                      setState(() {
                        _busquedaAgenda = '';
                      });
                    },
                    child: Icon(
                      Icons.clear,
                      color: Colors.white.withValues(alpha: 0.7),
                      size: 20,
                    ),
                  ),
              ],
            ),
          ),
        ),

        // 📋 Lista
        Expanded(
          child: agendaFiltrada.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _busquedaAgenda.isEmpty
                            ? Icons.bookmark_border
                            : Icons.search_off,
                        size: 80,
                        color: Colors.white.withValues(alpha: 0.3),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _busquedaAgenda.isEmpty
                            ? AppLocalizations.of(context)!
                                .noHayContactosGuardados
                            : AppLocalizations.of(context)!
                                .noHayResultadosPara(_busquedaAgenda),
                        style: TextStyle(
                          fontSize: 16,
                          color: Colors.white.withValues(alpha: 0.6),
                        ),
                        textAlign: TextAlign.center,
                      ),
                      if (_busquedaAgenda.isEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          AppLocalizations.of(context)!
                              .tocaBotonParaGuardarContacto,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.4),
                          ),
                        ),
                      ],
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  itemCount: agendaFiltrada.length,
                  itemBuilder: (context, index) {
                    final item = agendaFiltrada[index];
                    
                    // 🔥 LEER CAMPOS CON SNAKE_CASE (como los devuelve el backend)
                    final otroUsuario = item['otro_usuario'] ??
                        AppLocalizations.of(context)!.usuario;
                    final ultimoGuardado = item['ultimo_mensaje']?.toString();
                    final ultimoMensaje = _textoVistaPrevia(
                      ultimoGuardado == 'Sin mensajes' ? null : ultimoGuardado,
                      AppLocalizations.of(context)!,
                    );
                    final fotoPerfil = item['foto_perfil'] ?? '';
                    final conversacionId = item['conversacion_id']?.toString() ?? '';
                    final fechaGuardado = item['fecha_guardado']?.toString();
                    
                    // 🔥 productos viene como array del backend
                    final productos = (item['productos'] as List?) ?? [];
                    final primerProducto = productos.isNotEmpty
                        ? Map<String, dynamic>.from(productos.first)
                        : <String, dynamic>{};

                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: GestureDetector(
                 onTap: () {
  // Obtener directamente el UID permanente guardado en agenda
  String vendedorId = item['vendedor_id']?.toString() ?? '';

  // Compatibilidad con contactos antiguos que todavía no tengan UID
  if (vendedorId.isEmpty) {
    final user = FirebaseAuth.instance.currentUser;

    final chat = _conversaciones.firstWhere(
      (c) => c['id']?.toString() == conversacionId,
      orElse: () => <String, dynamic>{},
    );

    if (chat.isNotEmpty && user != null) {
      vendedorId = chat['usuario1_id'] == user.uid
          ? chat['usuario2_id']?.toString() ?? ''
          : chat['usuario1_id']?.toString() ?? '';
    }
  }

  if (vendedorId.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.chatListSellerNotFound),
      ),
    );
    return;
  }

  Navigator.push(
    context,
    MaterialPageRoute(
      builder: (context) => PortafolioVendedorScreen(
        vendedorId: vendedorId,
        vendedorNombre: otroUsuario.toString(),
        vendedorFoto: fotoPerfil.toString(),
      ),
    ),
  );
},
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: const Color(0xFF3B82F6)
                                  .withValues(alpha: 0.4),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF3B82F6)
                                    .withValues(alpha: 0.2),
                                blurRadius: 15,
                                spreadRadius: 1,
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 60,
                                height: 60,
                                padding: const EdgeInsets.all(2),
                                decoration: const BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: LinearGradient(
                                    colors: [
                                      Color(0xFF60A5FA),
                                      Color(0xFF3B82F6),
                                      Color(0xFF1A56DB),
                                    ],
                                  ),
                                ),
                                child: Container(
                                  decoration: const BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: Color(0xFF0A1628),
                                  ),
                                  child: ClipOval(
                                    child: fotoPerfil.toString().isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl:
                                                'https://mimarketplace-production.up.railway.app$fotoPerfil',
                                            width: 56,
                                            height: 56,
                                            fit: BoxFit.cover,
                                            placeholder: (_, _) => Container(
                                              color: Colors.grey.shade800,
                                              child: const Icon(
                                                  Icons.person,
                                                  color: Colors.grey),
                                            ),
                                            errorWidget: (_, _, _) =>
                                                Container(
                                              color: Colors.grey.shade800,
                                              child: const Icon(
                                                  Icons.person,
                                                  color: Colors.grey),
                                            ),
                                          )
                                        : Container(
                                            color: Colors.grey.shade800,
                                            child: const Icon(Icons.person,
                                                color: Colors.white,
                                                size: 28),
                                          ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      otroUsuario,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 17,
                                        color: Colors.white,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        const Icon(Icons.shopping_bag,
                                            size: 14,
                                            color: Color(0xFF60A5FA)),
                                        const SizedBox(width: 4),
                                        Expanded(
                                          child: Text(
                                            productos
                                                .map((p) =>
                                                    p['productoNombre'] ??
                                                    AppLocalizations.of(
                                                            context)!
                                                        .producto)
                                                .join(' · '),
                                            style: const TextStyle(
                                              fontSize: 13,
                                              color: Color(0xFF60A5FA),
                                              fontWeight: FontWeight.w600,
                                            ),
                                            maxLines: 1,
                                            overflow:
                                                TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      ultimoMensaje,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: Colors.white
                                            .withValues(alpha: 0.5),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      _formatearFecha(fechaGuardado),
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: Colors.white
                                            .withValues(alpha: 0.4),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.all(6),
                                decoration: BoxDecoration(
                                  color:
                                      Colors.white.withValues(alpha: 0.08),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: Colors.white
                                        .withValues(alpha: 0.15),
                                  ),
                                ),
                                child: InkWell(
                                  onTap: () {
                                    _eliminarDeAgenda(item['id']);
                                  },
                                  child: const Icon(
                                    Icons.delete_outline,
                                    color: Color(0xFFEF4444),
                                    size: 22,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Future<void> _cargarEncuentrosSemana() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/encuentros/semana/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        if (mounted) {
          setState(() {
            _encuentrosSemana = data
                .map((item) => Map<String, dynamic>.from(item))
                .toList();
          });
        }
        print('>>> 📅 Encuentros semana cargados: ${data.length}');
      }
    } catch (e) {
      print('Error al cargar encuentros de la semana: $e');
    }
  }

  // ===== TAB ENCUENTROS (SEMANARIO) =====
  Widget _buildTabEncuentros() {
    final l10n = AppLocalizations.of(context)!;
    final dias = [
      l10n.lun,
      l10n.mar,
      l10n.mie,
      l10n.jue,
      l10n.vie,
      l10n.sab,
      'Dom',
    ];
    final horas = List<int>.generate(24, (i) => i);

    // Calcular el lunes de la semana actual
    final ahora = DateTime.now();
    // weekday: 1=lunes ... 7=domingo
    // Queremos el lunes de ESTA semana. Si hoy es domingo (7),
    // el lunes de esta semana fue hace 6 días.
    final offsetLunes = ahora.weekday == 7 ? -6 : 1 - ahora.weekday;
    final lunes = DateTime(ahora.year, ahora.month, ahora.day)
        .add(Duration(days: offsetLunes));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: const Color(0xFF3B82F6).withValues(alpha: 0.4),
            width: 1.5,
          ),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 50,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1A56DB),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(16),
                    ),
                  ),
                  child: const Center(
                    child: Icon(Icons.access_time,
                        color: Colors.white, size: 18),
                  ),
                ),
                ...List.generate(7, (i) {
                  return Expanded(
                    child: Container(
                      height: 40,
                      decoration: const BoxDecoration(
                        color: Color(0xFF1A56DB),
                      ),
                      child: Center(
                        child: Text(
                          dias[i],
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                  );
                }),
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1A56DB),
                    borderRadius: BorderRadius.only(
                      topRight: Radius.circular(16),
                    ),
                  ),
                ),
              ],
            ),
            ...horas.map((h) {
              return Row(
                children: [
                  Container(
                    width: 50,
                    height: 50,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      border: Border(
                        top: BorderSide(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        '${h.toString().padLeft(2, '0')}:00',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  ...List.generate(7, (i) {
                    final diaCelda = lunes.add(Duration(days: i));
                    // Buscar si hay un encuentro en esta celda (día + hora)
                    final encuentroEnCelda = _encuentrosSemana.where((e) {
                      final fechaStr = e['fecha_encuentro']?.toString();
                      if (fechaStr == null) return false;
                      final fecha = DateTime.tryParse(fechaStr);
                      if (fecha == null) return false;
                      return fecha.year == diaCelda.year &&
                          fecha.month == diaCelda.month &&
                          fecha.day == diaCelda.day &&
                          fecha.hour == h;
                    }).toList();

                    final hayEncuentro = encuentroEnCelda.isNotEmpty;

                    return Expanded(
                      child: Container(
                        height: 50,
                        decoration: BoxDecoration(
                          color: hayEncuentro
                              ? const Color(0xFFEF4444).withValues(alpha: 0.7)
                              : null,
                          border: Border(
                            top: BorderSide(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                            left: BorderSide(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                          ),
                        ),
                        child: hayEncuentro
                            ? const Center(
                                child: Icon(
                                  Icons.event,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              )
                            : null,
                      ),
                    );
                  }),
                  GestureDetector(
                    onTap: () => _mostrarDetalleEncuentros(h, lunes),
                    child: Container(
                      width: 40,
                      height: 50,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        border: Border(
                          top: BorderSide(
                            color: Colors.white.withValues(alpha: 0.1),
                          ),
                        ),
                      ),
                      child: Center(
                        child: Icon(
                          Icons.info_outline,
                          color: Colors.white.withValues(alpha: 0.7),
                          size: 18,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }

    // 🔥 MODAL DE DETALLE: días de la semana + producto agendado a esa hora
  void _mostrarDetalleEncuentros(int hora, DateTime lunes) {
    final l10n = AppLocalizations.of(context)!;
    final nombresDias = [
      l10n.lun,
      l10n.mar,
      l10n.mie,
      l10n.jue,
      l10n.vie,
      l10n.sab,
      'Dom',
    ];

    final List<Map<String, dynamic>?> productoPorDia = List.generate(7, (i) {
      final dia = lunes.add(Duration(days: i));
      final enc = _encuentrosSemana.where((e) {
        final fechaStr = e['fecha_encuentro']?.toString();
        if (fechaStr == null) return false;
        final fecha = DateTime.tryParse(fechaStr);
        if (fecha == null) return false;
        return fecha.year == dia.year &&
            fecha.month == dia.month &&
            fecha.day == dia.day &&
            fecha.hour == hora;
      }).toList();

      if (enc.isEmpty) return null;

      final e = enc.first;
      return {
        'producto': e['producto_nombre'] ?? 'Producto',
        'otro_usuario_id': e['usuario1_id'] ==
                FirebaseAuth.instance.currentUser?.uid
            ? e['usuario2_id']
            : e['usuario1_id'],
      };
    });

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0A1628),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.info_outline,
                        color: Color(0xFF60A5FA), size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Encuentros a las ${hora.toString().padLeft(2, '0')}:00',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Divider(color: Colors.white24),
                const SizedBox(height: 8),
                ...List.generate(7, (i) {
                  final dia = lunes.add(Duration(days: i));
                  final producto = productoPorDia[i];
                  final fechaTxt =
                      '${dia.day.toString().padLeft(2, '0')}/${dia.month.toString().padLeft(2, '0')}';
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 80,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                nombresDias[i],
                                style: const TextStyle(
                                  color: Color(0xFF60A5FA),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                fechaTxt,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.4),
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: producto != null
                                  ? const Color(0xFFEF4444)
                                      .withValues(alpha: 0.25)
                                  : Colors.white.withValues(alpha: 0.04),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: producto != null
                                    ? const Color(0xFFEF4444)
                                    : Colors.white.withValues(alpha: 0.1),
                                width: 1,
                              ),
                            ),
                            child: Text(
                              producto != null
                                  ? (producto['producto'] ?? 'Producto')
                                  : '—',
                              style: TextStyle(
                                color: producto != null
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.3),
                                fontSize: 12,
                                fontWeight: producto != null
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatearFecha(String? fecha) {
    final l10n = AppLocalizations.of(context)!;
    if (fecha == null) return l10n.fechaDesconocida;
    try {
      final date = DateTime.parse(fecha);
      final now = DateTime.now();
      final diff = now.difference(date);
      if (diff.inDays > 0) {
        return l10n.haceDias(diff.inDays);
      } else if (diff.inHours > 0) {
        return l10n.haceHoras(diff.inHours);
      } else if (diff.inMinutes > 0) {
        return l10n.haceMinutos(diff.inMinutes);
      } else {
        return l10n.haceUnosSegundos;
      }
    } catch (e) {
      return l10n.fechaDesconocida;
    }
  }
}

// ============================================================
// 🎨 WAVE CLIPPER
// ============================================================
class _BottomWaveClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    path.lineTo(0, size.height - 20);
    path.quadraticBezierTo(
      size.width * 0.5,
      size.height + 15,
      size.width,
      size.height - 20,
    );
    path.lineTo(size.width, 0);
    path.close();
    return path;
  }

  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => false;
}

// ⏱️ Temporizador de cuenta regresiva con ":" parpadeante
class _TemporizadorEncuentro extends StatefulWidget {
  final DateTime fechaEncuentro;
  const _TemporizadorEncuentro({required this.fechaEncuentro});

  @override
  State<_TemporizadorEncuentro> createState() => _TemporizadorEncuentroState();
}

class _TemporizadorEncuentroState extends State<_TemporizadorEncuentro>
    with SingleTickerProviderStateMixin {
  late AnimationController _parpadeoController;
  late String _horas;
  late String _minutos;

  @override
  void initState() {
    super.initState();
    _parpadeoController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    final (horas, minutos) = _calcularTiempo();
    _horas = horas;
    _minutos = minutos;

    _parpadeoController
      ..addListener(_actualizarTiempo)
      ..repeat(reverse: true);
  }

  (String, String) _calcularTiempo() {
    final diferencia = widget.fechaEncuentro.difference(DateTime.now());
    final totalMinutos = diferencia.isNegative ? 0 : diferencia.inMinutes;
    final horas = (totalMinutos ~/ 60).toString().padLeft(2, '0');
    final minutos = (totalMinutos % 60).toString().padLeft(2, '0');
    return (horas, minutos);
  }

  void _actualizarTiempo() {
    final (horas, minutos) = _calcularTiempo();
    if (horas == _horas && minutos == _minutos) return;

    setState(() {
      _horas = horas;
      _minutos = minutos;
    });
  }

  @override
  void dispose() {
    _parpadeoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFFEF4444).withValues(alpha: 0.6),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.timer_outlined, size: 12, color: Color(0xFFFCA5A5)),
          const SizedBox(width: 4),
          Text(
            _horas,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
          // 🔥 ":" que aparece y desaparece
          FadeTransition(
            opacity: _parpadeoController,
            child: const Text(
              ':',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Text(
            _minutos,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}