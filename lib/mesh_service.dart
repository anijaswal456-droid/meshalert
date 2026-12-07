import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'sos_message.dart';

class MeshService extends ChangeNotifier {
  static const serviceId = 'com.example.meshalert';
  static const maxHops = 8;
  static const keepHours = 48;
  // Messages stamped more than this far in the future are rejected
  static const maxFutureMinutes = 5;
  final Strategy strategy = Strategy.P2P_CLUSTER;

  final String myName = 'anon-${Random().nextInt(900000) + 100000}';

  final Map<String, String> connected = {};
  final Map<String, String> _pendingNames = {};
  final List<SosMessage> inbox = [];
  final Set<String> seen = {};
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
      } catch (_) {
        // skip any saved message that cannot be read
      }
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

  Future<void> start() async {
    if (running) return;
    if (!await _permissions()) {
      _log('Permission denied. Allow location/nearby permissions.');
      return;
    }
    try {
      // Clear any old session first (fixes STATUS_ALREADY_ADVERTISING)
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
    running = false;
    _log('Mesh OFF');
  }

  void _onInit(String id, ConnectionInfo info) {
    _pendingNames[id] = info.endpointName;
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: _onPayload,
      onPayloadTransferUpdate: (id, u) {},
    );
  }

  void _onResult(String id, Status s) {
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

  // Returns true if the message time is acceptable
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
    // Anti-replay: reject messages that are too old or from the future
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
  }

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