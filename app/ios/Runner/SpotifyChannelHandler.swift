import AuthenticationServices
import Flutter
import Foundation
import UIKit
#if canImport(SpotifyiOS)
import SpotifyiOS
#endif

/// iOS 端 Spotify OAuth 2.0 (PKCE) 与 SpotifyAppRemote Platform Channel 处理器
/// - 使用系统 ASWebAuthenticationSession 完成安全 OAuth 2.0 PKCE 授权与回调拦截
/// - 通过 #if canImport(SpotifyiOS) 无缝对接官方 SpotifyAppRemote SDK；未嵌入框架时零报错编译并返回友好提示
final class SpotifyChannelHandler: NSObject, FlutterStreamHandler, ASWebAuthenticationPresentationContextProviding {
  static let methodChannelName = "com.ultrapod.ultrapod_lite/spotify"
  static let eventChannelName = "com.ultrapod.ultrapod_lite/spotify/events"

  private var methodChannel: FlutterMethodChannel?
  private var eventChannel: FlutterEventChannel?
  private var eventSink: FlutterEventSink?
  private var authSession: ASWebAuthenticationSession?

  #if canImport(SpotifyiOS)
  private var appRemote: SPTAppRemote?
  private var pendingConnectResult: FlutterResult?
  #endif

  static func register(with messenger: FlutterBinaryMessenger) -> SpotifyChannelHandler {
    let handler = SpotifyChannelHandler()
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
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    self.eventSink = nil
    return nil
  }

  func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    if let window = scenes.flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) {
      return window
    }
    return ASPresentationAnchor()
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getStatus":
      result(buildStatusMap())
    case "launchOAuthSession":
      let args = call.arguments as? [String: Any]
      let authorizeUrl = (args?["authorizeUrl"] as? String) ?? ""
      let callbackScheme = (args?["callbackScheme"] as? String) ?? "ultrapod"
      launchOAuth(authorizeUrl: authorizeUrl, callbackScheme: callbackScheme, result: result)
    case "connectAppRemote":
      let args = call.arguments as? [String: Any]
      let clientId = (args?["clientId"] as? String) ?? ""
      let redirectUri = (args?["redirectUri"] as? String) ?? "ultrapod://spotify-callback"
      let accessToken = args?["accessToken"] as? String
      connectAppRemote(clientId: clientId, redirectUri: redirectUri, accessToken: accessToken, result: result)
    case "disconnectAppRemote":
      disconnectAppRemote()
      result(nil)
    case "playUri":
      let args = call.arguments as? [String: Any]
      let uri = (args?["uri"] as? String) ?? ""
      invokePlayUri(uri, result: result)
    case "queueUri":
      let args = call.arguments as? [String: Any]
      let uri = (args?["uri"] as? String) ?? ""
      invokeQueueUri(uri, result: result)
    case "play":
      invokeResume(result: result)
    case "pause", "stop":
      invokePause(result: result)
    case "seek":
      let args = call.arguments as? [String: Any]
      let posMs = (args?["positionMs"] as? Int) ?? 0
      invokeSeek(positionMs: posMs, result: result)
    case "skipToNext":
      invokeSkipNext(result: result)
    case "skipToPrevious":
      invokeSkipPrevious(result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func isSpotifyAppInstalled() -> Bool {
    guard let url = URL(string: "spotify://") else { return false }
    return UIApplication.shared.canOpenURL(url)
  }

  private func launchOAuth(authorizeUrl: String, callbackScheme: String, result: @escaping FlutterResult) {
    guard let url = URL(string: authorizeUrl) else {
      result(nil)
      return
    }
    let session = ASWebAuthenticationSession(
      url: url,
      callbackURLScheme: callbackScheme
    ) { [weak self] callbackURL, _ in
      self?.authSession = nil
      DispatchQueue.main.async {
        result(callbackURL?.absoluteString)
      }
    }
    session.presentationContextProvider = self
    session.prefersEphemeralWebBrowserSession = false
    self.authSession = session
    if !session.start() {
      self.authSession = nil
      result(nil)
    }
  }

  private func connectAppRemote(
    clientId: String,
    redirectUri: String,
    accessToken: String?,
    result: @escaping FlutterResult
  ) {
    guard isSpotifyAppInstalled() else {
      result(buildStatusMap(
        overrideState: "appNotInstalled",
        overrideMessage: "未检测到本机 Spotify 官方客户端，请先在 App Store 安装并登录 Spotify"
      ))
      return
    }

    #if canImport(SpotifyiOS)
    guard let redirect = URL(string: redirectUri), !clientId.isEmpty else {
      result(buildStatusMap(
        overrideState: "authFailed",
        overrideMessage: "Spotify Client ID 或 Redirect URI 无效"
      ))
      return
    }
    let config = SPTConfiguration(clientID: clientId, redirectURL: redirect)
    let remote = SPTAppRemote(configuration: config, logLevel: .none)
    remote.connectionParameters.accessToken = accessToken
    remote.delegate = self
    self.appRemote = remote
    self.pendingConnectResult = result
    remote.connect()
    #else
    result(buildStatusMap(
      overrideState: "sdkNotBundled",
      overrideMessage: "尚未嵌入官方 SpotifyiOS.xcframework（仍可通过 OAuth + Web API 浏览个人歌单与专辑）"
    ))
    #endif
  }

  private func disconnectAppRemote() {
    #if canImport(SpotifyiOS)
    if appRemote?.isConnected == true {
      appRemote?.disconnect()
    }
    #endif
  }

  private func invokePlayUri(_ uri: String, result: @escaping FlutterResult) {
    #if canImport(SpotifyiOS)
    guard let remote = appRemote, remote.isConnected else {
      result(["ok": false, "message": "SpotifyAppRemote 未连接，请先连接本机 Spotify 客户端"])
      return
    }
    remote.playerAPI?.play(uri) { _, error in
      if let err = error {
        result(["ok": false, "message": "Spotify 播放失败: \(err.localizedDescription)"])
      } else {
        result(["ok": true])
      }
    }
    #else
    result(["ok": false, "message": "未集成官方 SpotifyiOS SDK"])
    #endif
  }

  private func invokeQueueUri(_ uri: String, result: @escaping FlutterResult) {
    #if canImport(SpotifyiOS)
    guard let remote = appRemote, remote.isConnected else {
      result(["ok": false, "message": "SpotifyAppRemote 未连接"])
      return
    }
    remote.playerAPI?.enqueueTrackUri(uri) { _, error in
      if let err = error {
        result(["ok": false, "message": "Spotify 入队失败: \(err.localizedDescription)"])
      } else {
        result(["ok": true])
      }
    }
    #else
    result(["ok": false, "message": "未集成官方 SpotifyiOS SDK"])
    #endif
  }

  private func invokeResume(result: @escaping FlutterResult) {
    #if canImport(SpotifyiOS)
    appRemote?.playerAPI?.resume(nil)
    #endif
    result(nil)
  }

  private func invokePause(result: @escaping FlutterResult) {
    #if canImport(SpotifyiOS)
    appRemote?.playerAPI?.pause(nil)
    #endif
    result(nil)
  }

  private func invokeSeek(positionMs: Int, result: @escaping FlutterResult) {
    #if canImport(SpotifyiOS)
    appRemote?.playerAPI?.seek(toPosition: max(0, positionMs), callback: nil)
    #endif
    result(nil)
  }

  private func invokeSkipNext(result: @escaping FlutterResult) {
    #if canImport(SpotifyiOS)
    appRemote?.playerAPI?.skip(toNext: nil)
    #endif
    result(nil)
  }

  private func invokeSkipPrevious(result: @escaping FlutterResult) {
    #if canImport(SpotifyiOS)
    appRemote?.playerAPI?.skip(toPrevious: nil)
    #endif
    result(nil)
  }

  private func buildStatusMap(
    overrideState: String? = nil,
    overrideMessage: String? = nil
  ) -> [String: Any] {
    let installed = isSpotifyAppInstalled()
    #if canImport(SpotifyiOS)
    let sdkBundled = true
    let connected = appRemote?.isConnected == true
    #else
    let sdkBundled = false
    let connected = false
    #endif

    let state = overrideState ?? (
      !installed ? "appNotInstalled" :
      !sdkBundled ? "sdkNotBundled" :
      connected ? "connected" : "disconnected"
    )

    let message = overrideMessage ?? {
      switch state {
      case "connected":
        return "iOS SpotifyAppRemote 已连接"
      case "appNotInstalled":
        return "未安装 Spotify 官方客户端"
      case "sdkNotBundled":
        return "未嵌入 SpotifyiOS.xcframework（OAuth + Web API 浏览仍可用）"
      default:
        return "点击连接本机 Spotify 客户端"
      }
    }()

    return [
      "platform": "ios",
      "connectionState": state,
      "isSpotifyAppInstalled": installed,
      "isSdkBundled": sdkBundled,
      "isConnected": connected,
      "message": message
    ]
  }
}

