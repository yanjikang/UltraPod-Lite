import 'dart:typed_data';

/// Web / 无文件系统环境下的皮肤持久化桩实现
Future<void> persistUpskinFile(String skinId, Uint8List zipBytes) async {}

Future<List<Uint8List>> loadPersistedUpskinFiles() async => const [];

Future<void> deletePersistedUpskinFile(String skinId) async {}

Future<Uint8List?> readLocalFileBytes(String path) async => null;
