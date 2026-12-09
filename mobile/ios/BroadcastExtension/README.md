# Broadcast Extension (iOS screen sharing)

iOS lets an app share the whole screen only through a ReplayKit *Broadcast Upload Extension*.
This extension captures the screen and hands the frames to the app through a socket in the
shared App Group `group.com.pindofuture.pindoFutureMobile`; `flutter_webrtc` reads them and
LiveKit publishes them to the class.

- Swift sources: from LiveKit's Flutter example (`livekit/client-sdk-flutter`,
  `example/ios/LiveKit Broadcast Extension`, Apache-2.0), originally written for Jitsi Meet.
  Only the App Group and log subsystem were changed.
- The Xcode target is created by `ios/scripts/add_broadcast_extension.rb` (needs the
  `xcodeproj` gem that ships with CocoaPods). CI runs it before every iOS build; it does
  nothing when the target already exists.
- Bundle id: `com.pindofuture.pindoFutureMobile.BroadcastExtension`. Both the app and the
  extension need the App Group capability on the Apple Developer account.