#if canImport(SpotifyiOS)
extension SpotifyChannelHandler: SPTAppRemoteDelegate, SPTAppRemotePlayerStateDelegate {
  func appRemoteDidEstablishConnection(_ appRemote: SPTAppRemote) {
    appRemote.playerAPI?.delegate = self
    appRemote.playerAPI?.subscribe(toPlayerState: nil)
    pendingConnectResult?(buildStatusMap(
      overrideState: "connected",
      overrideMessage: "iOS SpotifyAppRemote 已连接"
    ))
    pendingConnectResult = nil
  }

  func appRemote(_ appRemote: SPTAppRemote, didFailConnectionAttemptWithError error: Error?) {
    pendingConnectResult?(buildStatusMap(
      overrideState: "authFailed",
      overrideMessage: "SpotifyAppRemote 连接失败: \(error?.localizedDescription ?? "请确认已登录 Spotify App")"
    ))
    pendingConnectResult = nil
  }

  func appRemote(_ appRemote: SPTAppRemote, didDisconnectWithError error: Error?) {
    eventSink?([
      "isPlaying": false,
      "positionMs": 0,
      "errorMessage": error?.localizedDescription ?? "SpotifyAppRemote 连接已断开"
    ])
  }

  func playerStateDidChange(_ playerState: SPTAppRemotePlayerState) {
    let rawUri = playerState.track.uri
    let trackId = rawUri.hasPrefix("spotify:track:")
      ? "sp:\(rawUri.replacingOccurrences(of: "spotify:track:", with: ""))"
      : nil
    eventSink?([
      "isPlaying": !playerState.isPaused,
      "positionMs": Int(playerState.playbackPosition),
      "durationMs": Int(playerState.track.duration),
      "trackId": trackId as Any
    ])
  }
}
#endif
