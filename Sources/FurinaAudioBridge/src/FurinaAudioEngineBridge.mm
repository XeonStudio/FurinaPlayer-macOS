#import "FurinaAudioEngineBridge.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AudioUnit/AudioUnit.h>
#import <Accelerate/Accelerate.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#include <atomic>
#include <vector>
#include <algorithm>
#include <cmath>
#include <cstring>

@implementation FurinaAudioDeviceInfo
@end

@implementation FurinaAuditionEnvelope
@end

@interface FurinaAudioEngineBridge () {
    FurinaDspEngine *_dsp;
    FurinaSrcResampler *_srcResampler;
    AudioComponentInstance _outputUnit;
    AudioDeviceID _activeDeviceID;
    BOOL _hogModeAcquired;
    pid_t _hogPid;

    // Pre-decoded float stereo interleaved PCM buffer for glitch-free zero-allocation AUHAL callback
    std::vector<float> _pcmBuffer;
    std::atomic<int64_t> _totalFrames;
    std::atomic<int64_t> _playheadFrame;
    std::atomic<bool> _playing;
    std::atomic<bool> _endedNotified;
    std::atomic<float> _volumeAtom;
    double _sampleRate;
    double _targetOutputSampleRate;

    // SRC real-time state & zero-allocation callback scratch buffers
    std::atomic<bool> _srcActiveAtom;
    BOOL _srcEnabled;
    int32_t _srcConfiguredTargetRate;
    int32_t _srcMultiplier;
    int32_t _srcFilter1xIdx;
    int32_t _srcFilterNxIdx;
    int32_t _srcQuality;
    int32_t _srcDitherMode;
    BOOL _srcAbCompare;
    std::vector<float> _srcInScratch;
    std::vector<float> _srcOutStaging;
    int32_t _srcOutStagingFrames;

    IOPMAssertionID _sleepAssertionID;
    BOOL _hasSleepAssertion;
}
@end

static OSStatus FurinaRenderCallback(
    void *inRefCon,
    AudioUnitRenderActionFlags *ioActionFlags,
    const AudioTimeStamp *inTimeStamp,
    UInt32 inBusNumber,
    UInt32 inNumberFrames,
    AudioBufferList *ioData
);

@implementation FurinaAudioEngineBridge

- (instancetype)init {
    self = [super init];
    if (self) {
        _sampleRate = 48000.0;
        _targetOutputSampleRate = 48000.0;
        _dsp = furina_dsp_create(48000);
        _srcResampler = furina_src_create(48000, 48000, 0, 3, 0, 3);
        _srcActiveAtom.store(false);
        _srcEnabled = NO;
        _srcConfiguredTargetRate = 0;
        _srcMultiplier = 1;
        _srcFilter1xIdx = 0;
        _srcFilterNxIdx = 3;
        _srcQuality = 0;
        _srcDitherMode = 3;
        _srcAbCompare = NO;
        _srcInScratch.assign(8192 * 2, 0.0f);
        _srcOutStaging.assign(32768 * 2, 0.0f);
        _srcOutStagingFrames = 0;

        _outputUnit = nullptr;
        _activeDeviceID = kAudioObjectUnknown;
        _hogModeAcquired = NO;
        _hogPid = -1;
        _totalFrames.store(0);
        _playheadFrame.store(0);
        _playing.store(false);
        _endedNotified.store(false);
        _volumeAtom.store(0.85f);
        _volume = 0.85f;
        _sleepAssertionID = 0;
        _hasSleepAssertion = NO;
    }
    return self;
}

- (void)dealloc {
    [self stop];
    [self teardownAudioUnit];
    [self setKeepAwake:NO];
    if (_srcResampler) {
        furina_src_destroy(_srcResampler);
        _srcResampler = nullptr;
    }
    if (_dsp) {
        furina_dsp_destroy(_dsp);
        _dsp = nullptr;
    }
}

- (FurinaDspEngine *)dspEngine {
    return _dsp;
}

- (BOOL)isPlaying {
    return _playing.load(std::memory_order_acquire);
}

- (double)durationSeconds {
    int64_t total = _totalFrames.load(std::memory_order_acquire);
    return (_sampleRate > 0.0 && total > 0) ? (double)total / _sampleRate : 0.0;
}

- (double)currentTimeSeconds {
    int64_t cur = _playheadFrame.load(std::memory_order_acquire);
    return (_sampleRate > 0.0 && cur > 0) ? (double)cur / _sampleRate : 0.0;
}

- (double)currentSampleRate {
    return _sampleRate;
}

- (double)targetOutputSampleRate {
    return _targetOutputSampleRate;
}

- (BOOL)isSrcActive {
    return _srcActiveAtom.load(std::memory_order_acquire);
}

- (void)setVolume:(float)volume {
    _volume = std::clamp(volume, 0.0f, 1.0f);
    _volumeAtom.store(_volume, std::memory_order_release);
}

