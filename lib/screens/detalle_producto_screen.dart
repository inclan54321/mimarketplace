import 'package:flutter/material.dart';
import '../l10n/generated/app_localizations.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/producto.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'dart:async';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'chat_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:share_plus/share_plus.dart';
import 'package:flutter_phoenix/flutter_phoenix.dart';
import 'perfil_vendedor_screen.dart';
import 'editar_producto_screen.dart';
import 'portafolio_vendedor_screen.dart'; // 🔥 NUEVO
import 'package:audioplayers/audioplayers.dart';
import 'package:shared_preferences/shared_preferences.dart';


class DetalleProductoScreen extends StatefulWidget {
  static final _productosNoDisponibles = StreamController<int>.broadcast();

  static Stream<int> get productosNoDisponibles =>
      _productosNoDisponibles.stream;
  final Producto producto;
  final VoidCallback? onBloqueoCambiado; // ✅ ESTE PARÁMETRO ES OBLIGATORIO
  final bool reproducirAudio; // 🔊 false cuando se entra desde la imagen destacada

  const DetalleProductoScreen({
    super.key,
    required this.producto,
    this.onBloqueoCambiado, // ✅ ESTO VA AQUÍ
    this.reproducirAudio = true,
    this.productoYaValidado = false,
  });

  final bool productoYaValidado;
  static final Set<NavigatorState> _validacionesEnCurso = {};

  static Future<void> abrirVerificado(
    BuildContext context, {
    required Producto producto,
    VoidCallback? onNoDisponible,
    VoidCallback? onBloqueoCambiado,
    bool reproducirAudio = true,
  }) async {
    final navegador = Navigator.of(context);
    if (!_validacionesEnCurso.add(navegador)) return;

    final ruta = ModalRoute.of(context);
    final usuario = FirebaseAuth.instance.currentUser;

    try {
      final token = await usuario?.getIdToken();
      final respuesta = await http.get(
        Uri.https(
          'mimarketplace-production.up.railway.app',
          '/api/productos/${producto.id}',
        ),
        headers: {
          if (token != null) 'Authorization': 'Bearer $token',
        },
      ).timeout(const Duration(seconds: 8));

      if (!context.mounted ||
          ruta?.isCurrent == false ||
          FirebaseAuth.instance.currentUser?.uid != usuario?.uid) {
        return;
      }

      Map<String, dynamic>? datos;
      if (respuesta.statusCode == 200) {
        datos = jsonDecode(respuesta.body) as Map<String, dynamic>;
      } else if (respuesta.statusCode != 404 &&
          respuesta.statusCode != 410) {
        throw StateError('HTTP ${respuesta.statusCode}');
      }

      if (datos == null ||
          datos['vendido'] == true ||
          datos['estado'] != 'activo' ||
          datos['estado_moderacion'] != 'aprobado') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.productoNoDisponible),
          ),
        );
        onNoDisponible?.call();
        return;
      }

      final actualizado = Producto.fromJson(datos);
      await navegador.push<void>(
        MaterialPageRoute(
          builder: (_) => DetalleProductoScreen(
            producto: actualizado,
            onBloqueoCambiado: onBloqueoCambiado,
            reproducirAudio: reproducirAudio,
            productoYaValidado: true,
          ),
        ),
      );
    } catch (_) {
      if (!context.mounted || ruta?.isCurrent == false) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            AppLocalizations.of(context)!.productoErrorComprobarDisponibilidad,
          ),
        ),
      );
    } finally {
      _validacionesEnCurso.remove(navegador);
    }
  }

  @override
  State<DetalleProductoScreen> createState() => _DetalleProductoScreenState();
}

class _DetalleProductoScreenState extends State<DetalleProductoScreen> {
  // 🔥 FOTO DEL VENDEDOR CARGADA LOCALMENTE
  String _fotoVendedorLocal = '';
  bool _isFavorito = false;
  final String _usuarioId = FirebaseAuth.instance.currentUser?.uid ?? '';
  int _imagenActual = 0;
  final PageController _pageController = PageController();
  late Producto _producto;
  bool _productoNoDisponible = false;

  Future<void> _mostrarProductoNoDisponible() async {
    setState(() => _productoNoDisponible = true);
    _autoScrollTimer?.cancel();
    await _audioPlayer.stop();
  }

  // 🔊 AUDIO DEL PRODUCTO (se reproduce al entrar al detalle)
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _audioIniciado = false;
  
  // 🔥 NUEVO: GUARDAR UBICACIÓN EN CACHÉ LOCAL
  String? _ubicacionCache;
  bool _cargandoUbicacion = false;

  // 🔥 AUTO-SCROLL DE LA DESCRIPCIÓN
  final ScrollController _descripcionController = ScrollController();
  Timer? _autoScrollTimer;
  bool _scrollTerminado = false;
  bool _usuarioIntervino = false; // 🔥 El usuario tocó y paró la animación

  Future<void> _cargarFotoVendedorSiFalta() async {
    if (_fotoVendedorLocal.isNotEmpty) return;
    final vendedorId = _producto.vendedorId ?? '';
    if (vendedorId.isEmpty) return;

    try {
      final token = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (token == null) return;

      final response = await http.get(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/perfil/foto/$vendedorId',
        ),
        headers: {'Authorization': 'Bearer $token'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (mounted) {
          setState(() {
            _fotoVendedorLocal = data['foto_perfil'] ?? '';
          });
        }
      }
    } catch (e) {
      print('Error al cargar foto del vendedor: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    _producto = widget.producto;
    _fotoVendedorLocal = widget.producto.vendedorFoto ?? '';
    unawaited(_conectarEdicionProducto());
    if (!widget.productoYaValidado) {
      _recargarProductoFresco();
    }
    _iniciarAudioSiCorresponde();
    _verificarFavorito();
    _cargarFotoVendedorSiFalta();
    _registrarVista();
    
    // 🔥 SI YA TIENE PROVINCIA/CANTÓN, USAR ESO SIN LLAMAR A NOMINATIM
    if ((_producto.provincia ?? '').isNotEmpty && (_producto.canton ?? '').isNotEmpty) {
      _ubicacionCache = '${_producto.provincia}, ${_producto.canton}';
    } else {
      // 🔥 SOLO LLAMAR UNA VEZ AL INICIO
      _cargarUbicacionUnaVez();
    }

    // 🔥 Iniciar el auto-scroll después de que se dibuje la descripción
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _iniciarAutoScroll();
    });
  }

