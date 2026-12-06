import 'dart:async';

/// 统一输入事件枚举（遵循 DESIGN.md 与 AGENTS.md 2.1 输入解耦规范）
enum PodInputAction {
  scrollNext,
  scrollPrev,
  select,
  menu,
  longPressMenu,
  playPause,
  nextTrack,
  prevTrack,
}

/// 统一输入总线：屏蔽虚拟 Click Wheel、鼠标滚轮/键盘、开发板 evdev 硬件差异
class PodInputBus {
  final StreamController<PodInputAction> _controller =
      StreamController<PodInputAction>.broadcast();

  Stream<PodInputAction> get stream => _controller.stream;

  void emit(PodInputAction action) {
    if (!_controller.isClosed) {
      _controller.add(action);
    }
  }

  void dispose() {
    _controller.close();
  }
}