- (NSArray<FurinaAudioDeviceInfo *> *)enumerateOutputDevices {
    NSMutableArray<FurinaAudioDeviceInfo *> *result = [NSMutableArray array];

    AudioDeviceID defaultID = kAudioObjectUnknown;
    UInt32 propSize = sizeof(AudioDeviceID);
    AudioObjectPropertyAddress defaultAddr = {
        kAudioHardwarePropertyDefaultOutputDevice,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    AudioObjectGetPropertyData(kAudioObjectSystemObject, &defaultAddr, 0, nullptr, &propSize, &defaultID);

    AudioObjectPropertyAddress devicesAddr = {
        kAudioHardwarePropertyDevices,
        kAudioObjectPropertyScopeGlobal,
        kAudioObjectPropertyElementMain
    };
    UInt32 dataSize = 0;
    if (AudioObjectGetPropertyDataSize(kAudioObjectSystemObject, &devicesAddr, 0, nullptr, &dataSize) != noErr || dataSize == 0) {
        return result;
    }

    UInt32 count = dataSize / sizeof(AudioDeviceID);
    std::vector<AudioDeviceID> ids(count);
    if (AudioObjectGetPropertyData(kAudioObjectSystemObject, &devicesAddr, 0, nullptr, &dataSize, ids.data()) != noErr) {
        return result;
    }

    for (AudioDeviceID devID : ids) {
        // Check if device has output streams
        AudioObjectPropertyAddress streamAddr = {
            kAudioDevicePropertyStreams,
            kAudioDevicePropertyScopeOutput,
            kAudioObjectPropertyElementMain
        };
        UInt32 streamSize = 0;
        if (AudioObjectGetPropertyDataSize(devID, &streamAddr, 0, nullptr, &streamSize) != noErr || streamSize == 0) {
            continue;
        }

        CFStringRef nameRef = nullptr;
        UInt32 nameSize = sizeof(CFStringRef);
        AudioObjectPropertyAddress nameAddr = {
            kAudioDevicePropertyDeviceNameCFString,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        AudioObjectGetPropertyData(devID, &nameAddr, 0, nullptr, &nameSize, &nameRef);

        CFStringRef uidRef = nullptr;
        UInt32 uidSize = sizeof(CFStringRef);
        AudioObjectPropertyAddress uidAddr = {
            kAudioDevicePropertyDeviceUID,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        AudioObjectGetPropertyData(devID, &uidAddr, 0, nullptr, &uidSize, &uidRef);

        Float64 sr = 48000.0;
        UInt32 srSize = sizeof(Float64);
        AudioObjectPropertyAddress srAddr = {
            kAudioDevicePropertyNominalSampleRate,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        AudioObjectGetPropertyData(devID, &srAddr, 0, nullptr, &srSize, &sr);

        FurinaAudioDeviceInfo *info = [[FurinaAudioDeviceInfo alloc] init];
        info.deviceID = devID;
        info.name = nameRef ? (__bridge_transfer NSString *)nameRef : @"Unknown Output";
        info.uid = uidRef ? (__bridge_transfer NSString *)uidRef : @"";
        info.sampleRate = sr;
        info.isDefault = (devID == defaultID);
        [result addObject:info];
    }

    return result;
}

- (void)releaseHogMode {
    if (_hogModeAcquired && _activeDeviceID != kAudioObjectUnknown) {
        pid_t pid = -1;
        AudioObjectPropertyAddress hogAddr = {
            kAudioDevicePropertyHogMode,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        AudioObjectSetPropertyData(_activeDeviceID, &hogAddr, 0, nullptr, sizeof(pid_t), &pid);
        _hogModeAcquired = NO;
    }
}

- (void)teardownAudioUnit {
    if (_outputUnit) {
        AudioOutputUnitStop(_outputUnit);
        AudioUnitUninitialize(_outputUnit);
        AudioComponentInstanceDispose(_outputUnit);
        _outputUnit = nullptr;
    }
    [self releaseHogMode];
}

- (BOOL)setupAudioUnitWithSampleRate:(double)sampleRate exclusive:(BOOL)exclusive deviceID:(AudioDeviceID)deviceID error:(NSError **)error {
    [self teardownAudioUnit];

    AudioComponentDescription desc = {};
    desc.componentType = kAudioUnitType_Output;
    desc.componentSubType = kAudioUnitSubType_HALOutput;
    desc.componentManufacturer = kAudioUnitManufacturer_Apple;

    AudioComponent comp = AudioComponentFindNext(nullptr, &desc);
    if (!comp) {
        if (error) {
            *error = [NSError errorWithDomain:@"FurinaAudio" code:-1 userInfo:@{NSLocalizedDescriptionKey: @"HALOutput AudioComponent not found"}];
        }
        return NO;
    }

    OSStatus status = AudioComponentInstanceNew(comp, &_outputUnit);
    if (status != noErr || !_outputUnit) {
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        }
        return NO;
    }

    // Bind requested device or system default
    AudioDeviceID targetID = deviceID;
    if (targetID == kAudioObjectUnknown || targetID == 0) {
        UInt32 propSize = sizeof(AudioDeviceID);
        AudioObjectPropertyAddress defaultAddr = {
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioObjectPropertyScopeGlobal,
            kAudioObjectPropertyElementMain
        };
        AudioObjectGetPropertyData(kAudioObjectSystemObject, &defaultAddr, 0, nullptr, &propSize, &targetID);
    }

    if (targetID != kAudioObjectUnknown && targetID != 0) {
        AudioUnitSetProperty(_outputUnit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &targetID, sizeof(AudioDeviceID));
        _activeDeviceID = targetID;

        if (exclusive) {
            pid_t myPid = getpid();
            AudioObjectPropertyAddress hogAddr = {
                kAudioDevicePropertyHogMode,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMain
            };
            if (AudioObjectSetPropertyData(targetID, &hogAddr, 0, nullptr, sizeof(pid_t), &myPid) == noErr) {
                _hogModeAcquired = YES;
            }
            // Attempt to match hardware nominal sample rate in exclusive mode
            Float64 sr = sampleRate;
            AudioObjectPropertyAddress srAddr = {
                kAudioDevicePropertyNominalSampleRate,
                kAudioObjectPropertyScopeGlobal,
                kAudioObjectPropertyElementMain
            };
            AudioObjectSetPropertyData(targetID, &srAddr, 0, nullptr, sizeof(Float64), &sr);
        }
    }

    AudioStreamBasicDescription asbd = {};
    asbd.mSampleRate = sampleRate;
    asbd.mFormatID = kAudioFormatLinearPCM;
    asbd.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    asbd.mBytesPerPacket = sizeof(float) * 2;
    asbd.mFramesPerPacket = 1;
    asbd.mBytesPerFrame = sizeof(float) * 2;
    asbd.mChannelsPerFrame = 2;
    asbd.mBitsPerChannel = 32;

    status = AudioUnitSetProperty(_outputUnit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &asbd, sizeof(asbd));
    if (status != noErr) {
        [self teardownAudioUnit];
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        }
        return NO;
    }

    AURenderCallbackStruct cb = {};
    cb.inputProc = FurinaRenderCallback;
    cb.inputProcRefCon = (__bridge void *)self;
    status = AudioUnitSetProperty(_outputUnit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, sizeof(cb));
    if (status != noErr) {
        [self teardownAudioUnit];
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        }
        return NO;
    }

    status = AudioUnitInitialize(_outputUnit);
    if (status != noErr) {
        [self teardownAudioUnit];
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        }
        return NO;
    }

    return YES;
}

- (BOOL)openFileAtURL:(NSURL *)url exclusiveMode:(BOOL)exclusive deviceID:(AudioDeviceID)deviceID error:(NSError **)error {
    [self stop];

    ExtAudioFileRef extFile = nullptr;
    OSStatus status = ExtAudioFileOpenURL((__bridge CFURLRef)url, &extFile);
    if (status != noErr || !extFile) {
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:@{NSLocalizedDescriptionKey: @"ExtAudioFileOpenURL failed"}];
        }
        return NO;
    }

    AudioStreamBasicDescription fileFmt = {};
    UInt32 propSize = sizeof(fileFmt);
    ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileDataFormat, &propSize, &fileFmt);

    double targetSR = (fileFmt.mSampleRate > 0.0) ? fileFmt.mSampleRate : 48000.0;
    AudioStreamBasicDescription clientFmt = {};
    clientFmt.mSampleRate = targetSR;
    clientFmt.mFormatID = kAudioFormatLinearPCM;
    clientFmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    clientFmt.mBytesPerPacket = sizeof(float) * 2;
    clientFmt.mFramesPerPacket = 1;
    clientFmt.mBytesPerFrame = sizeof(float) * 2;
    clientFmt.mChannelsPerFrame = 2;
    clientFmt.mBitsPerChannel = 32;

    status = ExtAudioFileSetProperty(extFile, kExtAudioFileProperty_ClientDataFormat, sizeof(clientFmt), &clientFmt);
    if (status != noErr) {
        ExtAudioFileDispose(extFile);
        if (error) {
            *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        }
        return NO;
    }

    std::vector<float> decoded;
    constexpr UInt32 chunkFrames = 8192;
    std::vector<float> scratch(chunkFrames * 2);

    while (true) {
        AudioBufferList abl = {};
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = chunkFrames * sizeof(float) * 2;
        abl.mBuffers[0].mData = scratch.data();

        UInt32 framesRead = chunkFrames;
        status = ExtAudioFileRead(extFile, &framesRead, &abl);
        if (status != noErr || framesRead == 0) {
            break;
        }
        decoded.insert(decoded.end(), scratch.begin(), scratch.begin() + framesRead * 2);
    }

    ExtAudioFileDispose(extFile);

    _sampleRate = targetSR;
    double desiredOutRate = [self resolveDesiredOutputSampleRate];
    _targetOutputSampleRate = desiredOutRate;
    const bool srcShouldBeActive = _srcEnabled && (std::fabs(desiredOutRate - targetSR) > 1.0);
    _srcActiveAtom.store(srcShouldBeActive, std::memory_order_release);
    _srcOutStagingFrames = 0;

    if (_srcResampler) {
        furina_src_configure(_srcResampler, (int32_t)targetSR, (int32_t)desiredOutRate,
                             _srcFilter1xIdx, _srcFilterNxIdx, _srcQuality, _srcDitherMode, _srcAbCompare);
        furina_src_reset(_srcResampler);
    }

    furina_dsp_set_sample_rate(_dsp, (int32_t)desiredOutRate);
    furina_dsp_reset(_dsp);

    _pcmBuffer = std::move(decoded);
    _totalFrames.store((int64_t)(_pcmBuffer.size() / 2), std::memory_order_release);
    _playheadFrame.store(0, std::memory_order_release);
    _endedNotified.store(false, std::memory_order_release);

    BOOL ok = [self setupAudioUnitWithSampleRate:desiredOutRate exclusive:exclusive deviceID:deviceID error:error];
    if (!ok && std::fabs(desiredOutRate - targetSR) > 1.0) {
        // Fallback cleanly to native source sample rate if hardware rejects higher AUHAL rate
        _targetOutputSampleRate = targetSR;
        _srcActiveAtom.store(false, std::memory_order_release);
        furina_dsp_set_sample_rate(_dsp, (int32_t)targetSR);
        ok = [self setupAudioUnitWithSampleRate:targetSR exclusive:exclusive deviceID:deviceID error:error];
    }
    return ok;
}