  // 🔊 Reproduce el audio del producto al entrar al detalle.
  // No se reproduce si se entró desde la imagen destacada (ya sonó allí).
  Future<void> _iniciarAudioSiCorresponde() async {
    if (_audioIniciado) return;

    if (!widget.reproducirAudio) {
      print('>>> 🔊 Audio NO se reproduce: se entró desde la imagen destacada');
      return;
    }

    final audio = _producto.audioUrl ?? '';
    if (audio.isEmpty) {
      print('>>> 🔊 Producto sin audio, todo queda igual');
      return;
    }

    _audioIniciado = true;
    try {
      final urlCompleta = audio.startsWith('http')
          ? audio
          : 'https://mimarketplace-production.up.railway.app$audio';
      print('>>> 🔊 Reproduciendo audio del producto: $urlCompleta');
      await _audioPlayer.play(UrlSource(urlCompleta));
    } catch (e) {
      print('>>> ❌ Error al reproducir audio del producto: $e');
    }
  }

  WebSocketChannel? _canalEdicionProducto;
  StreamSubscription<dynamic>? _eventosEdicionProducto;
  Timer? _reintentoEdicionProducto;
  Future<void>? _recargaProductoEnCurso;
  bool _hayRecargaProductoPendiente = false;
  bool _avisarEdicionProducto = false;

  Future<void> _conectarEdicionProducto() async {
    final cuenta = FirebaseAuth.instance.currentUser;
    if (!mounted || cuenta == null || _canalEdicionProducto != null) return;

    final productoId = _producto.id.toString();
    final canal = WebSocketChannel.connect(Uri(
      scheme: 'wss',
      host: 'mimarketplace-production.up.railway.app',
      path: '/ws/chat',
      queryParameters: {'producto_id': productoId},
    ));
    _canalEdicionProducto = canal;

    void reconectar() {
      if (!mounted || !identical(_canalEdicionProducto, canal)) return;
      final codigo = canal.closeCode;
      _cerrarEdicionProducto();
      if (codigo != 1008) {
        _reintentoEdicionProducto = Timer(
          const Duration(seconds: 5),
          _conectarEdicionProducto,
        );
      }
    }

    _eventosEdicionProducto = canal.stream.listen((dato) {
      if (!mounted || _producto.id.toString() != productoId || dato is! String) return;

      try {
        final evento = jsonDecode(dato);
        if (evento is! Map || evento['producto_id'] != productoId) return;

        if (evento['tipo'] == 'producto_suscrito') {
          unawaited(_recargarProductoFresco());
        } else if (evento['tipo'] == 'producto_editado') {
          _avisarEdicionProducto = true;
          unawaited(_recargarProductoFresco());
        }
      } catch (error) {
        debugPrint('Error leyendo evento de producto: $error');
      }
    }, onError: (Object _) => reconectar(), onDone: reconectar);

    try {
      final resultados = await Future.wait<Object?>([
        cuenta.getIdToken(),
        canal.ready.timeout(const Duration(seconds: 10)).then((_) => null),
      ]);
      final token = resultados.first as String?;

      if (!mounted || !identical(_canalEdicionProducto, canal)) return;
      if (token == null || FirebaseAuth.instance.currentUser?.uid != cuenta.uid) {
        _cerrarEdicionProducto();
        return;
      }

      canal.sink.add(jsonEncode({'tipo': 'autenticacion', 'token': token}));
    } catch (_) {
      reconectar();
    }
  }

  void _cerrarEdicionProducto() {
    _reintentoEdicionProducto?.cancel();
    _reintentoEdicionProducto = null;
    final canal = _canalEdicionProducto;
    _canalEdicionProducto = null;

    unawaited(_eventosEdicionProducto?.cancel());
    _eventosEdicionProducto = null;

    if (canal != null) {
      unawaited(canal.sink.close().then<void>((_) {}, onError: (Object _) {}));
    }
  }

  Future<void> _recargarProductoFresco() {
    _hayRecargaProductoPendiente = true;
    return _recargaProductoEnCurso ??= _procesarRecargasDeProducto();
  }

