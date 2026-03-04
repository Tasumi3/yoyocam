import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

List<CameraDescription> cameras = [];

const String serverIp = '192.168.29.134';
const String serverUrl = 'http://$serverIp:8000';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  cameras = await availableCameras();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AI Vision',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        colorScheme: ColorScheme.dark(
          primary: const Color(0xFF00E5FF),
          surface: const Color(0xFF0A0E1A),
        ),
        scaffoldBackgroundColor: const Color(0xFF0A0E1A),
      ),
      home: const HomeShell(),
    );
  }
}

// ─── Navigation Shell ─────────────────────────────────────────────────────────
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _selectedIndex = 0;

  static const List<Widget> _pages = [
    RiskDashboardPage(),
    ObjectDetectionPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_selectedIndex],
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0D1220),
          border: Border(top: BorderSide(color: Colors.white12, width: 1)),
          boxShadow: [BoxShadow(color: Colors.black45, blurRadius: 12)],
        ),
        child: BottomNavigationBar(
          currentIndex: _selectedIndex,
          onTap: (i) => setState(() => _selectedIndex = i),
          backgroundColor: Colors.transparent,
          selectedItemColor: const Color(0xFF00E5FF),
          unselectedItemColor: Colors.white38,
          elevation: 0,
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.directions_car_rounded),
              label: 'Risk Dashboard',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.center_focus_strong_rounded),
              label: 'Object Detect',
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Page 1: Vehicle Risk Dashboard ──────────────────────────────────────────
class RiskDashboardPage extends StatefulWidget {
  const RiskDashboardPage({super.key});

  @override
  State<RiskDashboardPage> createState() => _RiskDashboardPageState();
}

class _RiskDashboardPageState extends State<RiskDashboardPage> {
  CameraController? _controller;
  bool _isProcessing = false;
  String _riskLevel = 'Connecting...';
  double _proximity = 0.0;
  double _speed = 0.0;
  int _vehicles = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    await Permission.camera.request();
    if (cameras.isEmpty) return;
    _controller = CameraController(
      cameras.first,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    await _controller!.initialize();
    if (!mounted) return;
    setState(() {});
    _timer = Timer.periodic(
      const Duration(milliseconds: 600),
      (_) => _sendFrame(),
    );
  }

