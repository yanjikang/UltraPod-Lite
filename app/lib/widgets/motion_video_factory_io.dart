import 'dart:io';
import 'package:video_player/video_player.dart';

VideoPlayerController? createLocalVideoController(String filePath) {
  if (Platform.isLinux) {
    // RK3566 flutter-elinux 默认不内置 video_player_elinux 解码插件，避免抛 MissingPluginException
    return null;
  }
  final file = File(filePath);
  if (!file.existsSync()) return null;
  return VideoPlayerController.file(file);
}