- (double)resolveDesiredOutputSampleRate {
    if (!_srcEnabled) return _sampleRate;
    double target = _sampleRate;
    if (_srcConfiguredTargetRate > 0) {
        target = (double)std::clamp(_srcConfiguredTargetRate, 8000, 384000);
    } else if (_srcMultiplier >= 2) {
        target = std::min(384000.0, _sampleRate * (double)_srcMultiplier);
    }
    return target;
}

- (void)configureSrcEnabled:(BOOL)enabled
           targetSampleRate:(int32_t)targetSampleRate
                 multiplier:(int32_t)multiplier
                filter1xIdx:(int32_t)filter1xIdx
                filterNxIdx:(int32_t)filterNxIdx
                    quality:(int32_t)quality
                 ditherMode:(int32_t)ditherMode
            abCompareBypass:(BOOL)abCompareBypass
              exclusiveMode:(BOOL)exclusive
                   deviceID:(AudioDeviceID)deviceID {
    _srcEnabled = enabled;
    _srcConfiguredTargetRate = targetSampleRate;
    _srcMultiplier = std::clamp(multiplier, 1, 8);
    _srcFilter1xIdx = filter1xIdx;
    _srcFilterNxIdx = filterNxIdx;
    _srcQuality = quality;
    _srcDitherMode = ditherMode;
    _srcAbCompare = abCompareBypass;

    double desiredOutRate = [self resolveDesiredOutputSampleRate];
    bool rateChanged = std::fabs(desiredOutRate - _targetOutputSampleRate) > 1.0;

    if (_srcResampler) {
        furina_src_configure(_srcResampler, (int32_t)_sampleRate, (int32_t)desiredOutRate,
                             _srcFilter1xIdx, _srcFilterNxIdx, _srcQuality, _srcDitherMode, _srcAbCompare);
        if (rateChanged) {
            furina_src_reset(_srcResampler);
        }
    }

    const bool shouldBeActive = enabled && (std::fabs(desiredOutRate - _sampleRate) > 1.0);
    if (!rateChanged) {
        _srcActiveAtom.store(shouldBeActive, std::memory_order_release);
        return;
    }

    _targetOutputSampleRate = desiredOutRate;
    furina_dsp_set_sample_rate(_dsp, (int32_t)desiredOutRate);

    if (_outputUnit && _totalFrames.load(std::memory_order_acquire) > 0) {
        BOOL wasPlaying = _playing.load(std::memory_order_acquire);
        if (wasPlaying) {
            _playing.store(false, std::memory_order_release);
            AudioOutputUnitStop(_outputUnit);
        }
        _srcOutStagingFrames = 0;
        _srcActiveAtom.store(shouldBeActive, std::memory_order_release);
        NSError *err = nil;
        if (![self setupAudioUnitWithSampleRate:desiredOutRate exclusive:exclusive deviceID:deviceID error:&err]) {
            _targetOutputSampleRate = _sampleRate;
            _srcActiveAtom.store(false, std::memory_order_release);
            furina_dsp_set_sample_rate(_dsp, (int32_t)_sampleRate);
            [self setupAudioUnitWithSampleRate:_sampleRate exclusive:exclusive deviceID:deviceID error:nil];
        }
        if (wasPlaying) {
            [self play];
        }
    } else {
        _srcActiveAtom.store(shouldBeActive, std::memory_order_release);
    }
}

- (BOOL)play {
    if (!_outputUnit || _totalFrames.load(std::memory_order_acquire) == 0) {
        return NO;
    }
    _playing.store(true, std::memory_order_release);
    OSStatus status = AudioOutputUnitStart(_outputUnit);
    if (status != noErr) {
        _playing.store(false, std::memory_order_release);
        return NO;
    }
    return YES;
}

- (void)pause {
    _playing.store(false, std::memory_order_release);
    if (_outputUnit) {
        AudioOutputUnitStop(_outputUnit);
    }
}

- (void)stop {
    _playing.store(false, std::memory_order_release);
    if (_outputUnit) {
        AudioOutputUnitStop(_outputUnit);
    }
    _playheadFrame.store(0, std::memory_order_release);
}

- (void)seekToSeconds:(double)seconds {
    int64_t total = _totalFrames.load(std::memory_order_acquire);
    int64_t target = (int64_t)std::clamp(seconds * _sampleRate, 0.0, (double)total);
    _playheadFrame.store(target, std::memory_order_release);
    _endedNotified.store(false, std::memory_order_release);
    _srcOutStagingFrames = 0;
    if (_srcResampler) furina_src_reset(_srcResampler);
}

- (void)setKeepAwake:(BOOL)enable {
    if (enable && !_hasSleepAssertion) {
        IOReturn r = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep,
            kIOPMAssertionLevelOn,
            CFSTR("FurinaPlayer Audio Playback"),
            &_sleepAssertionID
        );
        if (r == kIOReturnSuccess) {
            _hasSleepAssertion = YES;
        }
    } else if (!enable && _hasSleepAssertion) {
        IOPMAssertionRelease(_sleepAssertionID);
        _hasSleepAssertion = NO;
        _sleepAssertionID = 0;
    }
}

