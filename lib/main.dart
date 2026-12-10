import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:vibration/vibration.dart';
import 'models/paradero.dart';
import 'services/db_service.dart';
import 'services/api_service.dart';

void main() {
  runApp(const DespiertaApp());
}

class DespiertaApp extends StatelessWidget {
  const DespiertaApp({super.key});

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFF8E1B3A);
    return MaterialApp(
      title: 'Despierta',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: primaryColor,
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F7FB),
        appBarTheme: const AppBarTheme(
          centerTitle: true,
          elevation: 0,
          scrolledUnderElevation: 0,
          backgroundColor: Colors.transparent,
          titleTextStyle: TextStyle(
            color: Color(0xFF1A1C24),
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: Colors.grey.shade200),
          ),
        ),
      ),
      home: const MainNavigation(),
    );
  }
}

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

class _MainNavigationState extends State<MainNavigation> {
  int _selectedIndex = 0;
  Paradero? _paraderoActivo;

  void _seleccionarParadero(Paradero p) {
    setState(() {
      _paraderoActivo = p;
      _selectedIndex = 0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      RadarScreen(
        paraderoActivo: _paraderoActivo,
        onIrAParaderos: () => setState(() => _selectedIndex = 1),
      ),
      ParaderosListScreen(onSelectParadero: _seleccionarParadero),
      const AjustesDemoScreen(),
    ];

    return Scaffold(
      body: screens[_selectedIndex],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 16,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: NavigationBar(
          backgroundColor: Colors.white,
          elevation: 0,
          selectedIndex: _selectedIndex,
          onDestinationSelected: (i) => setState(() => _selectedIndex = i),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.radar_outlined),
              selectedIcon: Icon(Icons.radar),
              label: 'Viaje Activo',
            ),
            NavigationDestination(
              icon: Icon(Icons.place_outlined),
              selectedIcon: Icon(Icons.place),
              label: 'Mis Paraderos',
            ),
            NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune),
              label: 'Prueba y Guía',
            ),
          ],
        ),
      ),
    );
  }
}

class RadarScreen extends StatefulWidget {
  final Paradero? paraderoActivo;
  final VoidCallback onIrAParaderos;

  const RadarScreen({
    super.key,
    this.paraderoActivo,
    required this.onIrAParaderos,
  });

  @override
  State<RadarScreen> createState() => _RadarScreenState();
}

class _RadarScreenState extends State<RadarScreen> {
  static const double _umbralAlarmaMetros = 100.0;

  bool _monitoreando = false;
  bool _alarmaSonando = false;
  double? _distanciaActual;
  String _estadoGps = 'Listo para iniciar';
  StreamSubscription<Position>? _positionStream;
  Timer? _alarmaTimer;
  Timer? _vibracionTimer;
  final AudioPlayer _player = AudioPlayer();

  @override
  void dispose() {
    _cancelarRecursos();
    _player.dispose();
    super.dispose();
  }

  void _cancelarRecursos() {
    _positionStream?.cancel();
    _positionStream = null;
    _alarmaTimer?.cancel();
    _alarmaTimer = null;
    _vibracionTimer?.cancel();
    _vibracionTimer = null;
    _player.stop();
    Vibration.cancel();
  }

  Future<void> _vibrarFuerte() async {
    await HapticFeedback.heavyImpact();
    try {
      final tieneVibrador = await Vibration.hasVibrator();
      if (tieneVibrador == true) {
        await Vibration.vibrate(duration: 700, amplitude: 255);
      }
    } catch (_) {
      await HapticFeedback.vibrate();
    }
  }

  Future<void> _sonarAlerta() async {
    SystemSound.play(SystemSoundType.alert);
    try {
      await _player.setVolume(1.0);
      await _player.play(
        UrlSource(
          'https://actions.google.com/sounds/v1/alarms/alarm_clock.ogg',
        ),
      );
    } catch (_) {}
  }

