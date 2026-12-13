import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/swipe_indicator.dart';
import '../services/producto_service.dart';
import '../l10n/generated/app_localizations.dart';
import 'productos_screen.dart';
import '../models/producto.dart';
import 'etiqueta_producto_reciente.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import 'detalle_producto_screen.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'imagen_completa_screen.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'todas_categorias_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../widgets/rewarded_ad_prueba.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with WidgetsBindingObserver {

  static bool _reportandoActividad = false;
  Timer? _timerActividadDiaria;
  Timer? _timerPrecargaAnuncio;
  bool _showSwipeIndicator = true;
  final ScrollController _scrollController = ScrollController();
  
  bool _modoBusqueda = false;
  List<Producto> _resultadosBusqueda = [];
  String _busqueda = '';

  // 🔎 CONTROL DEL BUSCADOR HÍBRIDO


  int _versionBusqueda = 0;

  bool _buscandoTexto = false;
  bool _buscandoSemantica = false;

  List<Producto> _resultadosTextuales = [];
  List<Producto> _resultadosSemanticos = [];
  List<String> _bloqueados = [];
  List<Producto> _productosDestacados = []; // 🔥 NUEVA VARIABLE
  StreamSubscription<int>? _suscripcionProductosNoDisponibles;

  Future<void> _quitarDestacadoNoDisponible(int id) async {
    if (!mounted ||
        !_productosDestacados.any((producto) => producto.id == id)) {
      return;
    }

    final clave = _claveCacheDestacados;
    setState(() {
      _productosDestacados = _productosDestacados
          .where((producto) => producto.id != id)
          .toList();
    });

    final prefs = await SharedPreferences.getInstance();
    if (!mounted || clave != _claveCacheDestacados) return;

    await prefs.setString(
      clave,
      jsonEncode(_productosDestacados.map((p) => p.toJson()).toList()),
    );
  }
  String _codigoPais = 'CR'; // 🌍 país del usuario (según su IP al registrarse)
  
  // 🔥 NUEVO: FAVORITOS VISUALES (solo en memoria)
  final Set<int> _favoritosVisuales = {};
  
final TextEditingController _busquedaController = TextEditingController();

  // 🔥 FILTROS FUNCIONALES
  String _filtroCanton = 'Todos';
  double? _filtroPrecioMin;
  double? _filtroPrecioMax;
  bool _filtrosActivos = false;
  final List<String> categorias = [
    'Servicios',
    'Electrónicos',
    'Deportes',
    'Hogar',
    'Música',
    'Cocina',
    'Películas',
    'Fotografía',
    'Videojuegos',
    'Juegos de Mesa',
    'Juguetes',
    'Figuras',
    'Automóviles',
    'Herramientas',
    'Ropa y Calzado',
  ];

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_registrarActividadDiaria());
      }
    });

    _timerActividadDiaria = Timer.periodic(
      const Duration(minutes: 5),
      (_) {
        if (WidgetsBinding.instance.lifecycleState ==
            AppLifecycleState.resumed) {
          unawaited(_registrarActividadDiaria());
        }
      },
    );

    _scrollController.addListener(() {
      if (_scrollController.offset > 0 && _showSwipeIndicator) {
        setState(() {
          _showSwipeIndicator = false;
        });
      }
    });
    _cargarPais();
    _cargarBloqueados();
    _suscripcionProductosNoDisponibles =
        DetalleProductoScreen.productosNoDisponibles.listen((id) {
      unawaited(_quitarDestacadoNoDisponible(id));
    });
    _cargarDestacadosDeCache(); // 🔥 mostrar lo guardado al instante
    _cargarProductosDestacados(); // 🔥 NUEVO
    _cargarFavoritos(); // 🔥 NUEVO
  }

  // 🌍 Muestra al instante el país guardado y lo actualiza desde el servidor
  // ============================================================
  // 📊 ACTIVIDAD DIARIA ANÓNIMA
  // ============================================================

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_registrarActividadDiaria());
    }
  }

  String _fechaActividadCostaRica() {
    final ahora = DateTime.now()
        .toUtc()
        .subtract(const Duration(hours: 6));

    final mes = ahora.month.toString().padLeft(2, '0');
    final dia = ahora.day.toString().padLeft(2, '0');

    return '${ahora.year}-$mes-$dia';
  }

  Future<void> _registrarActividadDiaria() async {
    if (!mounted || _reportandoActividad) return;

    _reportandoActividad = true;

    try {
      final prefs = await SharedPreferences.getInstance();

      const clave = 'ultima_actividad_anonima';

      final hoy = _fechaActividadCostaRica();

      if (prefs.getString(clave) == hoy) {
        return;
      }

      if (!mounted) return;

      if (WidgetsBinding.instance.lifecycleState !=
          AppLifecycleState.resumed) {
        return;
      }

      print('>>> 📊 [ACTIVIDAD ANONIMA] Enviando reporte');

      final response = await http.post(
        Uri.https(
          'mimarketplace-production.up.railway.app',
          '/api/actividad-diaria',
        ),
      ).timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        print(
          '>>> ⚠️ [ACTIVIDAD ANONIMA] HTTP ${response.statusCode}',
        );
        return;
      }

      final data = jsonDecode(response.body);

      if (data is! Map ||
          data['ok'] != true ||
          data['fecha'] is! String) {
        return;
      }

      final fechaServidor = data['fecha'] as String;

      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
          .hasMatch(fechaServidor)) {
        return;
      }

      final guardado = await prefs.setString(
        clave,
        fechaServidor,
      );

      if (!guardado) {
        print('>>> ⚠️ [ACTIVIDAD ANONIMA] Error al guardar fecha');
        return;
      }

      print(
        '>>> ✅ [ACTIVIDAD ANONIMA] Registrada: $fechaServidor',
      );

    } catch (e) {
      print(
        '>>> ⚠️ [ACTIVIDAD ANONIMA] Error: ${e.runtimeType}',
      );
    } finally {
      _reportandoActividad = false;
    }
  }

  Future<void> _cargarPais() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    final clave = 'pais_usuario_${user.uid}';
    final prefs = await SharedPreferences.getInstance();

    final guardado = prefs.getString(clave);
    if (guardado != null &&
    guardado.isNotEmpty &&
    mounted &&
    _codigoPais != guardado) {
      setState(() => _codigoPais = guardado);
    }

    try {
      final idToken = await user.getIdToken();
      final r = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/usuarios/${user.uid}'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode == 200) {
        final data = jsonDecode(r.body);
        final codigo = _limpiarCodigoPais(data['pais']?.toString());
        await prefs.setString(clave, codigo);
        if (mounted && _codigoPais != codigo) {
  setState(() => _codigoPais = codigo);
}
      }
    } catch (e) {
      print('Error al cargar país: $e');
    }
  }

  // Solo letras, en mayúscula, entre 2 y 3 caracteres (si no, CR)
  String _limpiarCodigoPais(String? raw) {
    final c = (raw ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    if (c.length < 2) return 'CR';
    return c.length > 3 ? c.substring(0, 3) : c;
  }

  Future<List<String>> _obtenerBloqueados() async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (uid.isEmpty) return [];

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/bloquear/$uid'),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        return data.map((e) => e['usuario_bloqueado'].toString()).toList();
      }
      return [];
    } catch (e) {
      print('Error al obtener bloqueados: $e');
      return [];
    }
  }

  Future<void> _cargarBloqueados() async {
    final nuevos = await _obtenerBloqueados();

    if (!mounted) {
      return;
    }

    setState(() {
      _bloqueados = nuevos;

      _productosDestacados = _productosDestacados
          .where((p) => !nuevos.contains(p.vendedorId ?? ''))
          .toList();

      _combinarResultadosBusqueda();
    });

    print('>>> BLOQUEADOS ACTUALIZADOS: $_bloqueados');
  }