- (void)renderFrames:(UInt32)frameCount intoBuffer:(float *)outBuffer {
    if (!_playing.load(std::memory_order_acquire)) {
        std::memset(outBuffer, 0, frameCount * 2 * sizeof(float));
        return;
    }

    const int64_t total = _totalFrames.load(std::memory_order_acquire);
    int64_t pos = _playheadFrame.load(std::memory_order_acquire);
    bool reachedEnd = false;

    if (_srcActiveAtom.load(std::memory_order_acquire) && _srcResampler && (int32_t)frameCount <= 16384) {
        const int32_t maxStaging = (int32_t)(_srcOutStaging.size() / 2);
        while (_srcOutStagingFrames < (int32_t)frameCount) {
            const int64_t avail = std::max<int64_t>(0, total - pos);
            const int32_t pullReq = 256;
            const int32_t copyN = (int32_t)std::min<int64_t>(avail, pullReq);
            if (copyN > 0) {
                std::memcpy(_srcInScratch.data(), _pcmBuffer.data() + pos * 2, (size_t)(copyN * 2) * sizeof(float));
                pos += copyN;
                _playheadFrame.store(pos, std::memory_order_release);
            }
            if (copyN < pullReq) {
                std::memset(_srcInScratch.data() + copyN * 2, 0, (size_t)(pullReq - copyN) * 2 * sizeof(float));
                if (avail <= 0) reachedEnd = true;
            }
            const int32_t room = maxStaging - _srcOutStagingFrames;
            if (room <= 0) break;
            const int32_t prod = furina_src_process_interleaved(
                _srcResampler, _srcInScratch.data(), pullReq,
                _srcOutStaging.data() + _srcOutStagingFrames * 2, room
            );
            if (prod <= 0) break;
            _srcOutStagingFrames += prod;
            if (reachedEnd && _srcOutStagingFrames >= (int32_t)frameCount) break;
        }

        const int32_t outCopy = std::min<int32_t>((int32_t)frameCount, _srcOutStagingFrames);
        if (outCopy > 0) {
            std::memcpy(outBuffer, _srcOutStaging.data(), (size_t)(outCopy * 2) * sizeof(float));
            const int32_t rem = _srcOutStagingFrames - outCopy;
            if (rem > 0) {
                std::memmove(_srcOutStaging.data(), _srcOutStaging.data() + outCopy * 2, (size_t)(rem * 2) * sizeof(float));
            }
            _srcOutStagingFrames = rem;
        }
        if (outCopy < (int32_t)frameCount) {
            std::memset(outBuffer + outCopy * 2, 0, (size_t)((int32_t)frameCount - outCopy) * 2 * sizeof(float));
        }
        if (pos >= total && total > 0) reachedEnd = true;
    } else {
        const int64_t avail = std::max<int64_t>(0, total - pos);
        const int64_t toCopy = std::min<int64_t>(avail, (int64_t)frameCount);

        if (toCopy > 0) {
            std::memcpy(outBuffer, _pcmBuffer.data() + pos * 2, (size_t)(toCopy * 2) * sizeof(float));
            pos += toCopy;
            _playheadFrame.store(pos, std::memory_order_release);
        }
        if (toCopy < (int64_t)frameCount) {
            std::memset(outBuffer + toCopy * 2, 0, (size_t)((int64_t)frameCount - toCopy) * 2 * sizeof(float));
        }
        if (pos >= total && total > 0) reachedEnd = true;
    }

    const float vol = _volumeAtom.load(std::memory_order_acquire);
    if (vol != 1.0f) {
        for (UInt32 i = 0; i < frameCount * 2; ++i) {
            outBuffer[i] *= vol;
        }
    }

    if (_dsp) {
        furina_dsp_process_interleaved(_dsp, outBuffer, (int32_t)frameCount);
    }

    if (reachedEnd && total > 0 && !_endedNotified.exchange(true, std::memory_order_acq_rel)) {
        _playing.store(false, std::memory_order_release);
        void (^cb)(void) = self.onPlaybackEnded;
        if (cb) {
            dispatch_async(dispatch_get_main_queue(), cb);
        }
    }
}

- (NSArray<NSNumber *> *)readWaveformPeaksAtURL:(NSURL *)url bucketCount:(NSInteger)bucketCount {
    if (bucketCount <= 0) return @[];
    ExtAudioFileRef extFile = nullptr;
    if (ExtAudioFileOpenURL((__bridge CFURLRef)url, &extFile) != noErr || !extFile) {
        return @[];
    }
    AudioStreamBasicDescription fileFmt = {};
    UInt32 propSize = sizeof(fileFmt);
    ExtAudioFileGetProperty(extFile, kExtAudioFileProperty_FileDataFormat, &propSize, &fileFmt);
    double sr = fileFmt.mSampleRate > 0 ? fileFmt.mSampleRate : 48000.0;

    AudioStreamBasicDescription clientFmt = {};
    clientFmt.mSampleRate = sr;
    clientFmt.mFormatID = kAudioFormatLinearPCM;
    clientFmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    clientFmt.mBytesPerPacket = sizeof(float) * 2;
    clientFmt.mFramesPerPacket = 1;
    clientFmt.mBytesPerFrame = sizeof(float) * 2;
    clientFmt.mChannelsPerFrame = 2;
    clientFmt.mBitsPerChannel = 32;
    ExtAudioFileSetProperty(extFile, kExtAudioFileProperty_ClientDataFormat, sizeof(clientFmt), &clientFmt);

    std::vector<float> allSamples;
    constexpr UInt32 chunk = 16384;
    std::vector<float> scratch(chunk * 2);
    while (true) {
        AudioBufferList abl = {};
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = chunk * sizeof(float) * 2;
        abl.mBuffers[0].mData = scratch.data();
        UInt32 readFrames = chunk;
        if (ExtAudioFileRead(extFile, &readFrames, &abl) != noErr || readFrames == 0) break;
        allSamples.insert(allSamples.end(), scratch.begin(), scratch.begin() + readFrames * 2);
    }
    ExtAudioFileDispose(extFile);

    const size_t totalFrames = allSamples.size() / 2;
    if (totalFrames == 0) return @[];

    NSMutableArray<NSNumber *> *peaks = [NSMutableArray arrayWithCapacity:(NSUInteger)bucketCount];
    for (NSInteger b = 0; b < bucketCount; ++b) {
        size_t f0 = (size_t)((double)b / (double)bucketCount * (double)totalFrames);
        size_t f1 = std::max(f0 + 1, (size_t)((double)(b + 1) / (double)bucketCount * (double)totalFrames));
        f1 = std::min(f1, totalFrames);
        float maxPeak = 0.0f;
        for (size_t f = f0; f < f1; ++f) {
            float l = std::fabs(allSamples[f * 2]);
            float r = std::fabs(allSamples[f * 2 + 1]);
            maxPeak = std::max(maxPeak, std::max(l, r));
        }
        [peaks addObject:@(maxPeak)];
    }
    return peaks;
}

+ (NSCache<NSString *, FurinaAuditionEnvelope *> *)auditionEnvelopeCache {
    static NSCache<NSString *, FurinaAuditionEnvelope *> *cache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 24;
    });
    return cache;
}