  Future<void> _iniciarMonitoreo() async {
    final destino = widget.paraderoActivo;
    if (destino == null) {
      setState(() => _estadoGps = 'Elige un paradero primero');
      return;
    }

    setState(() => _estadoGps = 'Verificando GPS...');

    final gpsActivo = await Geolocator.isLocationServiceEnabled();
    if (!mounted) return;
    if (!gpsActivo) {
      setState(() => _estadoGps = 'Activa la ubicación del celular');
      await Geolocator.openLocationSettings();
      return;
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (!mounted) return;
    }

    if (permission == LocationPermission.denied) {
      setState(() => _estadoGps = 'Permiso de ubicación denegado');
      return;
    }

    if (permission == LocationPermission.deniedForever) {
      setState(() => _estadoGps = 'Activa el permiso en Ajustes');
      await Geolocator.openAppSettings();
      return;
    }

    _cancelarRecursos();

    try {
      final posInicial = await Geolocator.getCurrentPosition();
      if (!mounted) return;

      final distInicial = Geolocator.distanceBetween(
        posInicial.latitude,
        posInicial.longitude,
        destino.latitud,
        destino.longitud,
      );

      setState(() {
        _monitoreando = true;
        _alarmaSonando = false;
        _distanciaActual = distInicial;
        _estadoGps = 'Monitoreando ruta • Aviso < 100 m';
      });

      if (distInicial < _umbralAlarmaMetros) {
        _dispararAlarma();
        return;
      }

      _positionStream = Geolocator.getPositionStream().listen(
        (Position pos) {
          if (!mounted) return;
          final dist = Geolocator.distanceBetween(
            pos.latitude,
            pos.longitude,
            destino.latitud,
            destino.longitud,
          );
          setState(() => _distanciaActual = dist);

          if (dist < _umbralAlarmaMetros && !_alarmaSonando) {
            _dispararAlarma();
          }
        },
        onError: (_) {
          if (!mounted) return;
          _cancelarRecursos();
          setState(() {
            _monitoreando = false;
            _estadoGps = 'Error al leer el GPS';
          });
        },
      );
    } catch (_) {
      if (!mounted) return;
      _cancelarRecursos();
      setState(() {
        _monitoreando = false;
        _estadoGps = 'No se pudo iniciar el GPS';
      });
    }
  }

