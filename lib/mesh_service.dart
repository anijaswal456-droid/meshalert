import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart' as ap;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' as fbp;
import 'package:geolocator/geolocator.dart' as geo;
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'sos_message.dart';

class PendingConn {
  final String name, token;
  PendingConn(this.name, this.token);
}

class MeshService extends ChangeNotifier {
  static const serviceId = 'com.example.meshalert';
  static const maxHops = 8;
  static const keepHours = 48;
  static const maxFutureMinutes = 5;
  // Only beep for messages newer than this
  static const alarmWindowMinutes = 10;
  final Strategy strategy = Strategy.P2P_CLUSTER;

  final String myName = 'anon-${Random().nextInt(900000) + 100000}';

  final Map<String, String> connected = {};
  final Map<String, String> _pendingNames = {};
  final Map<String, PendingConn> pending = {};
  final List<SosMessage> inbox = [];
  final Set<String> seen = {};
  final ap.AudioPlayer _player = ap.AudioPlayer();
  bool running = false;
  String logText = 'Not started';
  SharedPreferences? _prefs;

  void _log(String s) {
    logText = s;
    notifyListeners();
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getStringList('inbox') ?? [];
    final cutoff = DateTime.now()
        .subtract(const Duration(hours: keepHours))
        .millisecondsSinceEpoch;
    for (final s in raw) {
      try {
        final m = SosMessage.fromJson(jsonDecode(s));
        if (m.time >= cutoff) {
          inbox.add(m);
          seen.add(m.id);
        }
      } catch (_) {}
    }
    _save();
    notifyListeners();
  }

  void _save() {
    _prefs?.setStringList(
        'inbox', inbox.map((m) => jsonEncode(m.toJson())).toList());
  }

  Future<bool> _permissions() async {
    final r = await [
      Permission.location,
      Permission.bluetoothScan,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.nearbyWifiDevices,
    ].request();
    return r[Permission.location]?.isGranted ?? false;
  }

  // Asks the user to turn on Location and Bluetooth
  Future<void> _ensureRadios() async {
    try {
      if (!await geo.Geolocator.isLocationServiceEnabled()) {
        await geo.Geolocator.openLocationSettings();
      }
    } catch (_) {}
    try {
      if (await fbp.FlutterBluePlus.isSupported) {
        if (fbp.FlutterBluePlus.adapterStateNow !=
            fbp.BluetoothAdapterState.on) {
          await fbp.FlutterBluePlus.turnOn();
        }
      }
    } catch (_) {}
  }

  // Called once when the app opens
  Future<void> prepare() async {
    _log('Checking permissions...');
    await _permissions();
    await _ensureRadios();
    _log('Ready. Enter the team key and press Start Mesh.');
  }

  Future<void> start() async {
    if (running) return;
    if (!await _permissions()) {
      _log('Permission denied. Allow location/nearby permissions.');
      return;
    }
    await _ensureRadios();
    try {
      try {
        await Nearby().stopAdvertising();
        await Nearby().stopDiscovery();
        await Nearby().stopAllEndpoints();
      } catch (_) {}

      await Nearby().startAdvertising(
        myName,
        strategy,
        onConnectionInitiated: _onInit,
        onConnectionResult: _onResult,
        onDisconnected: _onDisc,
        serviceId: serviceId,
      );
      await Nearby().startDiscovery(
        myName,
        strategy,
        onEndpointFound: (id, name, sid) async {
          if (myName.compareTo(name) < 0 && !connected.containsKey(id)) {
            try {
              await Nearby().requestConnection(
                myName,
                id,
                onConnectionInitiated: _onInit,
                onConnectionResult: _onResult,
                onDisconnected: _onDisc,
              );
            } catch (e) {
              _log('Request error: $e');
            }
          }
        },
        onEndpointLost: (id) {},
        serviceId: serviceId,
      );
      running = true;
      _log('Mesh ON. Searching for nearby phones...');
    } catch (e) {
      _log('Start error: $e');
    }
  }

  Future<void> stop() async {
    try {
      await Nearby().stopAdvertising();
      await Nearby().stopDiscovery();
      await Nearby().stopAllEndpoints();
    } catch (_) {}
    connected.clear();
    pending.clear();
    running = false;
    _log('Mesh OFF');
  }

  // A phone wants to connect: wait for the user to approve the code
  void _onInit(String id, ConnectionInfo info) {
    _pendingNames[id] = info.endpointName;
    pending[id] = PendingConn(info.endpointName, info.authenticationToken);
    _log('Approve ${info.endpointName}: code ${info.authenticationToken}');
  }