String get _claveCacheDestacados =>
    'destacados_cache_${FirebaseAuth.instance.currentUser?.uid ?? ''}';

Future<void> _cargarDestacadosDeCache() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_claveCacheDestacados);
    if (cached == null) return;
    final List data = jsonDecode(cached);
    final lista = data.map((json) => Producto.fromJson(json)).toList();
    // Solo si todavía no llegó la lista fresca del servidor
    if (mounted && _productosDestacados.isEmpty) {
      setState(() {
        _productosDestacados = lista;
      });
    }
    print('>>> DESTACADOS DESDE CACHÉ: ${lista.length}');
  } catch (e) {
    print('Error al leer caché de destacados: $e');
  }
}

Future<void> _cargarProductosDestacados() async {
  try {
    print('>>> 1. INICIANDO CARGA DE DESTACADOS');

    final relojHome = Stopwatch()..start();

    // ⚡ Obtener token una sola vez.
    final idToken =
        await FirebaseAuth.instance.currentUser?.getIdToken();

    final headers = <String, String>{
      if (idToken != null)
        'Authorization': 'Bearer $idToken',
    };

    // ⚡ Ejecutar ambas consultas simultáneamente.
    final respuestas = await Future.wait([
      http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/productos/impulsados'),
        headers: headers,
      ),
      http.get(
        Uri.parse('https://mimarketplace-production.up.railway.app/api/productos'),
        headers: headers,
      ),
    ]);

    if (!mounted) return;

    final impulsadosResponse = respuestas[0];
    final response = respuestas[1];

    debugPrint(
      '>>> [CARGA HOME] Consultas: ${relojHome.elapsedMilliseconds}ms',
    );

    print('>>> IMPULSADOS STATUS: ${impulsadosResponse.statusCode}');


    List<Producto> impulsados = [];
    if (impulsadosResponse.statusCode == 200) {
      final List dataImpulsados = jsonDecode(impulsadosResponse.body);
      impulsados = dataImpulsados
          .map((json) => Producto.fromJson(json))
          .toList();
      print('>>> IMPULSADOS: ${impulsados.length}');
    }


    print('>>> 2. STATUS CODE: ${response.statusCode}');

    if (response.statusCode == 200) {
      final List data = jsonDecode(response.body);
      print('>>> 3. TOTAL PRODUCTOS: ${data.length}');

      // FILTRAR SOLO PRODUCTOS CON IMAGEN DESTACADA
      final destacados = data.where((p) {
        final imgDestacada = p['imagen_destacada'] ?? '';
        return imgDestacada.isNotEmpty;
      }).toList();
      print('>>> 4. PRODUCTOS CON IMAGEN DESTACADA: ${destacados.length}');

      // FILTRAR BLOQUEADOS
      print('>>> 5. BLOQUEADOS ACTUALES: $_bloqueados');
      final filtrados = destacados.where((p) {
        final vendedorId = p['vendedor_id']?.toString() ?? '';
        final estaBloqueado = _bloqueados.contains(vendedorId);
        return !estaBloqueado;
      }).toList();

      // 🔥 3. CONVERTIR A Producto
      final destacadosProductos =
          filtrados.map((json) => Producto.fromJson(json)).toList();

      // 🔥 4. QUITAR DE LA LISTA NORMAL LOS QUE YA ESTÁN EN IMPULSADOS
      final idsImpulsados = impulsados.map((p) => p.id).toSet();
      final destacadosSinDuplicados = destacadosProductos
          .where((p) => !idsImpulsados.contains(p.id))
          .toList();

      // 🔥 5. COMBINAR: IMPULSADOS PRIMERO, LUEGO DESTACADOS
      final listaFinal = [...impulsados, ...destacadosSinDuplicados];

      print('>>> 6. LISTA FINAL: ${listaFinal.length}');
      print('>>>    - Impulsados: ${impulsados.length}');
      print('>>>    - Destacados: ${destacadosSinDuplicados.length}');

      // 🔥 Guardar en caché para abrir rápido la próxima vez
      final jsonCache = jsonEncode(listaFinal.map((p) => p.toJson()).toList());
      SharedPreferences.getInstance()
          .then((prefs) => prefs.setString(_claveCacheDestacados, jsonCache));

      if (!mounted) return;

      setState(() {
        _productosDestacados = listaFinal;
      });

      // 🔥 Precargar el anuncio después de mostrar el catálogo.
      _timerPrecargaAnuncio?.cancel();

      _timerPrecargaAnuncio = Timer(
        const Duration(seconds: 2),
        () {
          if (!mounted) return;

          if (WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed) {
            return;
          }

          if (ModalRoute.of(context)?.isCurrent != true) {
            return;
          }

          if (!RewardedAdManager.isAdLoaded) {
            debugPrint('>>> 📢 [HOME] Precargando anuncio');
            RewardedAdManager.loadRewardedAd();
          }
        },
      );
    }
  } catch (e) {
    print('Error al cargar productos destacados: $e');
  }
}
  // ============ 🔥 NUEVO: CARGAR FAVORITOS DEL USUARIO ============
  Future<void> _cargarFavoritos() async {
    // 🔥 Mostrar corazones al instante desde la caché
    try {
      final uidCache = FirebaseAuth.instance.currentUser?.uid;
      if (uidCache != null && _favoritosVisuales.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        final cached = prefs.getString('favoritos_$uidCache');
        if (cached != null) {
          final List data = jsonDecode(cached);
          if (mounted) {
            setState(() {
              for (var item in data) {
                final id = int.tryParse(item['id']?.toString() ?? '0');
                if (id != null) _favoritosVisuales.add(id);
              }
            });
          }
        }
      }
    } catch (e) {
      print('Error al leer caché de favoritos: $e');
    }
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;

      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      final response = await http.get(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/favoritos/${user.uid}',
        ),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        setState(() {
          _favoritosVisuales.clear();
          for (var item in data) {
            final id = int.tryParse(item['id']?.toString() ?? '0');
            if (id != null) {
              _favoritosVisuales.add(id);
            }
          }
        });
        print('>>> ✅ Favoritos cargados: ${_favoritosVisuales.length}');
        SharedPreferences.getInstance().then(
          (p) => p.setString('favoritos_${user.uid}', response.body),
        );
      }
    } catch (e) {
      print('Error al cargar favoritos: $e');
    }
  }

  // ============ 🔥 NUEVO: TOGGLE FAVORITO (BACKEND) ============
  // 🔥 Actualiza solo la caché (no toca los corazones en pantalla)
  Future<void> _actualizarCacheFavoritos() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final idToken = await user.getIdToken();
      final r = await http.get(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/favoritos/${user.uid}',
        ),
        headers: {
          if (idToken != null) 'Authorization': 'Bearer $idToken',
        },
      );
      if (r.statusCode == 200) {
        final p = await SharedPreferences.getInstance();
        await p.setString('favoritos_${user.uid}', r.body);
      }
    } catch (e) {
      print('Error al actualizar caché de favoritos: $e');
    }
  }

  Future<void> _toggleFavorito(Producto producto) async {
    await _toggleFavoritoInterno(producto);
    _actualizarCacheFavoritos();
  }

  Future<void> _toggleFavoritoInterno(Producto producto) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final esFavorito = _favoritosVisuales.contains(producto.id);

    // 🔥 ACTUALIZACIÓN OPTIMISTA (cambia el icono YA)
    setState(() {
      if (esFavorito) {
        _favoritosVisuales.remove(producto.id);
      } else {
        _favoritosVisuales.add(producto.id);
      }
    });

    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (esFavorito) {
        // QUITAR DE FAVORITOS
        final response = await http.delete(
          Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/favoritos',
          ),
          headers: {
            'Content-Type': 'application/json',
            if (idToken != null) 'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({
            'usuario_id': user.uid,
            'producto_id': producto.id.toString(),
          }),
        );
        if (response.statusCode != 200) {
          throw Exception('Error al quitar: ${response.statusCode}');
        }
      } else {
        // AGREGAR A FAVORITOS
        final response = await http.post(
          Uri.parse(
            'https://mimarketplace-production.up.railway.app/api/favoritos',
          ),
          headers: {
            'Content-Type': 'application/json',
            if (idToken != null) 'Authorization': 'Bearer $idToken',
          },
          body: jsonEncode({
            'usuario_id': user.uid,
            'producto_id': producto.id.toString(),
          }),
        );
        if (response.statusCode != 200 && response.statusCode != 201) {
          throw Exception('Error al agregar: ${response.statusCode}');
        }
      }
    } catch (e) {
      // 🔥 REVERTIR SI FALLA
      setState(() {
        if (esFavorito) {
          _favoritosVisuales.add(producto.id);
        } else {
          _favoritosVisuales.remove(producto.id);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 1),
        ),
      );
    }
  }

  // ============================================================
  // 🔎 BUSCADOR HÍBRIDO DE MIMARKETPLACE
  // ============================================================

  bool _busquedaVigente(int version) {
    return mounted && version == _versionBusqueda;
  }

  void _cambiarBusqueda(String value) {



    final version = ++_versionBusqueda;
    final consulta = value.trim();

    final consultaValida =
        consulta.length >= 2 &&
        consulta.length <= 200;

    setState(() {
      _busqueda = value;
      _modoBusqueda = consulta.isNotEmpty;

      _resultadosBusqueda = [];
      _resultadosTextuales = [];
      _resultadosSemanticos = [];

      _buscandoTexto = consultaValida;
      _buscandoSemantica =
          consultaValida && consulta.length >= 3;
    });

    if (!consultaValida) {
      return;
    }

    unawaited(_ejecutarBusqueda(consulta, version, semantica: false));

    if (consulta.length >= 3) {
      unawaited(_ejecutarBusqueda(consulta, version, semantica: true));
      unawaited(_registrarBusqueda(consulta, version));
    }
  }

  // 🔥 COMBINAR RESULTADOS SIN DUPLICADOS
  void _combinarResultadosBusqueda() {

    final ids = <int>{};
    final combinados = <Producto>[];

    for (final producto in [
      ..._resultadosTextuales,
      ..._resultadosSemanticos,
    ]) {

      if (_bloqueados.contains(producto.vendedorId ?? '')) {
        continue;
      }

      if (ids.add(producto.id)) {
        combinados.add(producto);
      }
    }

    _resultadosBusqueda = combinados;
  }

  // 🔥 CONSULTAR BACKEND
  Future<void> _ejecutarBusqueda(
    String consulta,
    int version, {
    required bool semantica,
  }) async {

    final tipo = semantica ? 'SEMANTICA' : 'TEXTUAL';
    final cronometro = Stopwatch()..start();

    try {

      if (!_busquedaVigente(version)) {
        return;
      }

      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid;
      final idToken = await user?.getIdToken();

      if (
        !_busquedaVigente(version) ||
        FirebaseAuth.instance.currentUser?.uid != uid
      ) {
        return;
      }

      if (user != null && idToken == null) {
        throw StateError('Token no disponible');
      }

      final ruta = semantica
          ? '/api/productos/buscar-semantica'
          : '/api/productos/buscar';

      final uri = Uri.https(
        'mimarketplace-production.up.railway.app',
        ruta,
        {'q': consulta},
      );

      print('>>> 🔎 [BUSQUEDA $tipo] Iniciada');

      final response = await http.get(
        uri,
        headers: {
          if (idToken != null)
            'Authorization': 'Bearer $idToken',
        },
      ).timeout(
        Duration(seconds: semantica ? 30 : 10),
      );

      // 🔐 Ignorar respuestas de búsquedas anteriores.
      if (
        !_busquedaVigente(version) ||
        FirebaseAuth.instance.currentUser?.uid != uid
      ) {
        print('>>> ⏭️ [BUSQUEDA $tipo] Respuesta descartada');
        return;
      }

      if (response.statusCode != 200) {

        print(
          '>>> ⚠️ [BUSQUEDA $tipo] HTTP ${response.statusCode}',
        );

        return;
      }

      final List data = jsonDecode(response.body);

      final productos = data
          .where((p) {

            final vendedorId =
                p['vendedor_id']?.toString() ?? '';

            return !_bloqueados.contains(vendedorId);
          })
          .map((json) => Producto.fromJson(json))
          .toList();

      setState(() {

        if (semantica) {
          _resultadosSemanticos = productos;
        } else {
          _resultadosTextuales = productos;
        }

        _combinarResultadosBusqueda();
      });

      print(
        '>>> ✅ [BUSQUEDA $tipo] '
        'Recibidos: ${productos.length} | '
        'Combinados: ${_resultadosBusqueda.length} | '
        'Tiempo: ${cronometro.elapsedMilliseconds} ms',
      );

    } catch (e) {

      if (_busquedaVigente(version)) {

        print(
          '>>> ⚠️ [BUSQUEDA $tipo] Error: ${e.runtimeType}',
        );
      }

    } finally {

      cronometro.stop();

      if (_busquedaVigente(version)) {

        setState(() {

          if (semantica) {
            _buscandoSemantica = false;
          } else {
            _buscandoTexto = false;
          }
        });
      }
    }
  }

  // 🔥 REGISTRAR LA BÚSQUEDA SIN BLOQUEAR LOS RESULTADOS
  Future<void> _registrarBusqueda(
    String consulta,
    int version,
  ) async {

    try {

      if (!_busquedaVigente(version)) {
        return;
      }

      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        return;
      }

      final idToken = await user.getIdToken();

      if (
        !_busquedaVigente(version) ||
        FirebaseAuth.instance.currentUser?.uid != user.uid ||
        idToken == null
      ) {
        return;
      }

      final response = await http.post(
        Uri.parse(
          'https://mimarketplace-production.up.railway.app/api/busquedas-app',
        ),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'usuario_id': user.uid,
          'termino': consulta,
        }),
      ).timeout(
        const Duration(seconds: 10),
      );

      if (response.statusCode == 201) {

        print('>>> ✅ [BUSQUEDA] Término registrado');

      } else if (response.statusCode == 403) {

        print(
          '>>> ⛔ No se guardó búsqueda: usuario sin consentimiento',
        );

      } else {

        print(
          '>>> ⚠️ Error al guardar búsqueda: ${response.statusCode}',
        );
      }

    } catch (e) {

      print(
        '>>> ⚠️ Error al registrar búsqueda: ${e.runtimeType}',
      );
    }
  }

  void _hideIndicator() {
    if (_showSwipeIndicator) {
      setState(() {
        _showSwipeIndicator = false;
      });
    }
  }

  // 🔥 GETTER DE FILTROS
  bool get _hayFiltros =>
      _filtroCanton != 'Todos' ||
      _filtroPrecioMin != null ||
      _filtroPrecioMax != null;

  // 🔥 APLICAR FILTROS A UNA LISTA
  List<Producto> _aplicarFiltros(List<Producto> lista) {
    if (!_hayFiltros) return lista;

    return lista.where((p) {
      // Filtro por cantón
      if (_filtroCanton != 'Todos') {
        final cantonProducto = (p.canton ?? '').toString().trim();
        if (cantonProducto.toLowerCase() != _filtroCanton.toLowerCase()) {
          return false;
        }
      }

      // Filtro por precio mínimo
      if (_filtroPrecioMin != null && p.precio < _filtroPrecioMin!) {
        return false;
      }

      // Filtro por precio máximo
      if (_filtroPrecioMax != null && p.precio > _filtroPrecioMax!) {
        return false;
      }

      return true;
    }).toList();
  }

  // 🔥 LIMPIAR FILTROS
  void _limpiarFiltros() {
    setState(() {
      _filtroCanton = 'Todos';
      _filtroPrecioMin = null;
      _filtroPrecioMax = null;
      _filtrosActivos = false;
    });
  }

  // ============ 🔥 NUEVO: MOSTRAR FILTROS (SOLO UI) ============
   void _mostrarFiltros() {
    final TextEditingController precioMinCtrl = TextEditingController(
      text: _filtroPrecioMin?.toStringAsFixed(0) ?? '',
    );
    final TextEditingController precioMaxCtrl = TextEditingController(
      text: _filtroPrecioMax?.toStringAsFixed(0) ?? '',
    );
    String cantonTemp = _filtroCanton;

    final List<String> cantones = [
      'Todos',
      'Abangares', 'Acosta', 'Alajuela', 'Alajuelita', 'Alvarado', 'Aserrí',
      'Atenas', 'Bagaces', 'Barva', 'Belén', 'Buenos Aires', 'Cañas', 'Carrillo',
      'Cartago', 'Corredores', 'Coto Brus', 'Curridabat', 'Desamparados', 'Dota',
      'El Guarco', 'Escazú', 'Esparza', 'Flores', 'Garabito', 'Goicoechea',
      'Golfito', 'Grecia', 'Guácimo', 'Guatuso', 'Heredia', 'Hojancha', 'Jiménez',
      'La Cruz', 'La Unión', 'León Cortés', 'Liberia', 'Limón', 'Los Chiles',
      'Matina', 'Monteverde', 'Montes de Oca', 'Montes de Oro', 'Mora', 'Moravia',
      'Nandayure', 'Naranjo', 'Nicoya', 'Oreamuno', 'Orotina', 'Osa', 'Palmares',
      'Paraíso', 'Parrita', 'Pérez Zeledón', 'Pococí', 'Poás', 'Puntarenas',
      'Puriscal', 'Quepos', 'Río Cuarto', 'San Carlos', 'San Isidro', 'San José',
      'San Mateo', 'San Pablo', 'San Rafael', 'San Ramón', 'Santa Ana',
      'Santa Bárbara', 'Santa Cruz', 'Santo Domingo', 'Sarapiquí', 'Sarchí',
      'Siquirres', 'Talamanca', 'Tarrazú', 'Tibás', 'Tilarán', 'Turrialba',
      'Turrubares', 'Upala', 'Vásquez de Coronado', 'Zarcero',
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setStateModal) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 12),
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          const Icon(Icons.filter_list, color: Color(0xFF087FE8)),
                          const SizedBox(width: 8),
                          Text(
                            AppLocalizations.of(context)!.filtrarProductos,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // CANTÓN
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        AppLocalizations.of(context)!.canton,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: Colors.grey.shade100,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: cantonTemp,
                            isExpanded: true,
                            icon: const Icon(Icons.arrow_drop_down),
                            menuMaxHeight: 350,
                            items: cantones.map((c) {
                              return DropdownMenuItem<String>(
                                value: c,
                                child: Text(c),
                              );
                            }).toList(),
                            onChanged: (value) {
                              setStateModal(() {
                                cantonTemp = value ?? 'Todos';
                              });
                            },
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),

                    // PRECIO
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text(
                        AppLocalizations.of(context)!.rangoPrecio,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: precioMinCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                hintText: 'Mín',
                                prefixText: '₡ ',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: precioMaxCtrl,
                              keyboardType: TextInputType.number,
                              decoration: InputDecoration(
                                hintText: 'Máx',
                                prefixText: '₡ ',
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // BOTONES
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                setStateModal(() {
                                  cantonTemp = 'Todos';
                                  precioMinCtrl.clear();
                                  precioMaxCtrl.clear();
                                });
                              },
                              style: OutlinedButton.styleFrom(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(AppLocalizations.of(context)!.limpiar),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              onPressed: () {
                                final min = double.tryParse(
                                    precioMinCtrl.text.trim());
                                final max = double.tryParse(
                                    precioMaxCtrl.text.trim());

                                setState(() {
                                  _filtroCanton = cantonTemp;
                                  _filtroPrecioMin = min;
                                  _filtroPrecioMax = max;
                                  _filtrosActivos = _hayFiltros;
                                });

                                Navigator.pop(context);

                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      _hayFiltros
                                          ? AppLocalizations.of(context)!.filtrosAplicados
                                          : AppLocalizations.of(context)!.sinFiltrosAplicados,
                                    ),
                                    backgroundColor: _hayFiltros
                                        ? Colors.green
                                        : Colors.grey,
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF087FE8),
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: Text(
                                AppLocalizations.of(context)!.aplicarFiltros,
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      height: MediaQuery.of(context).viewPadding.bottom + 40,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(130),
        child: ClipPath(
          clipper: BottomBevelledClipper(),
          child: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: Colors.white,
            elevation: 0,
            toolbarHeight: 130,
            centerTitle: false,
            automaticallyImplyLeading: false,
            flexibleSpace: Stack(
              children: [
                Container(
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF1E3A8A),
                        Color(0xFF1A56DB),
                        Color(0xFF2563EB),
                        Color(0xFF3B82F6),
                      ],
                      stops: [0.0, 0.4, 0.7, 1.0],
                    ),
                  ),
                ),
                Positioned(
                  top: -50,
                  right: -80,
                  child: Container(
                    width: 250,
                    height: 250,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3BA6F5).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.only(
                        bottomLeft: Radius.circular(200),
                        topLeft: Radius.circular(200),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  bottom: -60,
                  left: -60,
                  child: Container(
                    width: 300,
                    height: 300,
                    decoration: BoxDecoration(
                      color: const Color(0xFF053B6E).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.only(
                        topRight: Radius.circular(250),
                        bottomRight: Radius.circular(250),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 20,
                  left: -40,
                  child: Container(
                    width: 180,
                    height: 180,
                    decoration: BoxDecoration(
                      color: const Color(0xFF7CC5FA).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.only(
                        bottomRight: Radius.circular(150),
                        topRight: Radius.circular(150),
                      ),
                    ),
                  ),
                ),
                Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'MiMarketplace$_codigoPais',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 2),
                              RichText(
                                text: const TextSpan(
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                                  children: [
                                    TextSpan(
                                      text: 'Compra',
                                      style: TextStyle(color: Color(0xFFFFB74D)),
                                    ),
                                    TextSpan(
                                      text: '. ',
                                      style: TextStyle(color: Colors.white70),
                                    ),
                                    TextSpan(
                                      text: 'Vende',
                                      style: TextStyle(color: Color(0xFF4CAF50)),
                                    ),
                                    TextSpan(
                                      text: '. ',
                                      style: TextStyle(color: Colors.white70),
                                    ),
                                    TextSpan(
                                      text: 'Encuentra',
                                      style: TextStyle(color: Color(0xFFE57373)),
                                    ),
                                    TextSpan(
                                      text: '.',
                                      style: TextStyle(color: Colors.white70),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Text(
                            _codigoPais.length == 2
                                ? String.fromCharCodes(
                                    _codigoPais.codeUnits.map((c) => 0x1F1E6 + c - 65))
                                : '🌎',
                            style: const TextStyle(fontSize: 24),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(
                                Icons.search,
                                color: Colors.black87,
                                size: 20,
                              ),
                              tooltip: AppLocalizations.of(context)!.buscarProductos,
                              onPressed: () {
                                FocusScope.of(context).unfocus();
                                _cambiarBusqueda(_busquedaController.text);
                              },
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                controller: _busquedaController,
                                style: const TextStyle(color: Colors.black87),
                                decoration: InputDecoration(
                                  hintText: AppLocalizations.of(context)!.buscarProductos,
                                  hintStyle: const TextStyle(color: Color.fromARGB(255, 0, 0, 0)),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                                ),
                                  textInputAction: TextInputAction.search,
                                  onChanged: (_) => setState(() {}),
                                  onSubmitted: (value) {
                                    FocusScope.of(context).unfocus();
                                    _cambiarBusqueda(value);
                                  },
                              ),
                            ),
                            if (_busquedaController.text.isNotEmpty || _busqueda.isNotEmpty)
                              IconButton(
                                icon: const Icon(Icons.clear, color: Colors.grey, size: 20),
                                onPressed: () {
                                  _busquedaController.clear();
                                  FocusScope.of(context).unfocus();
                                  _cambiarBusqueda('');
                                },
                              ),
                            const SizedBox(width: 4),
                            Stack(
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons.filter_list,
                                    color: Colors.black54,
                                    size: 24,
                                  ),
                                  onPressed: _mostrarFiltros,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  tooltip: 'Filtrar',
                                ),
                                // 🔥 PUNTITO INDICADOR SI HAY FILTROS "APLICADOS"
                                if (_filtrosActivos)
                                  Positioned(
                                    right: 0,
                                    top: 0,
                                    child: Container(
                                      width: 8,
                                      height: 8,
                                      decoration: const BoxDecoration(
                                        color: Colors.red,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFF9FAFB),
        ),
        child: Stack(
          children: [
            // 🔥 BURBUJAS DE FONDO
            Positioned(
              top: 50,
              left: -20,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.08),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              top: 200,
              right: -30,
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.06),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              bottom: 100,
              left: -50,
              child: Container(
                width: 200,
                height: 200,
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.05),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              bottom: 300,
              right: -10,
              child: Container(
                width: 100,
                height: 100,
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.07),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              top: 400,
              left: 30,
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.05),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              bottom: 50,
              right: 40,
              child: Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: Colors.blue.withValues(alpha: 0.06),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            // 🔥 CONTENIDO PRINCIPAL
            _modoBusqueda
                ? _resultadosBusqueda.isEmpty
                    ? (_buscandoTexto || _buscandoSemantica)
                        ? const Center(
                            child: CircularProgressIndicator(
                              color: Color(0xFF087FE8),
                              strokeWidth: 2.5,
                            ),
                          )
                        : Center(
                            child: Text(
                              AppLocalizations.of(context)!.noHayResultados,
                              style: const TextStyle(
                                fontSize: 16,
                                color: Colors.grey,
                              ),
                            ),
                          )
                    : Builder(
                        builder: (context) {
                          final filtrados = _aplicarFiltros(_resultadosBusqueda);

                          if (
                            filtrados.isEmpty &&
                            (_buscandoTexto || _buscandoSemantica)
                          ) {
                            return const Center(
                              child: CircularProgressIndicator(
                                color: Color(0xFF087FE8),
                                strokeWidth: 2.5,
                              ),
                            );
                          }

                          if (filtrados.isEmpty) {
                            return Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.search_off, size: 64, color: Colors.grey),
                                    const SizedBox(height: 12),
                                    Text(
                                      _hayFiltros
                                          ? AppLocalizations.of(context)!.noHayProductosConFiltros
                                          : AppLocalizations.of(context)!.noHayResultados,
                                      style: const TextStyle(fontSize: 16, color: Colors.grey),
                                      textAlign: TextAlign.center,
                                    ),
                                    if (_hayFiltros) ...[
                                      const SizedBox(height: 16),
                                      OutlinedButton.icon(
                                        onPressed: _limpiarFiltros,
                                        icon: const Icon(Icons.clear),
                                        label: Text(AppLocalizations.of(context)!.quitarFiltros),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }
                          return Column(
                            children: [
                              if (_hayFiltros)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                  color: Colors.white,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Wrap(
                                          spacing: 6,
                                          runSpacing: 4,
                                          children: [
                                            if (_filtroCanton != 'Todos')
                                              Chip(
                                                label: Text('📍 $_filtroCanton', style: const TextStyle(fontSize: 11)),
                                                backgroundColor: const Color(0xFF087FE8).withValues(alpha: 0.15),
                                                deleteIcon: const Icon(Icons.close, size: 14),
                                                onDeleted: () {
                                                  setState(() {
                                                    _filtroCanton = 'Todos';
                                                    _filtrosActivos = _hayFiltros;
                                                  });
                                                },
                                              ),
                                            if (_filtroPrecioMin != null || _filtroPrecioMax != null)
                                              Chip(
                                                label: Text(
                                                  '💰 ${_filtroPrecioMin?.toStringAsFixed(0) ?? '0'} - ${_filtroPrecioMax?.toStringAsFixed(0) ?? '∞'}',
                                                  style: const TextStyle(fontSize: 11),
                                                ),
                                                backgroundColor: Colors.green.shade100,
                                                deleteIcon: const Icon(Icons.close, size: 14),
                                                onDeleted: () {
                                                  setState(() {
                                                    _filtroPrecioMin = null;
                                                    _filtroPrecioMax = null;
                                                    _filtrosActivos = _hayFiltros;
                                                  });
                                                },
                                              ),
                                          ],
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: _limpiarFiltros,
                                        child: const Text('Limpiar', style: TextStyle(fontSize: 12)),
                                      ),
                                    ],
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    '${filtrados.length} resultado${filtrados.length == 1 ? '' : 's'}',
                                    style: TextStyle(color: Colors.grey[700], fontSize: 13),
                                  ),
                                ),
                              ),

                              if (_buscandoTexto || _buscandoSemantica)
                                const LinearProgressIndicator(
                                  minHeight: 2,
                                  color: Color(0xFF087FE8),
                                  backgroundColor: Color(0xFFE5E7EB),
                                ),

                              Expanded(
                                child: GridView.builder(
                                  padding: const EdgeInsets.all(12),
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio: 0.9,
                                  ),
                                  itemCount: filtrados.length,
                                  itemBuilder: (context, index) {
                                    final producto = filtrados[index];
                          return GestureDetector(
                            onTap: () => DetalleProductoScreen.abrirVerificado(
                              context,
                              producto: producto,
                              onBloqueoCambiado: _cargarBloqueados,
                              onNoDisponible: () {
                                if (!mounted) return;
                                setState(() {
                                  _productosDestacados = _productosDestacados
                                      .where((p) => p.id != producto.id)
                                      .toList();
                                  _resultadosTextuales = _resultadosTextuales
                                      .where((p) => p.id != producto.id)
                                      .toList();
                                  _resultadosSemanticos = _resultadosSemanticos
                                      .where((p) => p.id != producto.id)
                                      .toList();
                                  _combinarResultadosBusqueda();
                                });
                              },
                            ),
                            child: Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.grey.withValues(alpha: 0.15),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    height: 90,
                                    width: double.infinity,
                                    decoration: BoxDecoration(
                                      color: Colors.grey.shade200,
                                      borderRadius: const BorderRadius.only(
                                        topLeft: Radius.circular(12),
                                        topRight: Radius.circular(12),
                                      ),
                                    ),
                                    child: producto.imagenUrl != null
                                        ? CachedNetworkImage(
                                            imageUrl: producto.imagenMiniatura != null && producto.imagenMiniatura!.isNotEmpty
                                                ? 'https://mimarketplace-production.up.railway.app${producto.imagenMiniatura}'
                                                : 'https://mimarketplace-production.up.railway.app${producto.imagenUrl}',
                                            fit: BoxFit.cover,
                                            placeholder: (context, url) => Container(
                                              color: Colors.grey.shade200,
                                              child: const Icon(Icons.image, size: 40, color: Colors.grey),
                                            ),
                                            errorWidget: (context, url, error) => Container(
                                              color: Colors.grey.shade200,
                                              child: const Icon(Icons.broken_image, size: 40, color: Colors.grey),
                                            ),
                                          )
                                        : Container(
                                            color: Colors.grey.shade200,
                                            child: const Icon(Icons.image, size: 40, color: Colors.grey),
                                          ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          producto.nombre,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '₡${producto.precio.toStringAsFixed(0)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: Colors.blue.shade700,
                                            fontSize: 16,
                                          ),
                                        ),
                                        if (producto.provincia != null && producto.provincia!.isNotEmpty)
                                          Text(
                                            producto.provincia!,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Colors.grey,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                                  },
                                ),
                              ),
                            ],
                          );
                        },
                      )
                : SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                AppLocalizations.of(context)!.categorias,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => TodasCategoriasScreen(
                                        bloqueados: _bloqueados,
                                      ),
                                    ),
                                  );
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  foregroundColor: const Color(0xFF087FE8),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      AppLocalizations.of(context)!.verTodas,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(Icons.arrow_forward_ios, size: 14),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          onTap: _hideIndicator,
                          onVerticalDragStart: (_) => _hideIndicator(),
                          onHorizontalDragStart: (_) => _hideIndicator(),
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              SizedBox(
                                height: 65,
                                child: ListView.builder(
                                  controller: _scrollController,
                                  scrollDirection: Axis.horizontal,
                                  reverse: true,
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                  itemCount: categorias.length,
                                  itemBuilder: (context, index) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 1),
                                      child: SizedBox(
                                        width: 55,
                                        height: 55,
                                        child: _buildCategoryCard(categorias[index]),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              if (_showSwipeIndicator)
                                Positioned(
                                  right: 16,
                                  top: 10,
                                  child: const SwipeAnimationIndicator(),
                                ),
                            ],
                          ),
                        ),
                        Container(
                          margin: const EdgeInsets.only(top: 20),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              AppLocalizations.of(context)!.productosDestacados,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: Colors.black87,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: _productosDestacados.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 20),
                                    child: Text(
                                      AppLocalizations.of(context)!.noHayProductosDestacados,
                                      style: const TextStyle(color: Colors.grey),
                                    ),
                                  ),
                                )
                              : RelojProductosRecientes(
                                  productos: _productosDestacados,
                                  child: GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    childAspectRatio: 1.0,
                                  ),
                                  itemCount: _productosDestacados.length,
                                  itemBuilder: (context, index) {
                                    final producto = _productosDestacados[index];
                                    final bool esFav = _favoritosVisuales.contains(producto.id);

                                    return Container(
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(12),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.grey.withValues(alpha: 0.15),
                                            blurRadius: 8,
                                            offset: const Offset(0, 3),
                                          ),
                                        ],
                                      ),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(12),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            // 🔥 IMAGEN (con overlay de nombre y corazón)
                                            Expanded(
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  // Imagen
                                                  GestureDetector(
                                                    onTap: () async {
                                                      var articulo = producto;
                                                      var imagen = producto.imagenDestacada ??
                                                          producto.imagenUrl ??
                                                          '';
                                                      final esArticuloRevisor = producto.id == 44;
                                                      final productosVisor = esArticuloRevisor
                                                          ? List<Producto>.of(_productosDestacados)
                                                          : _productosDestacados;
                                                      final indiceVisor = esArticuloRevisor
                                                          ? productosVisor.indexWhere((p) => p.id == 44)
                                                          : index;
                                                      if (indiceVisor < 0) return;

                                                      if (esArticuloRevisor) {
                                                        try {
                                                          final token = await FirebaseAuth
                                                              .instance.currentUser
                                                              ?.getIdToken();
                                                          final respuesta = await http.get(
                                                            Uri.https(
                                                              'mimarketplace-production.up.railway.app',
                                                              '/api/productos/${producto.id}',
                                                            ),
                                                            headers: {
                                                              if (token != null)
                                                                'Authorization': 'Bearer $token',
                                                            },
                                                          ).timeout(const Duration(seconds: 8));

                                                          if (respuesta.statusCode == 200) {
                                                            articulo = Producto.fromJson(
                                                              jsonDecode(respuesta.body),
                                                            );
                                                            imagen = articulo.imagenDestacada?.trim() ?? '';
                                                          }
                                                        } catch (error) {
                                                          debugPrint('Error al cargar la imagen del artículo: $error');
                                                        }
                                                      }

                                                      if (!context.mounted) return;
                                                      if (esArticuloRevisor) {
                                                        productosVisor[indiceVisor] = articulo;
                                                      }
                                                      if (imagen.isEmpty) {
                                                        ScaffoldMessenger.of(context)
                                                            .showSnackBar(
                                                          const SnackBar(
                                                              content: Text(
                                                                  'Este producto no tiene imagen')),
                                                        );
                                                        return;
                                                      }
                                                      Navigator.push(
                                                        context,
                                                        MaterialPageRoute(
                                                          builder: (context) =>
                                                              ImagenCompletaScreen(
                                                            imagenUrl: imagen,
                                                            nombreProducto:
                                                                producto.nombre,
                                                            producto: articulo,
                                                            productos: productosVisor,
                                                            indiceInicial: indiceVisor,
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                    child: producto.imagenDestacada != null &&
                                                            producto.imagenDestacada!
                                                                .isNotEmpty
                                                        ? CachedNetworkImage(
                                                            imageUrl: 'https://mimarketplace-production.up.railway.app${producto.imagenDestacada}',
memCacheWidth: 768,
                                                            fit: BoxFit.cover,
                                                            errorWidget:
                                                                (_, _, _) =>
                                                                    Container(
                                                              color: Colors
                                                                  .grey.shade200,
                                                              child: const Icon(
                                                                  Icons.image,
                                                                  size: 40,
                                                                  color: Colors
                                                                      .grey),
                                                            ),
                                                          )
                                                        : (producto.imagenUrl != null &&
                                                                producto.imagenUrl!
                                                                    .isNotEmpty
                                                            ? CachedNetworkImage(
                                                                imageUrl: 'https://mimarketplace-production.up.railway.app${producto.imagenUrl}',
                                                                memCacheWidth: 768,
                                                                fit: BoxFit.cover,
                                                                errorWidget:
                                                                    (_, _, _) =>
                                                                        Container(
                                                                  color: Colors
                                                                      .grey.shade200,
                                                                  child: const Icon(
                                                                      Icons.image,
                                                                      size: 40,
                                                                      color: Colors
                                                                          .grey),
                                                                ),
                                                              )
                                                            : Container(
                                                                color: Colors
                                                                    .grey.shade200,
                                                                child: const Icon(
                                                                    Icons.image,
                                                                    size: 40,
                                                                    color: Colors
                                                                        .grey),
                                                              )),
                                                  ),
                                                  EtiquetaProductoReciente(
                                                    producto: producto,
                                                    margenFinal: 42,
                                                  ),
                                                  // 🔥 CORAZÓN ARRIBA A LA DERECHA
                                                  Positioned(
                                                    top: 6,
                                                    right: 6,
                                                    child: GestureDetector(
                                                      onTap: () =>
                                                          _toggleFavorito(producto),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets.all(6),
                                                        decoration: BoxDecoration(
                                                          color: Colors.white
                                                              .withValues(alpha: 0.9),
                                                          shape: BoxShape.circle,
                                                          boxShadow: [
                                                            BoxShadow(
                                                              color: Colors.black
                                                                  .withValues(alpha: 0.1),
                                                              blurRadius: 4,
                                                              offset: const Offset(
                                                                  0, 2),
                                                            ),
                                                          ],
                                                        ),
                                                        child: Icon(
                                                          esFav
                                                              ? Icons.favorite
                                                              : Icons.favorite_border,
                                                          color: esFav
                                                              ? Colors.red
                                                              : Colors.grey.shade600,
                                                          size: 22,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  // 🔥 OVERLAY CON NOMBRE
                                                  Positioned(
                                                    bottom: 0,
                                                    left: 0,
                                                    right: 0,
                                                    child: Container(
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                          horizontal: 8,
                                                          vertical: 4),
                                                      decoration: BoxDecoration(
                                                        gradient: LinearGradient(
                                                          begin: Alignment.topCenter,
                                                          end: Alignment.bottomCenter,
                                                          colors: [
                                                            Colors.transparent,
                                                            Colors.black.withValues(
                                                                alpha: 0.6),
                                                          ],
                                                        ),
                                                      ),
                                                      child: Text(
                                                        producto.nombre,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontWeight:
                                                              FontWeight.bold,
                                                          fontSize: 12,
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),

                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
          ],
        ),
      ),
    );
  }

   String _traducirCategoria(String categoria, AppLocalizations l10n) {
    switch (categoria) {
      case 'Servicios': return l10n.catServicios;
      case 'Electrónicos': return l10n.catElectronicos;
      case 'Deportes': return l10n.catDeportes;
      case 'Hogar': return l10n.catHogar;
      case 'Música': return l10n.catMusica;
      case 'Cocina': return l10n.catCocina;
      case 'Películas': return l10n.catPeliculas;
      case 'Fotografía': return l10n.catFotografia;
      case 'Videojuegos': return l10n.catVideojuegos;
      case 'Juegos de Mesa': return l10n.catJuegosDeMesa;
      case 'Juguetes': return l10n.catJuguetes;
      case 'Figuras': return l10n.catFiguras;
      case 'Automóviles': return l10n.catAutomoviles;
      case 'Herramientas': return l10n.catHerramientas;
      case 'Ropa y Calzado': return l10n.catRopaYCalzado;
      default: return categoria;
    }
  }

  Widget _buildCategoryCard(String categoria) {
    final l10n = AppLocalizations.of(context)!;
    final Map<String, IconData> iconos = {
      'Servicios': Icons.handyman_outlined,
      'Electrónicos': Icons.memory,
      'Deportes': Icons.directions_run,
      'Hogar': Icons.home,
      'Automóviles': Icons.directions_car,
      'Herramientas': Icons.handyman,
      'Ropa y Calzado': Icons.checkroom,
      'Música': Icons.music_note,
      'Cocina': Icons.restaurant,
      'Películas': Icons.movie,
      'Fotografía': Icons.camera_alt,
      'Videojuegos': Icons.sports_esports,
      'Juegos de Mesa': Icons.casino,
      'Juguetes': Icons.toys,
      'Figuras': Icons.emoji_people,
    };

    // 🔥 PALETA FLAT (mapeada al orden de categorías)
    final List<Color> coloresAtardecer = [
      const Color(0xFF2563EB), // Servicios
      const Color(0xFF06B6D4), // Electrónicos
      const Color(0xFF22C55E), // Deportes
      const Color(0xFFF97316), // Hogar
      const Color(0xFFEC4899), // Música
      const Color(0xFFEF4444), // Cocina
      const Color(0xFFA855F7), // Películas
      const Color(0xFF6366F1), // Fotografía
      const Color(0xFF14B8A6), // Videojuegos
      const Color(0xFFF59E0B), // Juegos de Mesa
      const Color(0xFFF472B6), // Juguetes
      const Color(0xFF8B5CF6), // Figuras
      const Color(0xFF3B82F6), // Automóviles
      const Color(0xFFF59E0B), // Herramientas
      const Color(0xFFEC4899), // Ropa y Calzado
    ];

    // Obtener el índice de la categoría
    final index = categorias.indexOf(categoria);
    final colorBase = coloresAtardecer[index % coloresAtardecer.length];

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => _CategoriaLoader(
              categoria: categoria,
              bloqueados: _bloqueados,
            ),
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              colorBase,
              colorBase.withValues(alpha: 0.7),
            ],
          ),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: colorBase.withValues(alpha: 0.3),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              iconos[categoria] ?? Icons.category,
              size: 34,
              color: Colors.white,
            ),
            Text(
              _traducirCategoria(categoria, l10n),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 8,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                shadows: [
                  Shadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
  @override
  void dispose() {

    WidgetsBinding.instance.removeObserver(this);
    _timerActividadDiaria?.cancel();
    _timerPrecargaAnuncio?.cancel();



    _versionBusqueda++;

    _suscripcionProductosNoDisponibles?.cancel();
    _scrollController.dispose();
    _busquedaController.dispose();

    super.dispose();
  }
}

// 🔥 Abre al instante; muestra lo guardado en caché y actualiza por detrás
class _CategoriaLoader extends StatefulWidget {
  final String categoria;
  final List<String> bloqueados;

  const _CategoriaLoader({
    required this.categoria,
    required this.bloqueados,
  });

  @override
  State<_CategoriaLoader> createState() => _CategoriaLoaderState();
}

class _CategoriaLoaderState extends State<_CategoriaLoader> {
  List<Producto>? _productos;
  Object? _error;

  @override
  void initState() {
    super.initState();
    // Si ya la abrimos antes, mostrar al instante lo guardado
    final enCache = ProductoService().categoriaEnCache(
      widget.categoria,
      bloqueados: widget.bloqueados,
    );
    if (enCache != null) _productos = enCache;
    _cargar();
  }

  Future<void> _cargar() async {
    try {
      final productos = await ProductoService().getProductosByCategoria(
        widget.categoria,
        bloqueados: widget.bloqueados,
      );
      // Si falló la red (devuelve vacío) y ya hay algo en pantalla, no lo borres
      if (productos.isEmpty && _productos != null) return;
      if (mounted) setState(() => _productos = productos);
    } catch (e) {
      if (mounted && _productos == null) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_productos != null) {
      return ProductosScreen(
        categoria: widget.categoria,
        productos: _productos!,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.categoria),
        backgroundColor: const Color(0xFF087FE8),
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Center(
        child: _error != null
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Error al cargar productos: $_error'),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () {
                      setState(() => _error = null);
                      _cargar();
                    },
                    child: const Text('Reintentar'),
                  ),
                ],
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}

class BottomBevelledClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) {
    final path = Path();
    final height = size.height;
    final width = size.width;

    final horizontal = 30.0;
    final vertical = 3.0;

    path.moveTo(0, 0);
    path.lineTo(width, 0);
    path.lineTo(width, height - vertical);
    path.lineTo(width - horizontal, height);
    path.lineTo(horizontal, height);
    path.lineTo(0, height - vertical);
    path.close();

    return path;
  }

  @override
  bool shouldReclip(CustomClipper<Path> oldClipper) => false;
}