import Flutter
import Foundation
#if canImport(MusicKit)
import MusicKit
#endif

/// iOS 端 Apple Music (MusicKit) Platform Channel 处理器
/// 负责系统 MusicKit 授权、资料库拉取及 ApplicationMusicPlayer 播放控制与进度同步
final class AppleMusicChannelHandler: NSObject, FlutterStreamHandler {
  static let methodChannelName = "com.ultrapod.ultrapod_lite/apple_music"
  static let eventChannelName = "com.ultrapod.ultrapod_lite/apple_music/events"

  private var methodChannel: FlutterMethodChannel?
  private var eventChannel: FlutterEventChannel?
  private var eventSink: FlutterEventSink?
  private var progressTimer: Timer?

  static func register(with messenger: FlutterBinaryMessenger) -> AppleMusicChannelHandler {
    let handler = AppleMusicChannelHandler()
    let mChannel = FlutterMethodChannel(name: methodChannelName, binaryMessenger: messenger)
    let eChannel = FlutterEventChannel(name: eventChannelName, binaryMessenger: messenger)
    mChannel.setMethodCallHandler(handler.handle(_:result:))
    eChannel.setStreamHandler(handler)
    handler.methodChannel = mChannel
    handler.eventChannel = eChannel
    return handler
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    self.eventSink = events
    startProgressTimer()
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    stopProgressTimer()
    self.eventSink = nil
    return nil
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    #if canImport(MusicKit)
    if #available(iOS 15.0, *) {
      switch call.method {
      case "getStatus":
        Task {
          let payload = await self.buildStatusMap()
          DispatchQueue.main.async { result(payload) }
        }
      case "authorize":
        Task {
          _ = await MusicAuthorization.request()
          let payload = await self.buildStatusMap()
          DispatchQueue.main.async { result(payload) }
        }
      case "fetchLibraryCatalog":
        let args = call.arguments as? [String: Any]
        let limit = (args?["limit"] as? Int) ?? 60
        Task {
          let payload = await self.fetchLibraryCatalog(limit: limit)
          DispatchQueue.main.async { result(payload) }
        }
      case "playTrackIds":
        let args = call.arguments as? [String: Any]
        let trackIds = (args?["trackIds"] as? [String]) ?? []
        let startIndex = (args?["startIndex"] as? Int) ?? 0
        Task {
          let payload = await self.playTrackIds(trackIds, startIndex: startIndex)
          DispatchQueue.main.async { result(payload) }
        }
      case "play":
        Task {
          try? await ApplicationMusicPlayer.shared.play()
          DispatchQueue.main.async {
            self.pushPlaybackSnapshot()
            result(nil)
          }
        }
      case "pause":
        ApplicationMusicPlayer.shared.pause()
        pushPlaybackSnapshot()
        result(nil)
      case "stop":
        ApplicationMusicPlayer.shared.stop()
        pushPlaybackSnapshot()
        result(nil)
      case "seek":
        let args = call.arguments as? [String: Any]
        let posMs = (args?["positionMs"] as? Int) ?? 0
        ApplicationMusicPlayer.shared.playbackTime = TimeInterval(max(0, posMs)) / 1000.0
        pushPlaybackSnapshot()
        result(nil)
      case "skipToNext":
        Task {
          try? await ApplicationMusicPlayer.shared.skipToNextEntry()
          DispatchQueue.main.async {
            self.pushPlaybackSnapshot()
            result(nil)
          }
        }
      case "skipToPrevious":
        Task {
          try? await ApplicationMusicPlayer.shared.skipToPreviousEntry()
          DispatchQueue.main.async {
            self.pushPlaybackSnapshot()
            result(nil)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
      return
    }
    #endif

    result([
      "platform": "ios",
      "authStatus": "unsupported",
      "hasActiveSubscription": false,
      "nativePlaybackReady": false,
      "isOfficialAppInstalled": true,
      "isSdkBundled": false,
      "message": "当前 iOS 系统版本不支持原生 MusicKit（需 iOS 15.0 及以上）"
    ])
  }

  #if canImport(MusicKit)
  @available(iOS 15.0, *)
  private func buildStatusMap() async -> [String: Any] {
    let status = MusicAuthorization.currentStatus
    let wireStatus: String
    switch status {
    case .authorized:
      wireStatus = "authorized"
    case .denied:
      wireStatus = "denied"
    case .restricted:
      wireStatus = "restricted"
    default:
      wireStatus = "notDetermined"
    }

    var canPlayCatalog = false
    if status == .authorized {
      if let subscription = try? await MusicSubscription.current {
        canPlayCatalog = subscription.canPlayCatalogContent
      }
    }

    let message: String
    if status == .authorized {
      message = canPlayCatalog
        ? "iOS MusicKit 已授权，支持原声无损播放"
        : "已授权访问媒体资料库（当前账号无 Apple Music 订阅）"
    } else if status == .denied {
      message = "媒体资料库权限已拒绝，请在系统设置中开启"
    } else if status == .restricted {
      message = "当前设备受家长控制限制，无法访问 Apple Music"
    } else {
      message = "点击授权以连接 iOS 系统 MusicKit"
    }

    return [
      "platform": "ios",
      "authStatus": wireStatus,
      "hasActiveSubscription": canPlayCatalog,
      "nativePlaybackReady": status == .authorized,
      "isOfficialAppInstalled": true,
      "isSdkBundled": true,
      "message": message
    ]
  }

  @available(iOS 15.0, *)
  private func fetchLibraryCatalog(limit: Int) async -> [String: Any] {
    guard MusicAuthorization.currentStatus == .authorized else {
      return [
        "tracks": [],
        "playlists": [],
        "errorMessage": "请先完成 Apple Music 系统授权"
      ]
    }

    if #available(iOS 16.0, *) {
      do {
        var songReq = MusicLibraryRequest<Song>()
        songReq.limit = max(1, min(limit, 200))
        let songResp = try await songReq.response()

        var tracks: [[String: Any]] = []
        for (idx, song) in songResp.items.enumerated() {
          let artUrl = song.artwork?.url(width: 500, height: 500)?.absoluteString
          tracks.append([
            "id": song.id.rawValue,
            "catalogId": song.id.rawValue,
            "title": song.title,
            "artist": song.artistName,
            "album": song.albumTitle ?? "Apple Music Library",
            "albumId": "am-alb:\((song.albumTitle ?? "lib").hashValue)",
            "trackNumber": song.trackNumber ?? (idx + 1),
            "durationMs": Int((song.duration ?? 210.0) * 1000.0),
            "artworkUrl": artUrl ?? "",
            "format": "ALAC"
          ])
        }

        var plReq = MusicLibraryRequest<Playlist>()
        plReq.limit = 25
        let plResp = try await plReq.response()
        var playlists: [[String: Any]] = []
        for pl in plResp.items {
          playlists.append([
            "id": pl.id.rawValue,
            "name": pl.name,
            "description": pl.standardDescription ?? "",
            "trackIds": []
          ])
        }

        return [
          "tracks": tracks,
          "playlists": playlists
        ]
      } catch {
        return [
          "tracks": [],
          "playlists": [],
          "errorMessage": "读取 iOS MusicKit 资料库失败: \(error.localizedDescription)"
        ]
      }
    }

    return [
      "tracks": [],
      "playlists": [],
      "errorMessage": "直接读取系统资料库需 iOS 16.0+，或可配置 Developer Token 走 REST API"
    ]
  }

  @available(iOS 15.0, *)
  private func playTrackIds(_ trackIds: [String], startIndex: Int) async -> [String: Any] {
    guard MusicAuthorization.currentStatus == .authorized else {
      return ["ok": false, "message": "尚未获得 Apple Music 播放授权"]
    }
    guard !trackIds.isEmpty else {
      return ["ok": false, "message": "播放队列为空"]
    }

    let musicIds = trackIds.map { MusicItemID($0) }
    do {
      var resolvedSongs: [Song] = []
      if #available(iOS 16.0, *) {
        var libReq = MusicLibraryRequest<Song>()
        libReq.filter(matching: \.id, memberOf: musicIds)
        if let libResp = try? await libReq.response(), !libResp.items.isEmpty {
          resolvedSongs = Array(libResp.items)
        }
      }

      if resolvedSongs.isEmpty {
        let catReq = MusicCatalogResourceRequest<Song>(matching: \.id, memberOf: musicIds)
        let catResp = try await catReq.response()
        resolvedSongs = Array(catResp.items)
      }

      guard !resolvedSongs.isEmpty else {
        return ["ok": false, "message": "未在 Apple Music 中找到对应曲目"]
      }

      let safeIndex = max(0, min(startIndex, resolvedSongs.count - 1))
      let player = ApplicationMusicPlayer.shared
      player.queue = ApplicationMusicPlayer.Queue(
        for: resolvedSongs,
        startingAt: resolvedSongs[safeIndex]
      )
      try await player.play()
      DispatchQueue.main.async {
        self.pushPlaybackSnapshot()
      }
      return ["ok": true]
    } catch {
      return [
        "ok": false,
        "message": "Apple Music 播放失败: \(error.localizedDescription)"
      ]
    }
  }
  #endif

  private func startProgressTimer() {
    stopProgressTimer()
    progressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
      self?.pushPlaybackSnapshot()
    }
  }

  private func stopProgressTimer() {
    progressTimer?.invalidate()
    progressTimer = nil
  }

  private func pushPlaybackSnapshot() {
    guard let sink = eventSink else { return }
    #if canImport(MusicKit)
    if #available(iOS 15.0, *) {
      let player = ApplicationMusicPlayer.shared
      let isPlaying = player.state.playbackStatus == .playing
      let posMs = Int(max(0, player.playbackTime) * 1000.0)
      var trackId: String?
      var durationMs: Int?
      if let entry = player.queue.currentEntry {
        if case let .song(song) = entry.item {
          trackId = "am:\(song.id.rawValue)"
          if let dur = song.duration {
            durationMs = Int(dur * 1000.0)
          }
        }
      }
      sink([
        "isPlaying": isPlaying,
        "positionMs": posMs,
        "durationMs": durationMs as Any,
        "trackId": trackId as Any
      ])
    }
    #endif
  }
}
