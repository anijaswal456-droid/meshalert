import 'dart:convert';
import 'dart:typed_data';

import 'crypto_service.dart';

class SosMessage {
  final String id, type, text, sender;
  final int time, hops;
  final double? lat, lng;
  String status; // sent, received, relayed

  SosMessage({
    required this.id,
    required this.type,
    required this.text,
    required this.sender,
    required this.time,
    required this.hops,
    this.lat,
    this.lng,
    this.status = 'received',
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'text': text,
        'sender': sender,
        'time': time,
        'hops': hops,
        'lat': lat,
        'lng': lng,
        'status': status,
      };

  factory SosMessage.fromJson(Map<String, dynamic> j) => SosMessage(
        id: j['id'],
        type: j['type'],
        text: j['text'],
        sender: j['sender'],
        time: j['time'],
        hops: j['hops'],
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        status: j['status'] ?? 'received',
      );

  SosMessage withHops(int h) => SosMessage(
        id: id, type: type, text: text, sender: sender,
        time: time, hops: h, lat: lat, lng: lng, status: status,
      );

  Uint8List toBytes() => CryptoService.encrypt(
      Uint8List.fromList(utf8.encode(jsonEncode(toJson()))));

  static SosMessage fromBytes(Uint8List b) {
    final plain = CryptoService.decrypt(b);
    if (plain == null) throw Exception('wrong key or tampered');
    return SosMessage.fromJson(jsonDecode(utf8.decode(plain)));
  }
}