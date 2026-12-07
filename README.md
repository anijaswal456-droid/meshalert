# MeshAlert

Offline emergency messaging between nearby Android phones.

MeshAlert lets a person send an SOS message without mobile data or internet.
Nearby phones relay the message from phone to phone using Google Nearby
Connections (Bluetooth/Wi-Fi), so it can reach a helper beyond direct range.

> MeshAlert is a backup communication tool. It does NOT replace 112, police,
> ambulance, fire services, or official disaster alerts. For life-threatening
> emergencies, call 112 or your local emergency number.

## Features
- Large red SOS button
- Emergency categories: medical, fire, flood, accident, violence, lost person, other
- Short text message (140 characters)
- Optional GPS location sharing (off by default)
- Phone-to-phone relay with a maximum of 8 hops
- Duplicate-message prevention using a unique message ID
- Messages saved on the phone for 48 hours
- "Call emergency services (112)" button
- Anonymous sender IDs

## How it works
1. Phone A sends an SOS to nearby phones.
2. Phone B saves it and forwards it to its own nearby phones.
3. Phone C receives it through Phone B.
Each message has a unique ID, so a phone never forwards the same alert twice.

## Tech
Flutter (Dart), Google Nearby Connections, shared_preferences, geolocator,
permission_handler, url_launcher.

## Run it
1. Install Flutter and Android Studio.
2. Connect an Android phone with USB debugging on.
3. Run:
   flutter pub get
   flutter run

Real testing needs at least 2 Android phones (3 for the relay demo).
The emulator does not support Nearby Connections.

## Privacy and safety
- Location is shared only if the user switches it on.
- Messages are stored on the phone only.
- Sender IDs are anonymous.
- Mesh delivery is not guaranteed.
- MeshAlert never contacts emergency services automatically.

## Limitations
- Android only.
- Both phones must have the app open with the mesh started.
- Range depends on the phone hardware and walls between phones.

## Limits (honest list)
- Alarm plays only while the app is open (no background service yet)
- Anyone with the team key can send messages
- Range is about 30-100 m (Bluetooth/Wi-Fi) until long-range radio is added
- 3-phone relay not yet tested on real phones
- Saved inbox is not yet encrypted