Future<String> prepareNewMemoFilePath({required bool preferWav}) async {
  final ext = preferWav ? 'wav' : 'm4a';
  return 'memo_${DateTime.now().millisecondsSinceEpoch}.$ext';
}

Future<void> deleteMemoFileIfExists(String? filePath) async {}
