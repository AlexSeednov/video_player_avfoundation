// Copyright 2013 The Flutter Authors
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

#if TARGET_OS_OSX
@import FlutterMacOS;
#else
@import Flutter;
#endif

@import AVFoundation;
@protocol FVPAVFactory;

NS_ASSUME_NONNULL_BEGIN

@interface FVPVideoPlayerPlugin : NSObject <FlutterPlugin>
- (instancetype)initWithRegistrar:(NSObject<FlutterPluginRegistrar> *)registrar;
/// Configure a custom asset factory before creating players.
- (void)useAssetFactory:(id<FVPAVFactory>)factory NS_SWIFT_NAME(useAssetFactory(_:));

/// Returns the existing native player without extending its registry lifetime.
- (nullable AVPlayer *)playerForIdentifier:(int64_t)identifier NS_SWIFT_NAME(player(for:));
@end

NS_ASSUME_NONNULL_END
