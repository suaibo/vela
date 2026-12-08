import 'vela_storage_base.dart';

/// Web platform storage factory — strictly avoids `dart:io` and `sqflite`.
VelaStorage createPlatformStorage() => SharedPreferencesVelaStorage();