  void _dispararAlarma() {
    _alarmaTimer?.cancel();
    _vibracionTimer?.cancel();
    setState(() => _alarmaSonando = true);

    _sonarAlerta();
    _vibrarFuerte();

    _alarmaTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_alarmaSonando) {
        _sonarAlerta();
      }
    });

    _vibracionTimer = Timer.periodic(const Duration(milliseconds: 1100), (_) {
      if (_alarmaSonando) {
        _vibrarFuerte();
      }
    });
  }

  void _detenerTodo() {
    _cancelarRecursos();
    if (mounted) {
      setState(() {
        _monitoreando = false;
        _alarmaSonando = false;
        _estadoGps = 'Viaje detenido';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.paraderoActivo;
    final primary = Theme.of(context).colorScheme.primary;

    final Color radarColor = _alarmaSonando
        ? const Color(0xFFD92D20)
        : (_monitoreando ? const Color(0xFF12B76A) : primary);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.notifications_active_rounded, color: primary, size: 24),
            const SizedBox(width: 8),
            const Text('Despierta'),
          ],
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: p == null
              ? _buildEmptyState(context)
              : Column(
                  children: [
                    // Tarjeta de destino estilizada
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            primary,
                            const Color(0xFFB8294F),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(24),
                        boxShadow: [
                          BoxShadow(
                            color: primary.withValues(alpha: 0.25),
                            blurRadius: 18,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: const Icon(
                              Icons.flag_rounded,
                              color: Colors.white,
                              size: 28,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'DESTINO ACTIVO',
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.1,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  p.nombre,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 20,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${p.referencia} • Alerta < 100 m',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: widget.onIrAParaderos,
                            icon: const Icon(Icons.swap_horiz_rounded, color: Colors.white),
                            tooltip: 'Cambiar paradero',
                          ),
                        ],
                      ),
                    ),

                    const Spacer(),

                    // Radar visual con anillos concéntricos
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: 245,
                          height: 245,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: radarColor.withValues(alpha: 0.06),
                          ),
                        ),
                        Container(
                          width: 208,
                          height: 208,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: radarColor.withValues(alpha: 0.12),
                          ),
                        ),
                        Container(
                          width: 172,
                          height: 172,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _alarmaSonando ? radarColor : Colors.white,
                            border: Border.all(
                              color: radarColor.withValues(alpha: 0.4),
                              width: 3,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: radarColor.withValues(alpha: 0.2),
                                blurRadius: 24,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                _alarmaSonando
                                    ? Icons.notifications_active_rounded
                                    : (_monitoreando
                                        ? Icons.my_location_rounded
                                        : Icons.navigation_rounded),
                                size: 38,
                                color: _alarmaSonando ? Colors.white : radarColor,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _distanciaActual != null
                                    ? '${_distanciaActual!.toInt()} m'
                                    : '-- m',
                                style: TextStyle(
                                  fontSize: 32,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.5,
                                  color: _alarmaSonando
                                      ? Colors.white
                                      : const Color(0xFF1A1C24),
                                ),
                              ),
                              Text(
                                _alarmaSonando ? '¡LLEGASTE!' : 'de distancia',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _alarmaSonando
                                      ? Colors.white70
                                      : Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 22),

                    // Cápsula de estado centrada, simétrica y en una sola línea
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: BoxDecoration(
                          color: _alarmaSonando
                              ? const Color(0xFFFEE4E2)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: _alarmaSonando
                                ? const Color(0xFFFECDCA)
                                : Colors.grey.shade200,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: radarColor,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _alarmaSonando
                                  ? '¡Despierta! Menos de 100 m'
                                  : _estadoGps,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: _alarmaSonando
                                    ? const Color(0xFFB42318)
                                    : const Color(0xFF344054),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const Spacer(),

                    // Botones de acción
                    if (_alarmaSonando)
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFD92D20),
                          minimumSize: const Size(double.infinity, 62),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: _detenerTodo,
                        icon: const Icon(Icons.alarm_off_rounded, size: 28),
                        label: const Text(
                          '¡YA DESPERTÉ! APAGAR ALARMA',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      )
                    else
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor:
                              _monitoreando ? const Color(0xFF344054) : primary,
                          minimumSize: const Size(double.infinity, 58),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: _monitoreando ? _detenerTodo : _iniciarMonitoreo,
                        icon: Icon(
                          _monitoreando
                              ? Icons.stop_circle_outlined
                              : Icons.play_circle_fill_rounded,
                          size: 24,
                        ),
                        label: Text(
                          _monitoreando ? 'Detener Viaje' : 'Iniciar Monitoreo GPS',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ),
                    const SizedBox(height: 10),
                    TextButton.icon(
                      onPressed: _dispararAlarma,
                      icon: const Icon(Icons.science_outlined, size: 18),
                      label: const Text('Simular llegada al paradero (Demo)'),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Center(
      child: Container(
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.directions_bus_filled_rounded,
                size: 56,
                color: primary,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              '¿A dónde vamos hoy?',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: Color(0xFF1A1C24),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Selecciona uno de tus paraderos guardados para activar el radar y dormir tranquilo.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey.shade600,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: widget.onIrAParaderos,
              icon: const Icon(Icons.place_rounded),
              label: const Text(
                'Elegir Paradero',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ParaderosListScreen extends StatefulWidget {
  final Function(Paradero) onSelectParadero;
  const ParaderosListScreen({super.key, required this.onSelectParadero});

  @override
  State<ParaderosListScreen> createState() => _ParaderosListScreenState();
}

class _ParaderosListScreenState extends State<ParaderosListScreen> {
  final DbService _db = DbService();
  var _todos = [];
  var _filtrados = [];
  bool _cargando = true;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    final data = await _db.getParaderos();
    if (!mounted) return;
    setState(() {
      _todos = data;
      _filtrados = data;
      _cargando = false;
    });
  }

  void _filtrar(String query) {
    final q = query.toLowerCase();
    setState(() {
      _filtrados = _todos
          .where(
            (p) =>
                p.nombre.toLowerCase().contains(q) ||
                p.referencia.toLowerCase().contains(q),
          )
          .toList();
    });
  }

  Future<void> _confirmarEliminar(Paradero p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Eliminar paradero'),
        content: Text('¿Seguro que deseas eliminar "${p.nombre}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD92D20)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok == true && p.id != null) {
      await _db.deleteParadero(p.id!);
      if (!mounted) return;
      _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(title: const Text('Mis Paraderos')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ParaderoFormScreen()),
          );
          if (!mounted) return;
          _cargar();
        },
        icon: const Icon(Icons.add_location_alt_rounded),
        label: const Text('Nuevo Paradero', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: TextField(
              onChanged: _filtrar,
              decoration: InputDecoration(
                hintText: 'Buscar paradero (ej. Zamácola, Cercado...)',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: Colors.grey.shade200),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: Colors.grey.shade200),
                ),
              ),
            ),
          ),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _filtrados.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.map_outlined, size: 64, color: Colors.grey.shade400),
                              const SizedBox(height: 12),
                              Text(
                                'No tienes paraderos guardados',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Toca "Nuevo Paradero" para agregar tu primer destino.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.grey.shade500),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 88),
                        itemCount: _filtrados.length,
                        itemBuilder: (_, i) {
                          final Paradero p = _filtrados[i];
                          return Card(
                            margin: const EdgeInsets.only(bottom: 12),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => widget.onSelectParadero(p),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: primary.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(Icons.place_rounded, color: primary, size: 26),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p.nombre,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            p.referencia,
                                            style: TextStyle(
                                              color: Colors.grey.shade600,
                                              fontSize: 13,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 3,
                                            ),
                                            decoration: BoxDecoration(
                                              color: Colors.green.shade50,
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              'Alerta antes de 100 m',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: Colors.green.shade700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(Icons.edit_outlined),
                                      onPressed: () async {
                                        await Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => ParaderoFormScreen(paradero: p),
                                          ),
                                        );
                                        if (!mounted) return;
                                        _cargar();
                                      },
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Color(0xFFD92D20),
                                      ),
                                      onPressed: () => _confirmarEliminar(p),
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
      ),
    );
  }
}