  Future<void> _procesarRecargasDeProducto() async {
    try {
      while (mounted && _hayRecargaProductoPendiente) {
        _hayRecargaProductoPendiente = false;
        final avisar = _avisarEdicionProducto;
        _avisarEdicionProducto = false;
        final anterior = _producto;

        await _consultarProductoFresco();

        if (mounted && avisar && !identical(anterior, _producto) &&
            ModalRoute.of(context)?.isCurrent == true) {
          final mensaje = anterior.precio != _producto.precio
              ? 'El precio cambió de ₡${anterior.precio} a ₡${_producto.precio}.'
              : 'El vendedor actualizó esta publicación.';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(mensaje)),
          );
        }
      }
    } finally {
      _recargaProductoEnCurso = null;
    }
  }

  Future<void> _consultarProductoFresco() async {
    print('>>> RECARGANDO PRODUCTO FRESCO - id: ${_producto.id}');
    try {
      final r = await http.get(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/productos/${_producto.id}',
        ),
      );
      print('>>> FRESCO status: ${r.statusCode}');
      if (!mounted) return;

      if (r.statusCode == 404 || r.statusCode == 410) {
        DetalleProductoScreen._productosNoDisponibles.add(_producto.id);
        await _mostrarProductoNoDisponible();
        return;
      }

      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        final vendido = data['vendido'] == true || data['estado'] == 'vendido';

        if (vendido) {
          DetalleProductoScreen._productosNoDisponibles.add(_producto.id);

          final esPropietario =
              _usuarioId.isNotEmpty && data['vendedor_id'] == _usuarioId;
          if (!esPropietario) {
            await _mostrarProductoNoDisponible();
            return;
          }
        }

        print('>>> FRESCO verificado: ${data['vendedor_verificado']}');
        print('>>> FRESCO audio_url: ${data['audio_url']}');
        // 🔊 Si el audio aún no arrancó, intentarlo con el producto fresco
        // (se ejecuta después del setState de abajo)
        Future.microtask(() {
          if (mounted) _iniciarAudioSiCorresponde();
        });
        if (mounted) {
          setState(() {
            _producto = Producto.fromJson(data);
          });
        }
      }
    } catch (e) {
      print('Error al recargar producto fresco: $e');
    }
  }

  @override
  void dispose() {
    _cerrarEdicionProducto();
    _autoScrollTimer?.cancel();
    _audioPlayer.stop();
    _audioPlayer.dispose();
    _descripcionController.dispose();
    _pageController.dispose();
    super.dispose();
  }

  // 🔥 AUTO-SCROLL DE LA DESCRIPCIÓN (UNA SOLA VEZ)
  void _iniciarAutoScroll() {
    if (!mounted || _productoNoDisponible) return;
    if (!_descripcionController.hasClients) {
      // Reintentar en el próximo frame si todavía no tiene clientes
      WidgetsBinding.instance.addPostFrameCallback((_) => _iniciarAutoScroll());
      return;
    }

    final maxScroll = _descripcionController.position.maxScrollExtent;
    if (maxScroll <= 0) {
      // No hay nada que scrollear
      return;
    }

    // 🔥 Bajar en 6 segundos hasta el final
    _descripcionController.animateTo(
      maxScroll,
      duration: const Duration(seconds: 6),
      curve: Curves.easeInOut,
    ).then((_) {
      if (mounted) {
        setState(() => _scrollTerminado = true);
      }
    });
  }

  // 🔥 VOLVER AL INICIO SIN ANIMACIÓN
  void _volverAlInicio() {
    if (!mounted) return;
    if (!_descripcionController.hasClients) return;
    _descripcionController.jumpTo(0);
    setState(() => _scrollTerminado = false);
  }

  Future<void> _registrarVista() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.post(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/productos/${_producto.id}/vista',
        ),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({'usuario_id': user?.uid}),
      );
      print('>>> VISTA REGISTRADA: ${response.statusCode}');
    } catch (e) {
      print('>>> Error al registrar vista: $e');
    }
  }

  Future<void> _cargarUbicacionUnaVez() async {
    if (_cargandoUbicacion || _ubicacionCache != null) return;
    _cargandoUbicacion = true;
    final ubicacion = await _getUbicacion();
    if (mounted) {
      setState(() {
        _ubicacionCache = ubicacion;
        _cargandoUbicacion = false;
      });
    }
  }

  // 🔥 NUEVO: Verificar si el usuario actual es el vendedor
  bool get _esMiPropioProducto {
    final vendedorId = _producto.vendedorId ?? '';
    return vendedorId.isNotEmpty && vendedorId == _usuarioId;
  }

  Future<void> _verificarFavorito() async {
    // 🔥 Saber al instante si es favorito, desde la caché
    try {
      final prefsFav = await SharedPreferences.getInstance();
      final cachedFav = prefsFav.getString('favoritos_$_usuarioId');
      if (cachedFav != null) {
        final List dataCache = jsonDecode(cachedFav);
        final idProd = _producto.id.toString();
        if (mounted) {
          setState(() {
            _isFavorito = dataCache.any((p) => p['id'].toString() == idProd);
          });
        }
      }
    } catch (e) {
      print('Error al leer caché de favoritos: $e');
    }
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/favoritos/$_usuarioId'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        final productoId = _producto.id.toString();
        SharedPreferences.getInstance().then(
          (p) => p.setString('favoritos_$_usuarioId', response.body),
        );
        setState(() {
          _isFavorito = data.any((p) => p['id'].toString() == productoId);
        });
      }
    } catch (e) {
      print('Error al verificar favorito: $e');
    }
  }

  Future<void> _toggleFavorito() async {
    final id = _producto.id.toString();
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();

    if (_isFavorito) {
      final response = await http.delete(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/favoritos'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario_id': _usuarioId,
          'producto_id': id,
        }),
      );
      if (response.statusCode == 200) {
        setState(() => _isFavorito = false);
        _actualizarLikesManual();
      }
    } else {
      final response = await http.post(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/favoritos'),
        headers: {
          'Content-Type': 'application/json',
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario_id': _usuarioId,
          'producto_id': id,
        }),
      );
      if (response.statusCode == 200 || response.statusCode == 201) {
        setState(() => _isFavorito = true);
        _actualizarLikesManual();
      }
    }
  }

  // 🔥 Actualiza solo la caché de favoritos (no toca el icono)
  Future<void> _actualizarCacheFavoritos() async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final r = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/favoritos/$_usuarioId'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode == 200) {
        final p = await SharedPreferences.getInstance();
        await p.setString('favoritos_$_usuarioId', r.body);
      }
    } catch (e) {
      print('Error al actualizar caché de favoritos: $e');
    }
  }

  void _actualizarLikesManual() {
    _actualizarCacheFavoritos();
    setState(() {
      _producto = Producto(
        id: _producto.id,
        nombre: _producto.nombre,
        categoria: _producto.categoria,
        precio: _producto.precio,
        imagenUrl: _producto.imagenUrl,
        descripcion: _producto.descripcion,
        direccion: _producto.direccion,
        vendedorNombre: _producto.vendedorNombre,
        vendedorFoto: _producto.vendedorFoto,
        vendedorId: _producto.vendedorId,
        provincia: _producto.provincia,
        imagenDestacada: _producto.imagenDestacada,
        imagenesReales: _producto.imagenesReales,
        likes: _isFavorito 
            ? _producto.likes + 1
            : _producto.likes - 1,
        vendedorVerificado: _producto.vendedorVerificado,
      );
    });
  }

  void _compartirProducto() {
    final String enlace = 'https://mimarketplace.com';
    Share.share(
      AppLocalizations.of(context)!.compartirProductoMensaje(enlace),
    );
  }

  Future<bool> _verificarBloqueo(String vendedorId) async {
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/bloquear/verificar/$_usuarioId/$vendedorId'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['bloqueado'] ?? false;
      }
      return false;
    } catch (e) {
      print('Error al verificar bloqueo: $e');
      return false;
    }
  }

  Future<void> _bloquearVendedor(String vendedorId) async {
  try {
    print('>>> INICIO BLOQUEO - Vendedor: $vendedorId');
    print('>>> Usuario que bloquea: $_usuarioId');
    
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final response = await http.post(
      Uri.parse('https://mimarketplace-production.up.railway.app/api/bloquear'),
      headers: {
        'Content-Type': 'application/json',
        if (idToken != null) 'Authorization': 'Bearer $idToken',
      },
      body: jsonEncode({
        'usuario_bloquea': _usuarioId,
        'usuario_bloqueado': vendedorId,
      }),
    );

    print('>>> STATUS CODE BLOQUEO: ${response.statusCode}');
    print('>>> RESPUESTA BLOQUEO: ${response.body}');

    if (response.statusCode == 201) {
      print('>>> BLOQUEO EXITOSO');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.vendedorBloqueadoCorrectamente),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
      
      // ✅ NOTIFICAR AL HOME
      if (widget.onBloqueoCambiado != null) {
        print('>>> NOTIFICANDO A HOME');
        widget.onBloqueoCambiado!();
      }
      
      print('>>> ESPERANDO 1 SEGUNDO PARA REINICIAR');
      await Future.delayed(const Duration(seconds: 1));
      
      print('>>> REINICIANDO APP CON Phoenix.rebirth(context)');
      // 🔥 REINICIAR LA APP 🔥
      Phoenix.rebirth(context);
      
      // ⚠️ EL CÓDIGO DESPUÉS DE Phoenix.rebirth() NO SE EJECUTA
    } else {
      print('>>> ERROR EN BLOQUEO: ${response.statusCode}');
      final error = jsonDecode(response.body);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error['error'] ?? AppLocalizations.of(context)!.errorAlBloquear),
          backgroundColor: Colors.red,
        ),
      );
    }
  } catch (e) {
    print('>>> EXCEPCIÓN EN BLOQUEO: $e');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.errorAlBloquearUsuario),
        backgroundColor: Colors.red,
      ),
    );
  }
}

  Future<void> _desbloquearVendedor(String vendedorId) async {
  try {
    print('>>> INICIO DESBLOQUEO - Vendedor: $vendedorId');
    print('>>> Usuario que desbloquea: $_usuarioId');
    
    final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
    final response = await http.delete(
      Uri.parse('https://mimarketplace-production.up.railway.app/api/bloquear'),
      headers: {
        'Content-Type': 'application/json',
        if (idToken != null) 'Authorization': 'Bearer $idToken',
      },
      body: jsonEncode({
        'usuario_bloquea': _usuarioId,
        'usuario_bloqueado': vendedorId,
      }),
    );

    print('>>> STATUS CODE DESBLOQUEO: ${response.statusCode}');
    print('>>> RESPUESTA DESBLOQUEO: ${response.body}');

    if (response.statusCode == 200) {
      print('>>> DESBLOQUEO EXITOSO');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.vendedorDesbloqueadoCorrectamente),
          backgroundColor: Colors.green,
          duration: const Duration(seconds: 2),
        ),
      );
      
      // ✅ NOTIFICAR AL HOME
      if (widget.onBloqueoCambiado != null) {
        print('>>> NOTIFICANDO A HOME');
        widget.onBloqueoCambiado!();
      }
      
      print('>>> ESPERANDO 1 SEGUNDO PARA REINICIAR');
      await Future.delayed(const Duration(seconds: 1));
      
      print('>>> REINICIANDO APP CON Phoenix.rebirth(context)');
      // 🔥 REINICIAR LA APP 🔥
      Phoenix.rebirth(context);
      
      // ⚠️ EL CÓDIGO DESPUÉS DE Phoenix.rebirth() NO SE EJECUTA
    } else {
      print('>>> ERROR EN DESBLOQUEO: ${response.statusCode}');
      final error = jsonDecode(response.body);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error['error'] ?? AppLocalizations.of(context)!.errorAlDesbloquear),
          backgroundColor: Colors.red,
        ),
      );
    }
  } catch (e) {
    print('>>> EXCEPCIÓN EN DESBLOQUEO: $e');
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.errorAlDesbloquearUsuario),
        backgroundColor: Colors.red,
      ),
    );
  }
}

  void _mostrarOpcionesVendedor(BuildContext context) {
    final vendedorId = _producto.vendedorId ?? '';

    // 🔥 SI ES MI PROPIO PRODUCTO → SOLO MOSTRAR "VER PORTAFOLIO"
    if (_esMiPropioProducto) {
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
                    AppLocalizations.of(context)!.miPerfil,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ListTile(
                  leading: const Icon(
                    Icons.storefront,
                    color: Colors.blue,
                    size: 28,
                  ),
                  title: Text(
                    AppLocalizations.of(context)!.verPortafolio,
                    style: const TextStyle(fontSize: 16),
                  ),
                  subtitle: Text(
                    AppLocalizations.of(context)!.verTodosMisProductos,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PortafolioVendedorScreen(
                          vendedorId: _producto.vendedorId ?? '',
                          vendedorNombre:
                              _producto.vendedorNombre ?? AppLocalizations.of(context)!.miPortafolio,
                          vendedorFoto: _fotoVendedorLocal,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 20),
              ],
            ),
          );
        },
      );
      return; // 🔥 SALIR PARA NO MOSTRAR EL RESTO
    }

    // 🔥 SI NO ES MI PRODUCTO → COMPORTAMIENTO NORMAL
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext context) {
        return SafeArea(
          child: FutureBuilder<bool>(
            future: _verificarBloqueo(vendedorId),
            builder: (context, snapshot) {
              final bool estaBloqueado = snapshot.data ?? false;

              return Column(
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
                      AppLocalizations.of(context)!.opcionesDelVendedor,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    leading: Icon(
                      estaBloqueado ? Icons.check_circle : Icons.block,
                      color: estaBloqueado ? Colors.green : Colors.red,
                      size: 28,
                    ),
                    title: Text(
                      estaBloqueado
                          ? AppLocalizations.of(context)!.desbloquear
                          : AppLocalizations.of(context)!.bloquear,
                      style: const TextStyle(fontSize: 16),
                    ),
                    subtitle: Text(
                      estaBloqueado
                          ? AppLocalizations.of(context)!.desbloquearA(
                              _producto.vendedorNombre ?? AppLocalizations.of(context)!.esteVendedor)
                          : AppLocalizations.of(context)!.bloquearA(
                              _producto.vendedorNombre ?? AppLocalizations.of(context)!.esteVendedor),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    onTap: () async {
                      if (estaBloqueado) {
                        await _desbloquearVendedor(vendedorId);
                      } else {
                        await _bloquearVendedor(vendedorId);
                      }
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.person_outline,
                      color: Colors.green,
                      size: 28,
                    ),
                    title: Text(
                      AppLocalizations.of(context)!.verInformacionDePerfil,
                      style: const TextStyle(fontSize: 16),
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context)!.verDetallesDe(
                          _producto.vendedorNombre ?? AppLocalizations.of(context)!.esteVendedor),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      print('>>> VER PERFIL: ${_producto.vendedorId}');
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => PerfilVendedorScreen(
                            vendedorId: _producto.vendedorId ?? '',
                            vendedorNombre: _producto.vendedorNombre ?? 'Vendedor',
                            vendedorFoto: _producto.vendedorFoto,
                          ),
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.storefront,
                      color: Colors.blue,
                      size: 28,
                    ),
                    title: Text(
                      AppLocalizations.of(context)!.verPortafolio,
                      style: const TextStyle(fontSize: 16),
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context)!.verTodosLosProductosDe(
                          _producto.vendedorNombre ?? AppLocalizations.of(context)!.esteVendedor),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => PortafolioVendedorScreen(
                            vendedorId: _producto.vendedorId ?? '',
                            vendedorNombre:
                                _producto.vendedorNombre ?? 'Vendedor',
                            vendedorFoto: _fotoVendedorLocal,
                          ),
                        ),
                      );
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(
                      Icons.flag,
                      color: Colors.red,
                      size: 28,
                    ),
                    title: Text(
                      AppLocalizations.of(context)!.denunciarVendedor,
                      style: const TextStyle(fontSize: 16),
                    ),
                    subtitle: Text(
                      AppLocalizations.of(context)!.reportarA(
                          _producto.vendedorNombre ?? AppLocalizations.of(context)!.esteVendedor),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    onTap: () {
                      Navigator.pop(context);
                      _mostrarDialogoDenuncia();
                    },
                  ),
                  const SizedBox(height: 20),
                ],
              );
            },
          ),
        );
      },
    );
  }
