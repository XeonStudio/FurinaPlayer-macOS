#import <Foundation/Foundation.h>
#import <CoreAudio/CoreAudio.h>
#include "FurinaDspBridge.h"

NS_ASSUME_NONNULL_BEGIN

@interface FurinaAudioDeviceInfo : NSObject
@property (nonatomic, assign) AudioDeviceID deviceID;
@property (nonatomic, copy) NSString *uid;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) double sampleRate;
@property (nonatomic, assign) BOOL isDefault;
@end

@interface FurinaAuditionEnvelope : NSObject
@property (nonatomic, copy) NSArray<NSNumber *> *leftMin;
@property (nonatomic, copy) NSArray<NSNumber *> *leftMax;
@property (nonatomic, copy) NSArray<NSNumber *> *rightMin;
@property (nonatomic, copy) NSArray<NSNumber *> *rightMax;
@property (nonatomic, copy) NSArray<NSNumber *> *peak;
@property (nonatomic, copy) NSArray<NSNumber *> *rms;
@property (nonatomic, assign) int32_t specCols;
@property (nonatomic, assign) int32_t specBins;
@property (nonatomic, assign) int32_t sampleRate;
@property (nonatomic, copy) NSString *specLeftBase64;
@property (nonatomic, copy) NSString *specRightBase64;
@end

@interface FurinaAudioEngineBridge : NSObject

@property (nonatomic, readonly, nullable) FurinaDspEngine *dspEngine;
@property (nonatomic, readonly) BOOL isPlaying;
@property (nonatomic, readonly) double durationSeconds;
@property (nonatomic, readonly) double currentTimeSeconds;
@property (nonatomic, readonly) double currentSampleRate;
@property (nonatomic, readonly) double targetOutputSampleRate;
@property (nonatomic, readonly) BOOL isSrcActive;
@property (nonatomic, assign) float volume;
@property (nonatomic, copy, nullable) void (^onPlaybackEnded)(void);

- (instancetype)init;
- (NSArray<FurinaAudioDeviceInfo *> *)enumerateOutputDevices;
- (BOOL)openFileAtURL:(NSURL *)url exclusiveMode:(BOOL)exclusive deviceID:(AudioDeviceID)deviceID error:(NSError **)error;
- (void)configureSrcEnabled:(BOOL)enabled
           targetSampleRate:(int32_t)targetSampleRate
                 multiplier:(int32_t)multiplier
                filter1xIdx:(int32_t)filter1xIdx
                filterNxIdx:(int32_t)filterNxIdx
                    quality:(int32_t)quality
                 ditherMode:(int32_t)ditherMode
            abCompareBypass:(BOOL)abCompareBypass
              exclusiveMode:(BOOL)exclusive
                   deviceID:(AudioDeviceID)deviceID;
- (BOOL)loadRoomIRFromURL:(NSURL *)url tapCountOut:(int32_t * _Nullable)tapCountOut error:(NSError **)error;
- (BOOL)exportDsfFromURL:(NSURL *)sourceURL
                   toURL:(NSURL *)destURL
               configPtr:(const FurinaDspConfig *)config
                   error:(NSError **)error;
- (BOOL)exportDopWavFromURL:(NSURL *)sourceURL
                      toURL:(NSURL *)destURL
                  configPtr:(const FurinaDspConfig *)config
                      error:(NSError **)error;
- (BOOL)play;
- (void)pause;
- (void)stop;
- (void)seekToSeconds:(double)seconds;
- (void)setKeepAwake:(BOOL)enable;

- (NSArray<NSNumber *> *)readWaveformPeaksAtURL:(NSURL *)url bucketCount:(NSInteger)bucketCount;
- (nullable FurinaAuditionEnvelope *)computeAuditionEnvelopeAtURL:(NSURL *)url bucketCount:(NSInteger)bucketCount;
- (BOOL)exportWavFromURL:(NSURL *)sourceURL
                   toURL:(NSURL *)destURL
            startSeconds:(double)startSec
              endSeconds:(double)endSec
           fadeInSeconds:(double)fadeInSec
          fadeOutSeconds:(double)fadeOutSec
               normalize:(BOOL)normalize
                applyDsp:(BOOL)applyDsp
                   error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