class ParaderoFormScreen extends StatefulWidget {
  final Paradero? paradero;
  const ParaderoFormScreen({super.key, this.paradero});

  @override
  State<ParaderoFormScreen> createState() => _ParaderoFormScreenState();
}

class _ParaderoFormScreenState extends State<ParaderoFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nombreCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _busquedaApiCtrl = TextEditingController();
  final _db = DbService();
  final _api = ApiService();

  double? _lat;
  double? _lon;
  double _radio = 100;
  bool _buscandoApi = false;
  String? _errorApi;
  var _resultadosApi = [];

  @override
  void initState() {
    super.initState();
    final actual = widget.paradero;
    if (actual != null) {
      _nombreCtrl.text = actual.nombre;
      _refCtrl.text = actual.referencia;
      _lat = actual.latitud;
      _lon = actual.longitud;
      _radio = actual.radioMetros;
    }
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _refCtrl.dispose();
    _busquedaApiCtrl.dispose();
    super.dispose();
  }

  Future<void> _consultarApi() async {
    final texto = _busquedaApiCtrl.text.trim();
    if (texto.isEmpty) return;
    setState(() {
      _buscandoApi = true;
      _errorApi = null;
      _resultadosApi = [];
    });
    try {
      final res = await _api.buscarLugarArequipa(texto);
      if (!mounted) return;
      setState(() {
        _resultadosApi = res;
        if (res.isEmpty) {
          _errorApi = 'No se encontraron lugares con ese nombre.';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorApi = 'Sin conexión o error en la búsqueda.');
    } finally {
      if (mounted) {
        setState(() => _buscandoApi = false);
      }
    }
  }

  Future<void> _usarUbicacionActual() async {
    final perm = await Geolocator.requestPermission();
    if (!mounted || perm == LocationPermission.denied) return;
    final pos = await Geolocator.getCurrentPosition();
    if (!mounted) return;
    setState(() {
      _lat = pos.latitude;
      _lon = pos.longitude;
    });
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;
    if (_lat == null || _lon == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selecciona una ubicación usando el buscador o tu GPS actual'),
        ),
      );
      return;
    }

    final nuevo = Paradero(
      id: widget.paradero?.id,
      nombre: _nombreCtrl.text.trim(),
      referencia: _refCtrl.text.trim(),
      latitud: _lat!,
      longitud: _lon!,
      radioMetros: _radio,
    );

    if (widget.paradero == null) {
      await _db.insertParadero(nuevo);
    } else {
      await _db.updateParadero(nuevo);
    }

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  InputDecoration _inputDecoration(String label, IconData icon) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.paradero == null ? 'Nuevo Paradero' : 'Editar Paradero'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Datos del paradero',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _nombreCtrl,
                      decoration: _inputDecoration(
                        'Nombre del destino (ej. Casa)',
                        Icons.label_outline_rounded,
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Ingresa un nombre' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _refCtrl,
                      decoration: _inputDecoration(
                        'Referencia (ej. Óvalo Mariscal Castilla)',
                        Icons.signpost_outlined,
                      ),
                      validator: (v) =>
                          v == null || v.trim().isEmpty ? 'Ingresa una referencia' : null,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Ubicación en el mapa',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _busquedaApiCtrl,
                            decoration: _inputDecoration(
                              'Buscar lugar (ej. Plaza Yanahuara)',
                              Icons.search_rounded,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(54, 54),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          onPressed: _buscandoApi ? null : _consultarApi,
                          child: const Icon(Icons.search_rounded),
                        ),
                      ],
                    ),
                    if (_buscandoApi)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (_errorApi != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          _errorApi!,
                          style: const TextStyle(color: Color(0xFFD92D20)),
                        ),
                      ),
                    ..._resultadosApi.map(
                      (lugar) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.location_on_rounded),
                        title: Text(
                          '${lugar['display_name']}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                        onTap: () => setState(() {
                          _lat = (lugar['lat'] as num).toDouble();
                          _lon = (lugar['lon'] as num).toDouble();
                          _resultadosApi = [];
                        }),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(double.infinity, 48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _usarUbicacionActual,
                      icon: const Icon(Icons.my_location_rounded),
                      label: const Text('Usar mi ubicación GPS actual'),
                    ),
                    if (_lat != null && _lon != null)
                      Container(
                        margin: const EdgeInsets.only(top: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.green.shade50,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.check_circle_rounded, color: Colors.green.shade700, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Coordenadas listas: ${_lat!.toStringAsFixed(4)}, ${_lon!.toStringAsFixed(4)}',
                                style: TextStyle(
                                  color: Colors.green.shade800,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Radio de referencia: ${_radio.toInt()} m',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    Slider(
                      value: _radio,
                      min: 100,
                      max: 1000,
                      divisions: 9,
                      label: '${_radio.toInt()} m',
                      onChanged: (v) => setState(() => _radio = v),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              onPressed: _guardar,
              icon: const Icon(Icons.save_rounded),
              label: const Text(
                'Guardar Paradero',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AjustesDemoScreen extends StatelessWidget {
  const AjustesDemoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final testPlayer = AudioPlayer();
    final primary = Theme.of(context).colorScheme.primary;

    return Scaffold(
      appBar: AppBar(title: const Text('Guía y Prueba')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [primary, const Color(0xFFB8294F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.bedtime_rounded, color: Colors.white, size: 36),
                SizedBox(height: 12),
                Text(
                  'Viaja tranquilo, nosotros te avisamos',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Despierta monitorea tu ruta por GPS y activa sonido y vibración antes de que llegues a tu paradero.',
                  style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _pasoCard(
            numero: '1',
            titulo: 'Guarda tus destinos',
            descripcion: 'Registra tus paraderos habituales usando el buscador o tu ubicación actual.',
            color: primary,
          ),
          _pasoCard(
            numero: '2',
            titulo: 'Activa el monitoreo GPS',
            descripcion: 'Selecciona tu destino al subir al transporte e inicia el radar.',
            color: primary,
          ),
          _pasoCard(
            numero: '3',
            titulo: 'Alerta antes de 100 metros',
            descripcion: 'Al acercarte a menos de 100 m, el teléfono sonará y vibrará continuamente.',
            color: primary,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            onPressed: () async {
              await HapticFeedback.heavyImpact();
              try {
                final tieneVibrador = await Vibration.hasVibrator();
                if (tieneVibrador == true) {
                  await Vibration.vibrate(duration: 800, amplitude: 255);
                }
              } catch (_) {
                await HapticFeedback.vibrate();
              }
              SystemSound.play(SystemSoundType.alert);
              await testPlayer.setVolume(1.0);
              await testPlayer.play(
                UrlSource(
                  'https://actions.google.com/sounds/v1/alarms/alarm_clock.ogg',
                ),
              );
            },
            icon: const Icon(Icons.vibration_rounded),
            label: const Text(
              'Probar vibración y sonido ahora',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pasoCard({
    required String numero,
    required String titulo,
    required String descripcion,
    required Color color,
  }) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.12),
              child: Text(
                numero,
                style: TextStyle(fontWeight: FontWeight.bold, color: color),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    titulo,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    descripcion,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}