import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'mesh_service.dart';
import 'crypto_service.dart';
import 'map_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MeshAlertApp());
}

class MeshAlertApp extends StatelessWidget {
  const MeshAlertApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'MeshAlert',
        theme: ThemeData(colorSchemeSeed: Colors.red, useMaterial3: true),
        home: const HomePage(),
      );
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final mesh = MeshService();
  final textCtrl = TextEditingController();
  final keyCtrl = TextEditingController();
  String type = 'medical';
  bool shareLocation = false;
  static const types = [
    'medical', 'fire', 'flood', 'accident', 'violence', 'lost person', 'other'
  ];

  @override
  void initState() {
    super.initState();
    mesh.addListener(() {
      if (mounted) setState(() {});
    });
    mesh.init().then((_) => mesh.prepare());
  }

  @override
  void dispose() {
    mesh.stop();
    textCtrl.dispose();
    keyCtrl.dispose();
    super.dispose();
  }

  Future<Position?> _pos() async {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) {
      return null;
    }
    try {
      return await Geolocator.getCurrentPosition(
          timeLimit: const Duration(seconds: 8));
    } catch (_) {
      return null;
    }
  }

  Future<void> _sos() async {
    if (!mesh.running) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Start the mesh first')));
      return;
    }
    Position? pos;
    if (shareLocation) pos = await _pos();
    final n = mesh.connected.length;
    mesh.sendSos(type, textCtrl.text.trim(),
        lat: pos?.latitude, lng: pos?.longitude);
    textCtrl.clear();
    if (!mounted) return;
    Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) =>
                AlertDetailPage(msg: mesh.inbox.first, sentTo: n)));
  }

  Future<void> _call() async {
    await launchUrl(Uri.parse('tel:112'));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MeshAlert'),
        actions: [
          IconButton(
            icon: const Icon(Icons.map),
            tooltip: 'Alert map',
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => MapPage(mesh: mesh))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            color: Colors.amber.shade100,
            child: const Text(
              'For life-threatening emergencies, call 112 or your local '
              'emergency number. MeshAlert is a backup; delivery is not guaranteed.',
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _call,
            icon: const Icon(Icons.call),
            label: const Text('Call emergency services (112)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: keyCtrl,
            obscureText: true,
            decoration: const InputDecoration(
                labelText: 'Team key (same on all phones, min 8 characters)'),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () {
              if (mesh.running) {
                mesh.stop();
                return;
              }
              if (keyCtrl.text.trim().length < 8) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                    content:
                        Text('Enter a team key of at least 8 characters')));
                return;
              }
              CryptoService.setPassphrase(keyCtrl.text.trim());
              mesh.start();
            },
            child: Text(mesh.running ? 'Stop Mesh' : 'Start Mesh'),
          ),
          Text('ID: ${mesh.myName} | Nearby: ${mesh.connected.length}'),
          Text(mesh.logText, style: const TextStyle(color: Colors.grey)),
          TextButton.icon(
            onPressed: mesh.testAlarm,
            icon: const Icon(Icons.volume_up),
            label: const Text('Test alarm sound'),
          ),
          ...mesh.pending.entries.map((e) => Card(
                color: Colors.amber.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${e.value.name} wants to join',
                          style:
                              const TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 4),
                      Text('Code: ${e.value.token}',
                          style: const TextStyle(
                              fontSize: 28, fontWeight: FontWeight.bold)),
                      const Text(
                          'Tap Match only if the SAME code shows on the other phone.'),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => mesh.rejectPending(e.key),
                            child: const Text('Reject'),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: () => mesh.approvePending(e.key),
                            child: const Text('Match'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              )),
          const Divider(height: 24),
          DropdownButton<String>(
            value: type,
            isExpanded: true,
            items: types
                .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                .toList(),
            onChanged: (v) => setState(() => type = v!),
          ),
          TextField(
            controller: textCtrl,
            maxLength: 140,
            decoration: const InputDecoration(labelText: 'Short message'),
          ),
          SwitchListTile(
            title: const Text('Share my location (optional)'),
            subtitle: const Text(
                'Sends GPS coordinates to nearby phones only if ON.'),
            value: shareLocation,
            onChanged: (v) => setState(() => shareLocation = v),
          ),
          Center(
            child: SizedBox(
              width: 160,
              height: 160,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red,
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                ),
                onPressed: _sos,
                child: const Text('SOS',
                    style:
                        TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
          const Divider(height: 24),
          const Text('Inbox',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          if (mesh.inbox.isEmpty) const Text('No messages yet.'),
          ...mesh.inbox.map((m) => Card(
                child: ListTile(
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => AlertDetailPage(msg: m))),
                  leading: Icon(
                    m.status == 'sent' ? Icons.send : Icons.warning,
                    color: Colors.red,
                  ),
                  title: Text('${m.type.toUpperCase()}: ${m.text}'),
                  subtitle: Text(
                    '${m.status} | hops ${m.hops} | from ${m.sender}'
                    '${m.lat != null && m.lng != null ? '\n📍 ${m.lat!.toStringAsFixed(5)}, ${m.lng!.toStringAsFixed(5)}' : ''}',
                  ),
                ),
              )),
        ],
      ),
    );
  }
}