- (nullable FurinaAuditionEnvelope *)computeAuditionEnvelopeAtURL:(NSURL *)url bucketCount:(NSInteger)bucketCount {
    if (!url || bucketCount <= 0) return nil;
    NSString *cacheKey = [NSString stringWithFormat:@"%@|%ld|spec2", url.path ?: @"", (long)bucketCount];
    FurinaAuditionEnvelope *cached = [[FurinaAudioEngineBridge auditionEnvelopeCache] objectForKey:cacheKey];
    if (cached) return cached;

    std::vector<float> pcm;
    double srcSr = 48000.0;
    if (!DecodeStereoPcmFromURL(url, pcm, srcSr, nullptr)) return nil;

    const int64_t totalFrames = (int64_t)(pcm.size() / 2);
    if (totalFrames <= 0) return nil;
    const int32_t sampleRate = std::max(8000, (int32_t)std::llround(srcSr));
    const int32_t buckets = (int32_t)bucketCount;

    std::vector<float> leftMin((size_t)buckets, 0.0f);
    std::vector<float> leftMax((size_t)buckets, 0.0f);
    std::vector<float> rightMin((size_t)buckets, 0.0f);
    std::vector<float> rightMax((size_t)buckets, 0.0f);
    std::vector<float> peak((size_t)buckets, 0.0f);
    std::vector<double> sumSq((size_t)buckets, 0.0);
    std::vector<int32_t> counts((size_t)buckets, 0);

    // Adobe Audition STFT Spectrogram setup (4-term Blackman-Harris window, perceptual log-frequency scale)
    constexpr int32_t specCols = 768;
    constexpr int32_t specBins = 80;
    constexpr int32_t fftN = 2048;
    constexpr int32_t fftMask = fftN - 1;
    constexpr int32_t halfN = fftN / 2;

    std::vector<float> win((size_t)fftN, 0.0f);
    for (int32_t i = 0; i < fftN; ++i) {
        constexpr double a0 = 0.35875, a1 = 0.48829, a2 = 0.14128, a3 = 0.01168;
        const double x = 2.0 * M_PI * (double)i / (double)(fftN - 1);
        win[(size_t)i] = (float)(a0 - a1 * std::cos(x) + a2 * std::cos(2.0 * x) - a3 * std::cos(3.0 * x));
    }

    const double f0 = 2600.0;
    const double fMax = std::min(22000.0, (double)sampleRate * 0.485);
    std::vector<int32_t> binStart((size_t)specBins);
    std::vector<int32_t> binEnd((size_t)specBins);
    std::vector<float> binCenterFrac((size_t)specBins);
    for (int32_t b = 0; b < specBins; ++b) {
        const double u0 = (double)b / (double)specBins;
        const double u1 = (double)(b + 1) / (double)specBins;
        const double uMid = ((double)b + 0.5) / (double)specBins;
        const double hz0 = f0 * (std::pow(1.0 + fMax / f0, u0) - 1.0);
        const double hz1 = f0 * (std::pow(1.0 + fMax / f0, u1) - 1.0);
        const double hzMid = f0 * (std::pow(1.0 + fMax / f0, uMid) - 1.0);
        binCenterFrac[(size_t)b] = (float)std::clamp(hzMid * fftN / (double)sampleRate, 1.0, (double)(halfN - 2));
        const int32_t k0 = (int32_t)std::floor(hz0 * fftN / (double)sampleRate);
        const int32_t k1 = (int32_t)std::ceil(hz1 * fftN / (double)sampleRate);
        binStart[(size_t)b] = std::clamp(k0, 1, halfN - 1);
        binEnd[(size_t)b] = std::clamp(std::max(k0 + 1, k1), 1, halfN);
    }

    FFTSetup fftSetup = vDSP_create_fftsetup(11, FFT_RADIX2);
    if (!fftSetup) return nil;

    std::vector<float> ringL((size_t)fftN, 0.0f);
    std::vector<float> ringR((size_t)fftN, 0.0f);
    std::vector<float> timeBuf((size_t)fftN, 0.0f);
    std::vector<float> realBuf((size_t)halfN, 0.0f);
    std::vector<float> imagBuf((size_t)halfN, 0.0f);
    std::vector<float> magBuf((size_t)halfN, 0.0f);
    std::vector<float> specMaxL((size_t)(specCols * specBins), 0.0f);
    std::vector<float> specMaxR((size_t)(specCols * specBins), 0.0f);

    const int32_t totalHops = specCols * 2;
    int64_t nextHopFrame = std::max<int64_t>(fftN, totalFrames / (totalHops * 2));
    int32_t currentHop = 0;
    const float normScale = 1.0f / ((float)fftN * 0.35875f); // Compensates vDSP_fft_zrip 2x scaling

    auto processHop = [&](int32_t colIdx, int64_t frameIndex) {
        const int32_t baseIdx = colIdx * specBins;
        const int32_t writePos = (int32_t)(frameIndex & fftMask);
        for (int chIdx = 0; chIdx < 2; ++chIdx) {
            const auto &ring = (chIdx == 0) ? ringL : ringR;
            auto &targetMax = (chIdx == 0) ? specMaxL : specMaxR;
            for (int32_t i = 0; i < fftN; ++i) {
                timeBuf[(size_t)i] = ring[(size_t)((writePos + i) & fftMask)] * win[(size_t)i];
            }
            DSPSplitComplex split{realBuf.data(), imagBuf.data()};
            vDSP_ctoz(reinterpret_cast<const DSPComplex *>(timeBuf.data()), 2, &split, 1, halfN);
            vDSP_fft_zrip(fftSetup, &split, 1, 11, FFT_FORWARD);
            vDSP_zvabs(&split, 1, magBuf.data(), 1, halfN);
            for (int32_t k = 1; k < halfN; ++k) {
                magBuf[(size_t)k] *= normScale;
            }
            for (int32_t b = 0; b < specBins; ++b) {
                const int32_t k0 = binStart[(size_t)b];
                const int32_t k1 = binEnd[(size_t)b];
                float m = 0.0f;
                if (k1 - k0 <= 2) {
                    const float kf = binCenterFrac[(size_t)b];
                    const int32_t ki = (int32_t)kf;
                    const float frac = kf - (float)ki;
                    m = magBuf[(size_t)ki] * (1.0f - frac) + magBuf[(size_t)(ki + 1)] * frac;
                    if (magBuf[(size_t)k0] > m) m = magBuf[(size_t)k0];
                } else {
                    for (int32_t k = k0; k < k1; ++k) {
                        if (magBuf[(size_t)k] > m) m = magBuf[(size_t)k];
                    }
                }
                if (!std::isfinite(m)) m = 0.0f;
                if (m > targetMax[(size_t)(baseIdx + b)]) {
                    targetMax[(size_t)(baseIdx + b)] = m;
                }
            }
        }
    };

    for (int64_t f = 0; f < totalFrames; ++f) {
        int32_t b = (int32_t)((f * buckets) / totalFrames);
        if (b < 0) b = 0;
        if (b >= buckets) b = buckets - 1;

        float l = pcm[(size_t)(f * 2)];
        float r = pcm[(size_t)(f * 2 + 1)];
        if (!std::isfinite(l)) l = 0.0f;
        if (!std::isfinite(r)) r = 0.0f;

        if (l < leftMin[(size_t)b]) leftMin[(size_t)b] = l;
        if (l > leftMax[(size_t)b]) leftMax[(size_t)b] = l;
        if (r < rightMin[(size_t)b]) rightMin[(size_t)b] = r;
        if (r > rightMax[(size_t)b]) rightMax[(size_t)b] = r;

        const float absMax = std::max(std::fabs(l), std::fabs(r));
        if (absMax > peak[(size_t)b]) peak[(size_t)b] = absMax;

        sumSq[(size_t)b] += 0.5 * (double)(l * l + r * r);
        counts[(size_t)b] += 1;

        const int32_t rIdx = (int32_t)(f & fftMask);
        ringL[(size_t)rIdx] = l;
        ringR[(size_t)rIdx] = r;

        if (currentHop < totalHops && (f + 1) >= nextHopFrame) {
            const int32_t colIdx = std::clamp(currentHop / 2, 0, specCols - 1);
            processHop(colIdx, f + 1);
            currentHop++;
            nextHopFrame = (int64_t)(((double)currentHop + 0.5) * (double)totalFrames / (double)totalHops);
        }
    }

    vDSP_destroy_fftsetup(fftSetup);

    NSMutableData *specLData = [NSMutableData dataWithLength:(NSUInteger)(specCols * specBins)];
    NSMutableData *specRData = [NSMutableData dataWithLength:(NSUInteger)(specCols * specBins)];
    uint8_t *specLBytes = (uint8_t *)specLData.mutableBytes;
    uint8_t *specRBytes = (uint8_t *)specRData.mutableBytes;
    for (int32_t idx = 0; idx < specCols * specBins; ++idx) {
        const float maxL = std::isfinite(specMaxL[(size_t)idx]) ? specMaxL[(size_t)idx] : 0.0f;
        const float maxR = std::isfinite(specMaxR[(size_t)idx]) ? specMaxR[(size_t)idx] : 0.0f;
        double dbL = 20.0 * std::log10(std::max(1e-6, (double)maxL));
        double dbR = 20.0 * std::log10(std::max(1e-6, (double)maxR));
        if (!std::isfinite(dbL)) dbL = -84.0;
        if (!std::isfinite(dbR)) dbR = -84.0;
        const int qL = (int)std::llround(std::clamp((dbL + 84.0) / 80.0, 0.0, 1.0) * 255.0);
        const int qR = (int)std::llround(std::clamp((dbR + 84.0) / 80.0, 0.0, 1.0) * 255.0);
        specLBytes[idx] = (uint8_t)std::clamp(qL, 0, 255);
        specRBytes[idx] = (uint8_t)std::clamp(qR, 0, 255);
    }

    NSMutableArray<NSNumber *> *lMinArr = [NSMutableArray arrayWithCapacity:(NSUInteger)buckets];
    NSMutableArray<NSNumber *> *lMaxArr = [NSMutableArray arrayWithCapacity:(NSUInteger)buckets];
    NSMutableArray<NSNumber *> *rMinArr = [NSMutableArray arrayWithCapacity:(NSUInteger)buckets];
    NSMutableArray<NSNumber *> *rMaxArr = [NSMutableArray arrayWithCapacity:(NSUInteger)buckets];
    NSMutableArray<NSNumber *> *peakArr = [NSMutableArray arrayWithCapacity:(NSUInteger)buckets];
    NSMutableArray<NSNumber *> *rmsArr = [NSMutableArray arrayWithCapacity:(NSUInteger)buckets];

    for (int32_t b = 0; b < buckets; ++b) {
        const float lm = std::isfinite(leftMin[(size_t)b]) ? std::clamp(leftMin[(size_t)b], -1.0f, 0.0f) : 0.0f;
        const float lx = std::isfinite(leftMax[(size_t)b]) ? std::clamp(leftMax[(size_t)b], 0.0f, 1.0f) : 0.0f;
        const float rm = std::isfinite(rightMin[(size_t)b]) ? std::clamp(rightMin[(size_t)b], -1.0f, 0.0f) : 0.0f;
        const float rx = std::isfinite(rightMax[(size_t)b]) ? std::clamp(rightMax[(size_t)b], 0.0f, 1.0f) : 0.0f;
        const float pk = std::isfinite(peak[(size_t)b]) ? std::clamp(peak[(size_t)b], 0.0f, 1.0f) : 0.0f;
        const double rmsVal = (counts[(size_t)b] > 0 && std::isfinite(sumSq[(size_t)b]))
            ? std::sqrt(std::max(0.0, sumSq[(size_t)b] / (double)counts[(size_t)b]))
            : 0.0;
        const float rv = std::isfinite(rmsVal) ? std::clamp((float)rmsVal, 0.0f, 1.0f) : 0.0f;

        [lMinArr addObject:@(lm)];
        [lMaxArr addObject:@(lx)];
        [rMinArr addObject:@(rm)];
        [rMaxArr addObject:@(rx)];
        [peakArr addObject:@(pk)];
        [rmsArr addObject:@(rv)];
    }

    FurinaAuditionEnvelope *env = [[FurinaAuditionEnvelope alloc] init];
    env.leftMin = lMinArr;
    env.leftMax = lMaxArr;
    env.rightMin = rMinArr;
    env.rightMax = rMaxArr;
    env.peak = peakArr;
    env.rms = rmsArr;
    env.specCols = specCols;
    env.specBins = specBins;
    env.sampleRate = sampleRate;
    env.specLeftBase64 = [specLData base64EncodedStringWithOptions:0];
    env.specRightBase64 = [specRData base64EncodedStringWithOptions:0];

    [[FurinaAudioEngineBridge auditionEnvelopeCache] setObject:env forKey:cacheKey];
    return env;
}