  Future<void> _sendFrame() async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _isProcessing)
      return;
    try {
      _isProcessing = true;
      final file = await _controller!.takePicture();
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$serverUrl/process_frame'),
      )..files.add(await http.MultipartFile.fromPath('file', file.path));
      final res = await http.Response.fromStream(
        await req.send(),
      ).timeout(const Duration(seconds: 3));
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        setState(() {
          _riskLevel = data['risk_level'];
          _proximity = (data['proximity'] as num).toDouble();
          _speed = (data['speed'] as num).toDouble();
          _vehicles = data['vehicles_detected'];
        });
      }
    } catch (e) {
      if (mounted) setState(() => _riskLevel = 'Server Error');
    } finally {
      _isProcessing = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Color get _riskColor {
    if (_riskLevel == 'Danger') return const Color(0xFFFF3D3D);
    if (_riskLevel == 'Caution') return const Color(0xFFFFAA00);
    if (_riskLevel == 'Safe') return const Color(0xFF00E676);
    return Colors.white38;
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _controller != null && _controller!.value.isInitialized;
    return Stack(
      children: [
        // Camera or loading
        isReady
            ? Positioned.fill(child: CameraPreview(_controller!))
            : const Center(child: CircularProgressIndicator()),
        // Dark gradient overlay at bottom
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            height: 300,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Color(0xDD0A0E1A), Colors.transparent],
              ),
            ),
          ),
        ),
        // Risk level badge at top
        Positioned(
          top: 48,
          left: 20,
          right: 20,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
            decoration: BoxDecoration(
              color: _riskColor.withOpacity(0.15),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: _riskColor, width: 2),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.warning_amber_rounded, color: _riskColor, size: 22),
                const SizedBox(width: 8),
                Text(
                  'Risk: $_riskLevel',
                  style: TextStyle(
                    color: _riskColor,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
        // Stats panel at bottom
        Positioned(
          left: 20,
          right: 20,
          bottom: 80,
          child: Row(
            children: [
              _StatCard(
                icon: Icons.directions_car,
                label: 'Vehicles',
                value: '$_vehicles',
              ),
              const SizedBox(width: 12),
              _StatCard(
                icon: Icons.speed,
                label: 'Speed',
                value: '${_speed.toStringAsFixed(1)}',
              ),
              const SizedBox(width: 12),
              _StatCard(
                icon: Icons.social_distance,
                label: 'Proximity',
                value: _proximity < 0 ? '∞' : _proximity.toStringAsFixed(0),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          children: [
            Icon(icon, color: const Color(0xFF00E5FF), size: 24),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Page 2: Object Detection ─────────────────────────────────────────────────
class ObjectDetectionPage extends StatefulWidget {
  const ObjectDetectionPage({super.key});

  @override
  State<ObjectDetectionPage> createState() => _ObjectDetectionPageState();
}

class _ObjectDetectionPageState extends State<ObjectDetectionPage> {
  CameraController? _controller;
  bool _isProcessing = false;
  List<Map<String, dynamic>> _detections = [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _initCamera();
  }

  Future<void> _initCamera() async {
    await Permission.camera.request();
    if (cameras.isEmpty) return;
    _controller = CameraController(
      cameras.first,
      ResolutionPreset.medium,
      enableAudio: false,
    );
    await _controller!.initialize();
    if (!mounted) return;
    setState(() {});
    _timer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => _sendFrame(),
    );
  }

  Future<void> _sendFrame() async {
    if (_controller == null ||
        !_controller!.value.isInitialized ||
        _isProcessing)
      return;
    try {
      _isProcessing = true;
      final file = await _controller!.takePicture();
      final req = http.MultipartRequest(
        'POST',
        Uri.parse('$serverUrl/detect_objects'),
      )..files.add(await http.MultipartFile.fromPath('file', file.path));
      final res = await http.Response.fromStream(
        await req.send(),
      ).timeout(const Duration(seconds: 3));
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        setState(
          () =>
              _detections = List<Map<String, dynamic>>.from(data['detections']),
        );
      }
    } catch (e) {
      // Silently handle errors and keep showing last results
    } finally {
      _isProcessing = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Color _colorForIndex(int i) {
    const colors = [
      Color(0xFF00E5FF),
      Color(0xFF76FF03),
      Color(0xFFFF6D00),
      Color(0xFFE040FB),
      Color(0xFFFFEA00),
      Color(0xFF69F0AE),
    ];
    return colors[i % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final isReady = _controller != null && _controller!.value.isInitialized;
    return Stack(
      children: [
        isReady
            ? Positioned.fill(child: CameraPreview(_controller!))
            : const Center(child: CircularProgressIndicator()),
        // Top label
        Positioned(
          top: 48,
          left: 20,
          right: 20,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 20),
            decoration: BoxDecoration(
              color: const Color(0xAA0A0E1A),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: const Color(0xFF00E5FF), width: 1.5),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.center_focus_strong,
                  color: Color(0xFF00E5FF),
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  _detections.isEmpty
                      ? 'Scanning...'
                      : '${_detections.length} object(s) found',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
        // Bottom gradient
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: Container(
            height: _detections.isEmpty ? 80 : 260,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: [Color(0xEE0A0E1A), Colors.transparent],
              ),
            ),
          ),
        ),
        // Detection list
        if (_detections.isNotEmpty)
          Positioned(
            left: 16,
            right: 16,
            bottom: 80,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(
                _detections.length > 5 ? 5 : _detections.length,
                (i) {
                  final d = _detections[i];
                  final color = _colorForIndex(i);
                  final conf = (d['confidence'] as num).toDouble();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: color.withOpacity(0.5)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.circle, size: 10, color: color),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            d['label'].toString().toUpperCase(),
                            style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              letterSpacing: 1,
                            ),
                          ),
                        ),
                        // Confidence bar
                        SizedBox(
                          width: 80,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${conf.toStringAsFixed(1)}%',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 3),
                              LinearProgressIndicator(
                                value: conf / 100,
                                backgroundColor: Colors.white12,
                                color: color,
                                minHeight: 4,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