  void approvePending(String id) {
    pending.remove(id);
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: _onPayload,
      onPayloadTransferUpdate: (id, u) {},
    );
    notifyListeners();
  }

  Future<void> rejectPending(String id) async {
    pending.remove(id);
    try {
      await Nearby().rejectConnection(id);
    } catch (_) {}
    notifyListeners();
  }

  void _onResult(String id, Status s) {
    pending.remove(id);
    if (s == Status.CONNECTED) {
      connected[id] = _pendingNames[id] ?? id;
      _log('Connected to ${connected[id]}');
      for (final m in inbox) {
        _sendTo(id, m);
      }
    } else {
      _log('Connection failed: $s');
    }
  }

  void _onDisc(String id) {
    connected.remove(id);
    pending.remove(id);
    _log('Disconnected');
  }

  void _onPayload(String fromId, Payload p) {
    if (p.type != PayloadType.BYTES || p.bytes == null) return;
    try {
      final m = SosMessage.fromBytes(p.bytes!);
      _handle(m, fromId);
    } catch (e) {
      _log('Bad message: $e');
    }
  }

  bool _timeOk(SosMessage m) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final age = now - m.time;
    final tooOld = age > keepHours * 3600 * 1000;
    final tooNew = age < -maxFutureMinutes * 60 * 1000;
    return !tooOld && !tooNew;
  }

  void _handle(SosMessage m, String fromId) {
    if (seen.contains(m.id)) {
      return;
    }
    if (!_timeOk(m)) {
      _log('Rejected message with bad time (old or future)');
      return;
    }
    seen.add(m.id);
    m.status = 'received';
    inbox.insert(0, m);
    if (m.hops < maxHops) {
      final fwd = m.withHops(m.hops + 1);
      for (final id in connected.keys) {
        if (id != fromId) {
          _sendTo(id, fwd);
        }
      }
      if (connected.length > 1) {
        m.status = 'relayed';
      }
    }
    _save();
    _log('SOS received from ${m.sender} (hops ${m.hops})');
    final age = DateTime.now().millisecondsSinceEpoch - m.time;
    if (age < alarmWindowMinutes * 60 * 1000) {
      _alert();
    }
  }

  // Beep + vibrate for about 6 seconds
  Future<void> _alert() async {
    try {
      HapticFeedback.heavyImpact();
      await _player.stop();
      await _player.play(
        ap.BytesSource(_beepWav(), mimeType: 'audio/wav'),
        volume: 1.0,
      );
    } catch (e) {
      _log('Alarm error: $e');
    }
  }

  // Makes a 6-second "beep-beep" sound in code (no sound file needed)
  Uint8List _beepWav() {
    const rate = 22050;
    const seconds = 6;
    const samples = rate * seconds;
    final data = ByteData(44 + samples * 2);
    void str(int off, String s) {
      for (var i = 0; i < s.length; i++) {
        data.setUint8(off + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    data.setUint32(4, 36 + samples * 2, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    data.setUint32(16, 16, Endian.little);
    data.setUint16(20, 1, Endian.little);
    data.setUint16(22, 1, Endian.little);
    data.setUint32(24, rate, Endian.little);
    data.setUint32(28, rate * 2, Endian.little);
    data.setUint16(32, 2, Endian.little);
    data.setUint16(34, 16, Endian.little);
    str(36, 'data');
    data.setUint32(40, samples * 2, Endian.little);
    for (var i = 0; i < samples; i++) {
      final t = i / rate;
      final on = ((t * 4).floor() % 2) == 0;
      final v = on ? (sin(2 * pi * 880 * t) * 0.9 * 32767).round() : 0;
      data.setInt16(44 + i * 2, v, Endian.little);
    }
    return data.buffer.asUint8List();
  }

  Future<void> testAlarm() => _alert();

  void _sendTo(String id, SosMessage m) {
    try {
      Nearby().sendBytesPayload(id, m.toBytes());
    } catch (e) {
      _log('Send error: $e');
    }
  }

  void sendSos(String type, String text, {double? lat, double? lng}) {
    final m = SosMessage(
      id: const Uuid().v4(),
      type: type,
      text: text.isEmpty ? '(no text)' : text,
      sender: myName,
      time: DateTime.now().millisecondsSinceEpoch,
      hops: 0,
      lat: lat,
      lng: lng,
      status: 'sent',
    );
    seen.add(m.id);
    inbox.insert(0, m);
    for (final id in connected.keys) {
      _sendTo(id, m);
    }
    _save();
    _log('SOS sent to ${connected.length} nearby phone(s)');
  }
}