- (BOOL)exportWavFromURL:(NSURL *)sourceURL
                   toURL:(NSURL *)destURL
            startSeconds:(double)startSec
              endSeconds:(double)endSec
           fadeInSeconds:(double)fadeInSec
          fadeOutSeconds:(double)fadeOutSec
               normalize:(BOOL)normalize
                applyDsp:(BOOL)applyDsp
                   error:(NSError **)error {
    ExtAudioFileRef inFile = nullptr;
    OSStatus status = ExtAudioFileOpenURL((__bridge CFURLRef)sourceURL, &inFile);
    if (status != noErr || !inFile) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        return NO;
    }

    AudioStreamBasicDescription fileFmt = {};
    UInt32 propSize = sizeof(fileFmt);
    ExtAudioFileGetProperty(inFile, kExtAudioFileProperty_FileDataFormat, &propSize, &fileFmt);
    double sr = fileFmt.mSampleRate > 0 ? fileFmt.mSampleRate : 48000.0;

    AudioStreamBasicDescription clientFmt = {};
    clientFmt.mSampleRate = sr;
    clientFmt.mFormatID = kAudioFormatLinearPCM;
    clientFmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    clientFmt.mBytesPerPacket = sizeof(float) * 2;
    clientFmt.mFramesPerPacket = 1;
    clientFmt.mBytesPerFrame = sizeof(float) * 2;
    clientFmt.mChannelsPerFrame = 2;
    clientFmt.mBitsPerChannel = 32;
    ExtAudioFileSetProperty(inFile, kExtAudioFileProperty_ClientDataFormat, sizeof(clientFmt), &clientFmt);

    std::vector<float> pcm;
    constexpr UInt32 chunk = 16384;
    std::vector<float> scratch(chunk * 2);
    while (true) {
        AudioBufferList abl = {};
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = chunk * sizeof(float) * 2;
        abl.mBuffers[0].mData = scratch.data();
        UInt32 readFrames = chunk;
        if (ExtAudioFileRead(inFile, &readFrames, &abl) != noErr || readFrames == 0) break;
        pcm.insert(pcm.end(), scratch.begin(), scratch.begin() + readFrames * 2);
    }
    ExtAudioFileDispose(inFile);

    const int64_t totalFrames = (int64_t)(pcm.size() / 2);
    if (totalFrames <= 0) return NO;

    int64_t sFrame = std::clamp((int64_t)(startSec * sr), (int64_t)0, totalFrames - 1);
    int64_t eFrame = (endSec > startSec) ? std::clamp((int64_t)(endSec * sr), sFrame + 1, totalFrames) : totalFrames;
    int64_t outFrames = eFrame - sFrame;

    std::vector<float> outPcm(pcm.begin() + sFrame * 2, pcm.begin() + eFrame * 2);

    if (applyDsp && _dsp) {
        furina_dsp_process_interleaved(_dsp, outPcm.data(), (int32_t)outFrames);
    }

    const int64_t fadeInFrames = std::min(outFrames, (int64_t)std::max(0.0, fadeInSec * sr));
    for (int64_t i = 0; i < fadeInFrames; ++i) {
        float g = (float)i / (float)std::max<int64_t>(1, fadeInFrames);
        outPcm[i * 2] *= g;
        outPcm[i * 2 + 1] *= g;
    }
    const int64_t fadeOutFrames = std::min(outFrames, (int64_t)std::max(0.0, fadeOutSec * sr));
    for (int64_t i = 0; i < fadeOutFrames; ++i) {
        float g = (float)i / (float)std::max<int64_t>(1, fadeOutFrames);
        int64_t idx = outFrames - 1 - i;
        outPcm[idx * 2] *= g;
        outPcm[idx * 2 + 1] *= g;
    }

    if (normalize) {
        float maxPeak = 0.0f;
        for (float v : outPcm) maxPeak = std::max(maxPeak, std::fabs(v));
        if (maxPeak > 1e-6f) {
            float scale = 0.9885f / maxPeak;
            for (float &v : outPcm) v *= scale;
        }
    }

    AudioStreamBasicDescription outFileFmt = {};
    outFileFmt.mSampleRate = sr;
    outFileFmt.mFormatID = kAudioFormatLinearPCM;
    outFileFmt.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked;
    outFileFmt.mBytesPerPacket = sizeof(int16_t) * 2;
    outFileFmt.mFramesPerPacket = 1;
    outFileFmt.mBytesPerFrame = sizeof(int16_t) * 2;
    outFileFmt.mChannelsPerFrame = 2;
    outFileFmt.mBitsPerChannel = 16;

    ExtAudioFileRef outFile = nullptr;
    status = ExtAudioFileCreateWithURL((__bridge CFURLRef)destURL, kAudioFileWAVEType, &outFileFmt, nullptr, kAudioFileFlags_EraseFile, &outFile);
    if (status != noErr || !outFile) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        return NO;
    }
    ExtAudioFileSetProperty(outFile, kExtAudioFileProperty_ClientDataFormat, sizeof(clientFmt), &clientFmt);

    int64_t written = 0;
    while (written < outFrames) {
        UInt32 batch = (UInt32)std::min<int64_t>(16384, outFrames - written);
        AudioBufferList abl = {};
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = batch * sizeof(float) * 2;
        abl.mBuffers[0].mData = outPcm.data() + written * 2;
        status = ExtAudioFileWrite(outFile, batch, &abl);
        if (status != noErr) break;
        written += batch;
    }
    ExtAudioFileDispose(outFile);
    return status == noErr;
}

