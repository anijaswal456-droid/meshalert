import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'mesh_service.dart';
import 'sos_message.dart';

const _tileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
const _appId = 'com.example.meshalert';

Future<Position?> _myPosition() async {
  try {
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) {
      p = await Geolocator.requestPermission();
    }
    if (p == LocationPermission.denied ||
        p == LocationPermission.deniedForever) {
      return null;
    }
    return await Geolocator.getCurrentPosition(
        timeLimit: const Duration(seconds: 8));
  } catch (_) {
    return null;
  }
}

String _compass(double bearing) {
  const d = ['N', 'NE', 'E', 'SE', 'S', 'SW', 'W', 'NW'];
  final b = (bearing + 360) % 360;
  return d[((b + 22.5) ~/ 45) % 8];
}

String _dist(double m) =>
    m < 1000 ? '${m.round()} m' : '${(m / 1000).toStringAsFixed(1)} km';

Future<void> _openInMaps(double lat, double lng) async {
  try {
    final ok = await launchUrl(Uri.parse('geo:$lat,$lng?q=$lat,$lng'),
        mode: LaunchMode.externalApplication);
    if (ok) {
      return;
    }
  } catch (_) {}
  try {
    await launchUrl(
        Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=$lat,$lng'),
        mode: LaunchMode.externalApplication);
  } catch (_) {}
}

// ---------- Map of all alerts ----------
class MapPage extends StatefulWidget {
  final MeshService mesh;
  const MapPage({super.key, required this.mesh});
  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  Position? me;

  @override
  void initState() {
    super.initState();
    widget.mesh.addListener(_refresh);
    _myPosition().then((p) {
      if (mounted) setState(() => me = p);
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.mesh.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alerts = widget.mesh.inbox
        .where((m) => m.lat != null && m.lng != null)
        .toList();
    final LatLng center = alerts.isNotEmpty
        ? LatLng(alerts.first.lat!, alerts.first.lng!)
        : (me != null
            ? LatLng(me!.latitude, me!.longitude)
            : const LatLng(20.5937, 78.9629));
    final zoom = (alerts.isNotEmpty || me != null) ? 15.0 : 4.0;

    return Scaffold(
      appBar: AppBar(title: const Text('Alert map')),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: FlutterMap(
              key: ValueKey('${alerts.length}-${me != null}'),
              options: MapOptions(initialCenter: center, initialZoom: zoom),
              children: [
                TileLayer(
                    urlTemplate: _tileUrl, userAgentPackageName: _appId),
                MarkerLayer(markers: [
                  ...alerts.map((m) => Marker(
                        point: LatLng(m.lat!, m.lng!),
                        width: 44,
                        height: 44,
                        child: GestureDetector(
                          onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => AlertDetailPage(msg: m))),
                          child: const Icon(Icons.location_on,
                              color: Colors.red, size: 44),
                        ),
                      )),
                  if (me != null)
                    Marker(
                      point: LatLng(me!.latitude, me!.longitude),
                      width: 30,
                      height: 30,
                      child: const Icon(Icons.my_location,
                          color: Colors.blue, size: 30),
                    ),
                ]),
              ],
            ),
          ),
          Container(
            width: double.infinity,
            color: Colors.amber.shade100,
            padding: const EdgeInsets.all(6),
            child: const Text(
              'Map pictures need internet. Pins, distance and direction work without it. Red = alert, blue = you.',
              style: TextStyle(fontSize: 12),
            ),
          ),
          Expanded(
            flex: 2,
            child: alerts.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                          'No alerts with a location yet. The sender must turn on "Share my location" before pressing SOS.'),
                    ),
                  )
                : ListView(
                    children: alerts.map((m) {
                      String sub = 'from ${m.sender}';
                      if (me != null) {
                        final d = Geolocator.distanceBetween(
                            me!.latitude, me!.longitude, m.lat!, m.lng!);
                        final b = Geolocator.bearingBetween(
                            me!.latitude, me!.longitude, m.lat!, m.lng!);
                        sub += ' | ${_dist(d)} ${_compass(b)}';
                      }
                      return ListTile(
                        leading:
                            const Icon(Icons.location_on, color: Colors.red),
                        title: Text('${m.type.toUpperCase()}: ${m.text}'),
                        subtitle: Text(sub),
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => AlertDetailPage(msg: m))),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ),
    );
  }
}

// ---------- Details of one alert (opens after pressing SOS) ----------
class AlertDetailPage extends StatefulWidget {
  final SosMessage msg;
  final int? sentTo;
  const AlertDetailPage({super.key, required this.msg, this.sentTo});
  @override
  State<AlertDetailPage> createState() => _AlertDetailPageState();
}

class _AlertDetailPageState extends State<AlertDetailPage> {
  Position? me;

  @override
  void initState() {
    super.initState();
    _myPosition().then((p) {
      if (mounted) setState(() => me = p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.msg;
    final has = m.lat != null && m.lng != null;
    String? howFar;
    if (has && me != null) {
      final d = Geolocator.distanceBetween(
          me!.latitude, me!.longitude, m.lat!, m.lng!);
      final b = Geolocator.bearingBetween(
          me!.latitude, me!.longitude, m.lat!, m.lng!);
      howFar = '${_dist(d)} to the ${_compass(b)} of you';
    }
    final time = DateTime.fromMillisecondsSinceEpoch(m.time)
        .toString()
        .substring(0, 19);

    return Scaffold(
      appBar: AppBar(title: const Text('SOS details')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.type.toUpperCase(),
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(m.text, style: const TextStyle(fontSize: 18)),
                const SizedBox(height: 8),
                Text('From: ${m.sender} (anonymous ID)'),
                Text('Time: $time'),
                Text('Status: ${m.status} | hops ${m.hops}'),
                if (widget.sentTo != null)
                  Text(widget.sentTo == 0
                      ? 'No phone nearby yet. It will be delivered when a phone connects.'
                      : 'Sent to ${widget.sentTo} nearby phone(s).'),
                if (has) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                      'Location: ${m.lat!.toStringAsFixed(5)}, ${m.lng!.toStringAsFixed(5)}'),
                  if (howFar != null) Text(howFar),
                ],
              ],
            ),
          ),
          if (has) ...[
            Expanded(
              child: FlutterMap(
                options: MapOptions(
                    initialCenter: LatLng(m.lat!, m.lng!), initialZoom: 16),
                children: [
                  TileLayer(
                      urlTemplate: _tileUrl, userAgentPackageName: _appId),
                  MarkerLayer(markers: [
                    Marker(
                      point: LatLng(m.lat!, m.lng!),
                      width: 50,
                      height: 50,
                      child: const Icon(Icons.location_on,
                          color: Colors.red, size: 50),
                    ),
                    if (me != null)
                      Marker(
                        point: LatLng(me!.latitude, me!.longitude),
                        width: 30,
                        height: 30,
                        child: const Icon(Icons.my_location,
                            color: Colors.blue, size: 30),
                      ),
                  ]),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _openInMaps(m.lat!, m.lng!),
                      icon: const Icon(Icons.map),
                      label: const Text('Open in Maps'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                          ClipboardData(text: '${m.lat}, ${m.lng}'));
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Coordinates copied')));
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copy'),
                  ),
                ],
              ),
            ),
          ] else
            const Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No location was shared with this message. Turn on "Share my location" and send again.',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}