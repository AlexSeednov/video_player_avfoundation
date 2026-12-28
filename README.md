# video\_player\_avfoundation

The iOS and macOS implementation of [`video_player`][1].

## Usage

This package is [endorsed][2], which means you can simply use `video_player`
normally. This package will be automatically included in your app when you do,
so you do not need to add it to your `pubspec.yaml`.

However, if you `import` this package to use any of its APIs directly, you
should add it to your `pubspec.yaml` as usual.

[1]: https://pub.dev/packages/video_player
[2]: https://flutter.dev/to/endorsed-federated-plugin

## Native playback integration

Set `AVFoundationVideoSource.initialBufferSeconds` for a smaller preferred
buffer during preparation. When the item starts playing, including from
native controls, AVPlayer switches to `forwardBufferSeconds` for that item.

The registered plugin exposes `player(for:)` for native PiP and buffering.
The lookup returns nil once the player has been disposed. Install a custom
asset factory with `useAssetFactory(_:)` before creating any controllers to
handle FairPlay on both the initial asset and replacement items.

Set `FVPDefaultAVFactory.sourceProvider` to resolve local packages and online
certificate and license URLs. Return an `FVPPlaybackAsset` holding the key
session and observation and renewal callbacks. The current item retains it.
Buffer settings apply on creation and replacement, even without PiP.

On iOS 14.2 or later, pass a player lookup and a scene window provider to
`VideoPictureInPicture`. Forward scene transitions and complete the restoration
callback after the application has restored its UI. CocoaPods includes this
helper in the plugin. SwiftPM clients can add the `VideoPlayerPiP` product.