static BOOL DecodeStereoPcmFromURL(NSURL *url, std::vector<float> &outPcm, double &outSampleRate, NSError **error) {
    ExtAudioFileRef inFile = nullptr;
    OSStatus status = ExtAudioFileOpenURL((__bridge CFURLRef)url, &inFile);
    if (status != noErr || !inFile) {
        if (error) *error = [NSError errorWithDomain:NSOSStatusErrorDomain code:status userInfo:nil];
        return NO;
    }
    AudioStreamBasicDescription fileFmt = {};
    UInt32 propSize = sizeof(fileFmt);
    ExtAudioFileGetProperty(inFile, kExtAudioFileProperty_FileDataFormat, &propSize, &fileFmt);
    double sr = fileFmt.mSampleRate > 0 ? fileFmt.mSampleRate : 44100.0;
    outSampleRate = sr;

    AudioStreamBasicDescription clientFmt = {};
    clientFmt.mSampleRate = sr;
    clientFmt.mFormatID = kAudioFormatLinearPCM;
    clientFmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    clientFmt.mBytesPerPacket = sizeof(float) * 2;
    clientFmt.mFramesPerPacket = 1;
    clientFmt.mBytesPerFrame = sizeof(float) * 2;
    clientFmt.mChannelsPerFrame = 2;
    clientFmt.mBitsPerChannel = 32;
    ExtAudioFileSetProperty(inFile, kExtAudioFileProperty_ClientDataFormat, sizeof(clientFmt), &clientFmt);

    outPcm.clear();
    constexpr UInt32 chunk = 16384;
    std::vector<float> scratch(chunk * 2);
    while (true) {
        AudioBufferList abl = {};
        abl.mNumberBuffers = 1;
        abl.mBuffers[0].mNumberChannels = 2;
        abl.mBuffers[0].mDataByteSize = chunk * sizeof(float) * 2;
        abl.mBuffers[0].mData = scratch.data();
        UInt32 readFrames = chunk;
        if (ExtAudioFileRead(inFile, &readFrames, &abl) != noErr || readFrames == 0) break;
        outPcm.insert(outPcm.end(), scratch.begin(), scratch.begin() + readFrames * 2);
    }
    ExtAudioFileDispose(inFile);
    return !outPcm.empty();
}

- (BOOL)loadRoomIRFromURL:(NSURL *)url tapCountOut:(int32_t *)tapCountOut error:(NSError **)error {
    std::vector<float> pcm;
    double irSr = 48000.0;
    if (!DecodeStereoPcmFromURL(url, pcm, irSr, error)) return NO;

    const int32_t frames = (int32_t)std::min<size_t>(pcm.size() / 2, 16384);
    std::vector<float> left((size_t)frames), right((size_t)frames);
    for (int32_t i = 0; i < frames; ++i) {
        left[(size_t)i] = pcm[(size_t)(i * 2)];
        right[(size_t)i] = pcm[(size_t)(i * 2 + 1)];
    }
    BOOL ok = furina_dsp_load_room_ir(_dsp, left.data(), right.data(), frames, (int32_t)irSr);
    if (tapCountOut) {
        FurinaInsightSnapshot snap = {};
        furina_dsp_get_insight_snapshot(_dsp, &snap);
        *tapCountOut = snap.roomIrTaps;
    }
    return ok;
}