void _mostrarDialogoDenuncia() {
  String motivoSeleccionado = 'Producto sospechoso';
  final List<String> motivos = [
    'Producto sospechoso',
    'Publicación de productos prohibidos',
    'Estafa o fraude',
    'Acoso o maltrato',
    'Información falsa o engañosa',
    'Otro motivo',
  ];

  showDialog(
    context: context,
    builder: (BuildContext context) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            title: Text(AppLocalizations.of(context)!.denunciarVendedorTitulo),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.of(context)!.seleccionaMotivoDenuncia,
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                ...motivos.map((motivo) => RadioListTile<String>(
                  title: Text(motivo),
                  value: motivo,
                  groupValue: motivoSeleccionado,
                  onChanged: (value) {
                    setState(() {
                      motivoSeleccionado = value!;
                    });
                  },
                  activeColor: Colors.red,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                )),
                const SizedBox(height: 8),
                Text(
                  AppLocalizations.of(context)!.denunciaRevisadaPorEquipo,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(AppLocalizations.of(context)!.cancelar),
              ),
              ElevatedButton(
                onPressed: () async {
                  Navigator.pop(context);
                  await _enviarDenuncia(motivoSeleccionado);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                ),
                child: Text(AppLocalizations.of(context)!.denunciar),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<void> _enviarDenuncia(String motivo) async {
  try {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.debesIniciarSesionParaDenunciar),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final response = await http.post(
      Uri.parse('https://mimarketplace-production.up.railway.app/api/denuncias'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'denunciante_id': user.uid,
        'denunciado_id': _producto.vendedorId,
        'producto_id': _producto.id,
        'motivo': motivo,
      }),
    );

    if (response.statusCode == 201) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context)!.denunciaEnviada),
          backgroundColor: Colors.green,
        ),
      );
    } else {
      throw Exception('Error al enviar denuncia');
    }
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context)!.errorAlEnviarDenuncia(e.toString())),
        backgroundColor: Colors.red,
      ),
    );
  }
}
  Future<String> _getUbicacion() async {
    print('>>> direccion: ${_producto.direccion}');
    if (_producto.direccion.isEmpty) return '';

    try {
      final latLng = _producto.direccion.split(',');
      if (latLng.length < 2) return '';

      final lat = latLng[0].replaceAll('Lat: ', '').trim();
      final lng = latLng[1].replaceAll('Lng: ', '').trim();

      final response = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/geocode/$lat/$lng'),
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data['provincia'].isNotEmpty && data['canton'].isNotEmpty) {
          return '${data['provincia']}, ${data['canton']}';
        }
      }
      return '';
    } catch (e) {
      print('Error al obtener ubicación: $e');
      return '';
    }
  }

  void _mostrarImagenCompleta(String url) {
    showDialog(
      context: context,
      barrierColor: Colors.black,
      builder: (context) => GestureDetector(
        onTap: () => Navigator.pop(context),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 0.5,
                  maxScale: 5.0,
                  child: CachedNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.contain,
                    placeholder: (context, url) => const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                    errorWidget: (context, url, error) => const Center(
                      child: Icon(Icons.image_not_supported,
                          size: 80, color: Colors.grey),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 40,
                right: 16,
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 32),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildImageCarousel() {
  List<String> imagenes = [];
  final baseUrl = 'https://mimarketplace-production.up.railway.app';

  if (_producto.imagenUrl != null && _producto.imagenUrl!.isNotEmpty) {
    imagenes.add(_producto.imagenUrl!);
  }

  if (_producto.imagenDestacada != null && _producto.imagenDestacada!.isNotEmpty) {
    imagenes.add(_producto.imagenDestacada!);
  }

  if (_producto.imagenesReales != null && _producto.imagenesReales!.isNotEmpty) {
    try {
      List<dynamic> reales = jsonDecode(_producto.imagenesReales!);
      for (var img in reales) {
        if (img.toString().isNotEmpty) {
          imagenes.add(img.toString());
        }
      }
    } catch (e) {
      print('Error al parsear imagenes reales: $e');
    }
  }

  if (imagenes.isEmpty) {
    return const Center(
      child: Icon(Icons.image, size: 80, color: Colors.grey),
    );
  }

  return Stack(
    children: [
      // Imagen Principal ajustada a BoxFit.contain para no forzar zoom gigante
      Positioned.fill(
        child: GestureDetector(
          onDoubleTap: () {
            _mostrarImagenCompleta('$baseUrl${imagenes[_imagenActual]}');
          },
          child: PageView.builder(
            controller: _pageController,
            itemCount: imagenes.length,
            onPageChanged: (index) {
              setState(() {
                _imagenActual = index;
              });
            },
            itemBuilder: (context, index) {
              return GestureDetector(
                onDoubleTap: () {
                  _mostrarImagenCompleta('$baseUrl${imagenes[index]}');
                },
                child: CachedNetworkImage(
                  imageUrl: '$baseUrl${imagenes[index]}',
                  fit: BoxFit.contain,
                  placeholder: (context, url) => const Center(
                    child: CircularProgressIndicator(color: Colors.white),
                  ),
                  errorWidget: (context, url, error) => const Center(
                    child: Icon(Icons.image_not_supported, size: 80, color: Colors.grey),
                  ),
                ),
              );
            },
          ),
        ),
      ),
      // Miniaturas superiores ajustadas en tamaño
      Positioned(
        top: 60,
        left: 0,
        right: 0,
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(
                  imagenes.length,
                  (index) => GestureDetector(
                    onTap: () {
                      if (_pageController.hasClients) {
                        _pageController.jumpToPage(index);
                      }
                      setState(() {
                        _imagenActual = index;
                      });
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: 40,  // Reducido de 50 a 40
                      height: 40, // Reducido de 50 a 40
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: _imagenActual == index ? Colors.white : Colors.transparent,
                          width: 2,
                        ),
                        image: DecorationImage(
  image: CachedNetworkImageProvider('$baseUrl${imagenes[index]}'),
  fit: BoxFit.cover,
),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      if (imagenes.length > 1)
        Positioned(
          bottom: 230, // 🔥 Un poco más arriba (antes 200)
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${_imagenActual + 1} / ${imagenes.length}',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ),
        ),
    ],
  );
}

  @override
  Widget build(BuildContext context) {
    if (_productoNoDisponible) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(AppLocalizations.of(context)!.productoNoDisponible),
        ),
      );
    }

    print('>>> DETALLE PRODUCTO - build ejecutado');
    print('>>> Producto: ${_producto.nombre}');
    print('>>> Vendedor ID: ${_producto.vendedorId}');
    print('>>> Vendedor Nombre: ${_producto.vendedorNombre}');
    print('>>> imagenUrl: ${_producto.imagenUrl}');
    print('>>> imagenDestacada: ${_producto.imagenDestacada}');
    print('>>> imagenesReales: ${_producto.imagenesReales}');
    print('>>> vendedorFoto en Detalle: ${_producto.vendedorFoto}');
    print('>>> _fotoVendedorLocal: $_fotoVendedorLocal');
    print('>>> vendedorId en Detalle: ${_producto.vendedorId}');
    print('>>> VERIFICADO DETALLE: ${_producto.vendedorVerificado}');

    final baseUrl = 'https://mimarketplace-production.up.railway.app';

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: _buildImageCarousel(),
          ),
          Positioned(
            top: 60,
            left: 16,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(Icons.close, color: Colors.white, size: 30),
                onPressed: () => Navigator.pop(context),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 1.0),   // 🔥 negro puro abajo
                    Colors.black.withValues(alpha: 0.85),  // 🔥 casi negro
                    Colors.black.withValues(alpha: 0.4),   // 🔥 sombra media
                    Colors.transparent,                     // 🔥 se desvanece
                  ],
                  stops: const [0.0, 0.4, 0.75, 1.0],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _producto.nombre,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '₡${_producto.precio.toStringAsFixed(2)}',
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  // 🔥 DESCRIPCIÓN CON AUTO-SCROLL Y FONDO SOMBREADO
                  if (_producto.descripcion.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25), // 🔥 fondo negro claro
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: SizedBox(
                        height: 60, // 3 renglones aprox (20px por renglón)
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Listener(
                                onPointerDown: (event) {
                                  // 🔥 El usuario tocó: parar la animación y habilitar scroll manual
                                  if (!_usuarioIntervino) {
                                    _descripcionController.jumpTo(
                                      _descripcionController.offset,
                                    );
                                    setState(() {
                                      _usuarioIntervino = true;
                                    });
                                  }
                                },
                                child: SingleChildScrollView(
                                  controller: _descripcionController,
                                  physics: _usuarioIntervino
                                      ? const ClampingScrollPhysics()
                                      : const NeverScrollableScrollPhysics(),
                                  child: Text(
                                    _producto.descripcion,
                                    style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4),
                                  ),
                                ),
                              ),
                            ),
                            // 🔥 BOTÓN PARA VOLVER AL INICIO
                            if (_scrollTerminado)
                              GestureDetector(
                                onTap: _volverAlInicio,
                                child: Container(
                                  margin: const EdgeInsets.only(left: 8),
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Icon(
                                    Icons.keyboard_arrow_up,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 8),
                  // 🔥 SI YA TIENE PROVINCIA Y CANTÓN, MOSTRAR SIN LLAMAR AL BACKEND
                  if ((_producto.provincia ?? '').isNotEmpty &&
                      (_producto.canton ?? '').isNotEmpty)
                    Row(
                      children: [
                        const Icon(Icons.location_on, color: Colors.white70, size: 16),
                        const SizedBox(width: 8),
                        Text(
                          '${_producto.provincia}, ${_producto.canton}',
                          style: const TextStyle(color: Colors.white70, fontSize: 14),
                        ),
                      ],
                    )
                  else
                                      FutureBuilder<String?>(
                    future: Future.value(_ubicacionCache),
                    builder: (context, snapshot) {
                        if (snapshot.connectionState == ConnectionState.waiting) {
                          return const SizedBox.shrink();
                        }
                        if (snapshot.hasData && snapshot.data!.isNotEmpty) {
                          return Row(
                            children: [
                              const Icon(Icons.location_on, color: Colors.white70, size: 16),
                              const SizedBox(width: 8),
                              Text(
                                snapshot.data!,
                                style: const TextStyle(color: Colors.white70, fontSize: 14),
                              ),
                            ],
                          );
                        }
                        return const SizedBox.shrink();
                      },
                    ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () async {
                        // 🔥 SI ES MI PROPIO PRODUCTO → ABRIR EDITAR
                        if (_esMiPropioProducto) {
                          final resultado = await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) =>
                                  EditarProductoScreen(producto: _producto),
                            ),
                          );

                          // Si el producto se actualizó, recargar los datos
                          if (resultado == true && mounted) {
                            // Volver a cargar el producto desde el backend
                            try {
                              final response = await http.get(
                                Uri.parse(
                                  'https://mimarketplace-production.up.railway.app/api/productos/${_producto.id}',
                                ),
                              );
                              if (response.statusCode == 200) {
                                final data = jsonDecode(response.body);
                                setState(() {
                                  _producto = Producto.fromJson(data);
                                });
                              }
                            } catch (e) {
                              print('Error al recargar producto: $e');
                            }
                          }
                          return;
                        }

                        print('>>> 1. INICIO - Contactar Vendedor presionado');
                        final user = FirebaseAuth.instance.currentUser;
                        if (user == null) {
                          print('>>> 2. USUARIO NO LOGUEADO');
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(AppLocalizations.of(context)!.debesIniciarSesion)),
                          );
                          return;
                        }
                        print('>>> 2. USUARIO LOGUEADO: ${user.uid}');
                        try {
                          final tokenPermiso = await user.getIdToken();

                          if (tokenPermiso == null) {
                            throw Exception('No se pudo autenticar la cuenta');
                          }

                          void avisarProductoEliminado() {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Producto eliminado')),
                            );
                          }

                          final permiso = await http.get(
                            Uri.parse(
                              'https://mimarketplace-production.up.railway.app/api/chat/permiso',
                            ).replace(queryParameters: {
                              'producto_id': _producto.id.toString(),
                            }),
                            headers: {
                              'Authorization': 'Bearer $tokenPermiso',
                            },
                          ).timeout(const Duration(seconds: 10));

                          if (!mounted) return;

                          if (permiso.statusCode != 200) {
                            final datos = jsonDecode(permiso.body);

                            if (datos['codigo'] == 'PRODUCTO_ELIMINADO') {
                              avisarProductoEliminado();
                              return;
                            }

                            if (datos['codigo'] == 'CUENTA_SUSPENDIDA') {
                              await showDialog<void>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  title: const Text('Cuenta suspendida'),
                                  content: Text(
                                    datos['error']?.toString() ??
                                    'Tu cuenta está suspendida temporalmente.',
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('Entendido'),
                                    ),
                                  ],
                                ),
                              );
                              return;
                            }

                            throw Exception('No se pudo verificar el permiso de acceso al chat');
                          }

                          print('>>> 3. PRODUCTO: ${_producto.nombre}');
                          print('>>> 4. IMAGEN URL: ${_producto.imagenUrl}');
                          final idTokenGet = await FirebaseAuth.instance.currentUser?.getIdToken();
                          final convResponse = await http.get(
                            Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones/${user.uid}'),
                            headers: {
                              if (idTokenGet != null) 'Authorization': 'Bearer $idTokenGet',
                            },
                          );
                          if (convResponse.statusCode == 200) {
                            final List conversaciones = jsonDecode(convResponse.body);
                            final existing = conversaciones.firstWhere(
                              (c) => c['usuario2_id'] == _producto.vendedorId &&
                                  c['producto_id'].toString() == _producto.id.toString(),
                              orElse: () => null,
                            );
                            if (existing != null) {
                              print('>>> Conversación existente encontrada ID: ${existing['id']}');
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => ChatScreen(
                                    conversacionId: existing['id'].toString(),
                                    otroUsuario: _producto.vendedorNombre ?? 'Vendedor',
                                    otroUsuarioId: _producto.vendedorId ?? '',
                                    nombreProducto: _producto.nombre,
                                    productoImagen: _producto.imagenUrl ?? '',
                                    productoId: _producto.id.toString(),
                                    productoPrecio: _producto.precio.toString(),
                                    productoCategoria: _producto.categoria,
                                    productoDescripcion: _producto.descripcion,
                                    productoDireccion: _producto.direccion,
                                    productoImagenDestacada: _producto.imagenDestacada ?? '',
                                    productoImagenesReales: _producto.imagenesReales ?? '',
                                    fotoPerfil: _producto.vendedorFoto ?? '',
                                  ),
                                ),
                              );
                              return;
                            }
                          }
                          final prefsChat = await SharedPreferences.getInstance();
                          if (!mounted ||
                              FirebaseAuth.instance.currentUser?.uid != user.uid) {
                            return;
                          }

                          final claveFotoChat = 'chat_tiene_foto_${user.uid}';

                          void avisarFotoRequerida() {
                            if (!mounted) return;

                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  AppLocalizations.of(context)!.chatProfilePhotoRequired,
                                ),
                              ),
                            );
                          }

                          if (prefsChat.getBool(claveFotoChat) == false) {
                            avisarFotoRequerida();
                            return;
                          }

                          final idTokenConv = await user.getIdToken();
                          final response = await http.post(
                            Uri.parse('https://mimarketplace-production.up.railway.app/api/conversaciones'),
                            headers: {
                              'Content-Type': 'application/json',
                              if (idTokenConv != null) 'Authorization': 'Bearer $idTokenConv',
                            },
                            body: jsonEncode({
                              'usuario1_id': user.uid,
                              'usuario2_id': _producto.vendedorId ?? '',
                              'producto_id': _producto.id.toString(),
                              'producto_nombre': _producto.nombre,
                              'producto_imagen': _producto.imagenUrl ?? '',
                            }),
                          );
                          print('>>> 5. STATUS CODE: ${response.statusCode}');
                          print('>>> 6. RESPONSE BODY: ${response.body}');
                          if (response.statusCode == 201) {
                            final data = jsonDecode(response.body);
                            if (data['tiene_foto_perfil'] == true) {
                              await prefsChat.setBool(claveFotoChat, true);
                            }
                            if (!mounted ||
                                FirebaseAuth.instance.currentUser?.uid != user.uid) {
                              return;
                            }
                            print('>>> 7. CONVERSACIÓN CREADA ID: ${data['id']}');
                            print('>>> 8. producto_imagen guardado: ${data['producto_imagen']}');
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => ChatScreen(
                                  conversacionId: data['id'].toString(),
                                  otroUsuario: _producto.vendedorNombre ?? 'Vendedor',
                                  otroUsuarioId: _producto.vendedorId ?? '',
                                  nombreProducto: _producto.nombre,
                                  productoImagen: _producto.imagenUrl ?? '',
                                  productoId: _producto.id.toString(),
                                  productoPrecio: _producto.precio.toString(),
                                  productoCategoria: _producto.categoria,
                                  productoDescripcion: _producto.descripcion,
                                  productoDireccion: _producto.direccion,
                                  productoImagenDestacada: _producto.imagenDestacada ?? '',
                                  productoImagenesReales: _producto.imagenesReales ?? '',
                                  fotoPerfil: _producto.vendedorFoto ?? '',
                                ),
                              ),
                            );
                          } else {
                            if (response.statusCode == 403) {
                              final datos = jsonDecode(response.body);
                              if (datos is Map &&
                                  datos['codigo'] == 'FOTO_PERFIL_REQUERIDA') {
                                await prefsChat.setBool(claveFotoChat, false);
                                avisarFotoRequerida();
                                return;
                              }
                            }

                            if (!mounted) return;

                            if (response.statusCode == 404) {
                              avisarProductoEliminado();
                              return;
                            }

                            print('>>> 9. ERROR: Status code ${response.statusCode}');
                            throw Exception('Error al crear conversación');
                          }
                        } catch (e) {
                          print('>>> 10. EXCEPCIÓN: $e');
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _esMiPropioProducto
                            ? const Color(0xFFFF9800) // naranja si es mío
                            : Colors.blue,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _esMiPropioProducto
                                ? Icons.edit
                                : Icons.chat_bubble_outline,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _esMiPropioProducto
                                ? AppLocalizations.of(context)!.editarProducto
                                : AppLocalizations.of(context)!.contactarVendedor,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 40), // 🔥 bajado de 80 a 40
                ],
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: MediaQuery.of(context).size.height * 0.35,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(30),
              ),
              child: Column(
                children: [
                  GestureDetector(
                    onTap: () {
                      _mostrarOpcionesVendedor(context);
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor: Colors.grey,
                          backgroundImage: _fotoVendedorLocal.isNotEmpty
                              ? NetworkImage('$baseUrl$_fotoVendedorLocal')
                              : null,
                          child: _fotoVendedorLocal.isEmpty
                              ? const Icon(Icons.person, color: Colors.white, size: 28)
                              : null,
                        ),
                        if (_producto.vendedorVerificado)
                          Positioned(
                            bottom: -2,
                            right: -2,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF1DA1F2),
                                border: Border.all(color: Colors.white, width: 1.2),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF1DA1F2).withValues(alpha: 0.6),
                                    blurRadius: 5,
                                    spreadRadius: 0.8,
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.verified,
                                color: Colors.white,
                                size: 10,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _producto.vendedorNombre ?? AppLocalizations.of(context)!.vendedor,
                    style: const TextStyle(color: Colors.white70, fontSize: 10),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  Column(
                    children: [
                      IconButton(
                        icon: Icon(
                          _isFavorito ? Icons.favorite : Icons.favorite_border,
                          color: _isFavorito ? Colors.redAccent : Colors.white,
                          size: 40,
                        ),
                        onPressed: _toggleFavorito,
                      ),
                      Text(
                        _producto.likes > 1000
                            ? '${(_producto.likes / 1000).toStringAsFixed(1)}K'
                            : '${_producto.likes}',
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                        key: ValueKey(_producto.likes),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  GestureDetector(
                    onTap: _compartirProducto,
                    child: Container(
                      width: 60,
                      height: 60,
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.share,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}