- (BOOL)exportDsfFromURL:(NSURL *)sourceURL
                   toURL:(NSURL *)destURL
               configPtr:(const FurinaDspConfig *)config
                   error:(NSError **)error {
    std::vector<float> pcm;
    double srcSr = 44100.0;
    if (!DecodeStereoPcmFromURL(sourceURL, pcm, srcSr, error)) return NO;

    const int32_t inputFrames = (int32_t)(pcm.size() / 2);
    const int32_t osr = (config && (config->sdmTargetDsdRate == 64 || config->sdmTargetDsdRate == 128 || config->sdmTargetDsdRate == 256 || config->sdmTargetDsdRate == 512))
        ? config->sdmTargetDsdRate : 64;
    const double baseRate = ((int64_t)srcSr % 48000 == 0) ? 48000.0 : 44100.0;
    const uint32_t dsdRateHz = (uint32_t)(baseRate * (double)osr);

    const double estSeconds = (double)inputFrames / std::max(8000.0, srcSr);
    const int32_t estBytesPerCh = (int32_t)std::ceil((estSeconds * (double)dsdRateHz) / 8.0) + 4096;
    std::vector<uint8_t> bytesL((size_t)estBytesPerCh, 0), bytesR((size_t)estBytesPerCh, 0);
    int32_t totalBitsPerCh = 0;

    FurinaDspConfig localCfg = {};
    if (config) localCfg = *config;
    else furina_dsp_default_config(&localCfg, (int32_t)srcSr);

    const int32_t rawBytesPerCh = furina_sdm_encode_pcm_to_dsd_bytes(
        &localCfg, pcm.data(), inputFrames, (int32_t)srcSr,
        bytesL.data(), bytesR.data(), estBytesPerCh, &totalBitsPerCh
    );
    if (rawBytesPerCh <= 0) return NO;

    constexpr uint32_t kBlockSize = 4096;
    const uint32_t blockCount = ((uint32_t)rawBytesPerCh + kBlockSize - 1) / kBlockSize;
    const uint64_t dataPayloadSize = (uint64_t)blockCount * kBlockSize * 2ULL;
    const uint64_t dataChunkSize = 12ULL + dataPayloadSize;
    const uint64_t totalFileSize = 28ULL + 52ULL + dataChunkSize;

    FILE *f = std::fopen(destURL.fileSystemRepresentation, "wb");
    if (!f) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }

    auto writeU32 = [&](uint32_t v) { std::fwrite(&v, 4, 1, f); };
    auto writeU64 = [&](uint64_t v) { std::fwrite(&v, 8, 1, f); };

    // "DSD " chunk (28 bytes)
    std::fwrite("DSD ", 1, 4, f);
    writeU64(28ULL);
    writeU64(totalFileSize);
    writeU64(0ULL); // no ID3v2 pointer

    // "fmt " chunk (52 bytes)
    std::fwrite("fmt ", 1, 4, f);
    writeU64(52ULL);
    writeU32(1);          // format version 1
    writeU32(0);          // format ID 0 (DSD raw)
    writeU32(2);          // channel type: 2 = stereo
    writeU32(2);          // channel num: 2
    writeU32(dsdRateHz);  // sampling frequency
    writeU32(1);          // bits per sample (1 = LSB first in DSF)
    writeU64((uint64_t)totalBitsPerCh); // sample count (bits per channel)
    writeU32(kBlockSize); // block size per channel
    writeU32(0);          // reserved

    // "data" chunk (12 bytes header + interleaved channel blocks)
    std::fwrite("data", 1, 4, f);
    writeU64(dataChunkSize);

    std::vector<uint8_t> padBlock(kBlockSize, 0x69); // DSF idle mute byte
    for (uint32_t b = 0; b < blockCount; ++b) {
        const size_t offset = (size_t)b * kBlockSize;
        const size_t avail = offset < (size_t)rawBytesPerCh ? std::min<size_t>(kBlockSize, (size_t)rawBytesPerCh - offset) : 0;
        std::fill(padBlock.begin(), padBlock.end(), 0x69);
        if (avail > 0) std::memcpy(padBlock.data(), bytesL.data() + offset, avail);
        std::fwrite(padBlock.data(), 1, kBlockSize, f);

        std::fill(padBlock.begin(), padBlock.end(), 0x69);
        if (avail > 0) std::memcpy(padBlock.data(), bytesR.data() + offset, avail);
        std::fwrite(padBlock.data(), 1, kBlockSize, f);
    }

    std::fclose(f);
    return YES;
}

- (BOOL)exportDopWavFromURL:(NSURL *)sourceURL
                      toURL:(NSURL *)destURL
                  configPtr:(const FurinaDspConfig *)config
                      error:(NSError **)error {
    std::vector<float> pcm;
    double srcSr = 44100.0;
    if (!DecodeStereoPcmFromURL(sourceURL, pcm, srcSr, error)) return NO;

    const int32_t inputFrames = (int32_t)(pcm.size() / 2);
    const int32_t osr = (config && (config->sdmTargetDsdRate == 64 || config->sdmTargetDsdRate == 128))
        ? config->sdmTargetDsdRate : 64; // DoP over standard PCM rates up to 352.8k (DSD128)
    const double baseRate = ((int64_t)srcSr % 48000 == 0) ? 48000.0 : 44100.0;
    const uint32_t dopPcmRate = (uint32_t)((baseRate * (double)osr) / 16.0);
    const uint32_t dsdRateHz = (uint32_t)(baseRate * (double)osr);

    const double estSeconds = (double)inputFrames / std::max(8000.0, srcSr);
    const int32_t estBytesPerCh = (int32_t)std::ceil((estSeconds * (double)dsdRateHz) / 8.0) + 4096;
    std::vector<uint8_t> bytesL((size_t)estBytesPerCh, 0), bytesR((size_t)estBytesPerCh, 0);
    int32_t totalBits = 0;

    FurinaDspConfig localCfg = {};
    if (config) localCfg = *config;
    else furina_dsp_default_config(&localCfg, (int32_t)srcSr);

    const int32_t rawBytesPerCh = furina_sdm_encode_pcm_to_dsd_bytes(
        &localCfg, pcm.data(), inputFrames, (int32_t)srcSr,
        bytesL.data(), bytesR.data(), estBytesPerCh, &totalBits
    );
    const int32_t dopFrames = rawBytesPerCh / 2;
    if (dopFrames <= 0) return NO;

    // 24-bit stereo WAV container with standard 0x05 / 0xFA DoP markers in MSB byte
    const uint32_t dataSize = (uint32_t)(dopFrames * 2 * 3);
    const uint32_t riffSize = 36u + dataSize;
    FILE *f = std::fopen(destURL.fileSystemRepresentation, "wb");
    if (!f) {
        if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno userInfo:nil];
        return NO;
    }

    auto writeU16 = [&](uint16_t v) { std::fwrite(&v, 2, 1, f); };
    auto writeU32 = [&](uint32_t v) { std::fwrite(&v, 4, 1, f); };

    std::fwrite("RIFF", 1, 4, f);
    writeU32(riffSize);
    std::fwrite("WAVEfmt ", 1, 8, f);
    writeU32(16);               // PCM chunk size
    writeU16(1);                // PCM format
    writeU16(2);                // 2 channels
    writeU32(dopPcmRate);       // e.g. 176400 Hz for DSD64 DoP
    writeU32(dopPcmRate * 6u);  // byte rate
    writeU16(6);                // block align (2 * 3 bytes)
    writeU16(24);               // 24-bit DoP
    std::fwrite("data", 1, 4, f);
    writeU32(dataSize);

    // Reverse LSB bits in each DSF byte to MSB-first DoP payload
    auto bitReverse = [](uint8_t b) -> uint8_t {
        b = (uint8_t)(((b & 0xF0u) >> 4) | ((b & 0x0Fu) << 4));
        b = (uint8_t)(((b & 0xCCu) >> 2) | ((b & 0x33u) << 2));
        b = (uint8_t)(((b & 0xAAu) >> 1) | ((b & 0x55u) << 1));
        return b;
    };

    for (int32_t i = 0; i < dopFrames; ++i) {
        const uint8_t marker = (i % 2 == 0) ? 0x05 : 0xFA;
        uint8_t pktL[3] = { bitReverse(bytesL[(size_t)(i * 2 + 1)]), bitReverse(bytesL[(size_t)(i * 2)]), marker };
        uint8_t pktR[3] = { bitReverse(bytesR[(size_t)(i * 2 + 1)]), bitReverse(bytesR[(size_t)(i * 2)]), marker };
        std::fwrite(pktL, 1, 3, f);
        std::fwrite(pktR, 1, 3, f);
    }

    std::fclose(f);
    return YES;
}

@end

static OSStatus FurinaRenderCallback(
    void *inRefCon,
    AudioUnitRenderActionFlags *ioActionFlags,
    const AudioTimeStamp *inTimeStamp,
    UInt32 inBusNumber,
    UInt32 inNumberFrames,
    AudioBufferList *ioData
) {
    (void)ioActionFlags;
    (void)inTimeStamp;
    (void)inBusNumber;
    FurinaAudioEngineBridge *bridge = (__bridge FurinaAudioEngineBridge *)inRefCon;
    if (!bridge || !ioData || ioData->mNumberBuffers == 0) {
        return noErr;
    }
    float *outBuf = (float *)ioData->mBuffers[0].mData;
    if (outBuf) {
        [bridge renderFrames:inNumberFrames intoBuffer:outBuf];
    }
    return noErr;
}
