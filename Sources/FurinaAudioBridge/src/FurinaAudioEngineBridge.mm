#import "FurinaAudioEngineBridge.h"
#import <AudioToolbox/AudioToolbox.h>
#import <AudioUnit/AudioUnit.h>
#import <Accelerate/Accelerate.h>
#import <MediaToolbox/MediaToolbox.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <os/lock.h>
#include <atomic>
#include <vector>
#include <algorithm>
#include <cmath>
#include <cstring>

@implementation FurinaAudioDeviceInfo
@end

@implementation FurinaAuditionEnvelope
@end

@interface FurinaTapHolder : NSObject
@property (nonatomic, weak) FurinaAudioEngineBridge *bridge;
@end

@implementation FurinaTapHolder
@end

@interface FurinaAudioEngineBridge () {
@public
    FurinaDspEngine *_dsp;
    os_unfair_lock _renderLock;
    std::atomic<bool> _bridgeAlive;
@private
    FurinaSrcResampler *_srcResampler;
    AudioComponentInstance _outputUnit;
    AudioComponentInstance _timePitchUnit;
    double _timePitchRate;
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
    std::atomic<float> _playbackRateAtom;
    std::atomic<float> _pitchSemitonesAtom;
    std::atomic<bool> _crossfadeEnabledAtom;
    std::atomic<float> _fadeDurationAtom;
    std::atomic<float> _fadeTargetAtom;
    float _fadeGain;
    double _tpSamplePos;
    std::vector<float> _tpInScratch;
    std::vector<float> _tpOutL;
    std::vector<float> _tpOutR;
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

    // Independent Audio Editor state & isolated AVAudioEngine preview
    std::vector<float> _editorPcmBuffer;
    std::vector<std::vector<float>> _editorUndoStack;
    std::vector<std::vector<float>> _editorRedoStack;
    double _editorSampleRate;
    int32_t _editorChannels;
    std::atomic<int64_t> _editorTotalFrames;
    std::atomic<int64_t> _editorPlayheadFrame;
    std::atomic<bool> _editorPlaying;
    std::atomic<bool> _editorInsightDirty;
    FurinaDspEngine *_editorDsp;
    os_unfair_lock _editorRenderLock;
    std::vector<float> _editorPreviewScratch;
    AVAudioEngine *_editorAudioEngine;
    AVAudioSourceNode *_editorSourceNode;
    AVAudioUnitTimePitch *_editorTimePitch;
    double _editorEngineSampleRate;
}
@end

static BOOL DecodeStereoPcmFromURL(NSURL *url, std::vector<float> &outPcm, double &outSampleRate, int32_t *outChannels, NSError **error);
static BOOL WriteStereoWavToURL(NSURL *destURL, const std::vector<float> &pcm, double sr, NSError **error);
static FurinaAuditionEnvelope *ComputeAuditionEnvelopeFromPcm(const std::vector<float> &pcm, double srcSr, NSInteger bucketCount);

static OSStatus FurinaRenderCallback(
    void *inRefCon,
    AudioUnitRenderActionFlags *ioActionFlags,
    const AudioTimeStamp *inTimeStamp,
    UInt32 inBusNumber,
    UInt32 inNumberFrames,
    AudioBufferList *ioData
);

static OSStatus FurinaTimePitchInputCallback(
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
        _timePitchUnit = nullptr;
        _timePitchRate = 0.0;
        _activeDeviceID = kAudioObjectUnknown;
        _hogModeAcquired = NO;
        _hogPid = -1;
        _totalFrames.store(0);
        _playheadFrame.store(0);
        _playing.store(false);
        _endedNotified.store(false);
        _volumeAtom.store(0.85f);
        _volume = 0.85f;
        _playbackRateAtom.store(1.0f);
        _playbackRate = 1.0f;
        _pitchSemitonesAtom.store(0.0f);
        _pitchSemitones = 0.0f;
        _crossfadeEnabledAtom.store(false);
        _crossfadeEnabled = NO;
        _fadeDurationAtom.store(0.65f);
        _fadeDurationSeconds = 0.65f;
        _fadeTargetAtom.store(1.0f);
        _fadeGain = 1.0f;
        _tpSamplePos = 0.0;
        _tpInScratch.assign(32768 * 2, 0.0f);
        _tpOutL.assign(32768, 0.0f);
        _tpOutR.assign(32768, 0.0f);
        _sleepAssertionID = 0;
        _hasSleepAssertion = NO;
        _renderLock = OS_UNFAIR_LOCK_INIT;
        _bridgeAlive.store(true, std::memory_order_release);

        _editorSampleRate = 48000.0;
        _editorChannels = 2;
        _editorTotalFrames.store(0);
        _editorPlayheadFrame.store(0);
        _editorPlaying.store(false);
        _editorInsightDirty.store(false);
        _editorDsp = furina_dsp_create(48000);
        _editorRenderLock = OS_UNFAIR_LOCK_INIT;
        _editorPreviewScratch.assign(16384 * 2, 0.0f);
        _editorEngineSampleRate = 0.0;
    }
    return self;
}

- (void)dealloc {
    _bridgeAlive.store(false, std::memory_order_release);
    [self editorStopPreview];
    if (_editorAudioEngine) {
        [_editorAudioEngine stop];
        _editorAudioEngine = nil;
        _editorSourceNode = nil;
        _editorTimePitch = nil;
    }
    os_unfair_lock_lock(&_editorRenderLock);
    _editorPcmBuffer.clear();
    _editorUndoStack.clear();
    _editorRedoStack.clear();
    if (_editorDsp) {
        furina_dsp_destroy(_editorDsp);
        _editorDsp = nullptr;
    }
    os_unfair_lock_unlock(&_editorRenderLock);

    [self stop];
    [self teardownAudioUnit];
    os_unfair_lock_lock(&_renderLock);
    _pcmBuffer.clear();
    if (_srcResampler) {
        furina_src_destroy(_srcResampler);
        _srcResampler = nullptr;
    }
    if (_dsp) {
        furina_dsp_destroy(_dsp);
        _dsp = nullptr;
    }
    os_unfair_lock_unlock(&_renderLock);
    [self setKeepAwake:NO];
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

- (void)teardownTimePitchUnit {
    if (_timePitchUnit) {
        AURenderCallbackStruct nullCb = {};
        AudioUnitSetProperty(_timePitchUnit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &nullCb, sizeof(nullCb));
        AudioUnitUninitialize(_timePitchUnit);
        AudioComponentInstanceDispose(_timePitchUnit);
        _timePitchUnit = nullptr;
        _timePitchRate = 0.0;
    }
}

- (void)setupTimePitchWithSampleRate:(double)sampleRate {
    if (sampleRate <= 0) return;
    if (_timePitchUnit && std::fabs(_timePitchRate - sampleRate) < 1.0) return;
    [self teardownTimePitchUnit];

    AudioComponentDescription desc = {};
    desc.componentType = kAudioUnitType_FormatConverter;
    desc.componentSubType = kAudioUnitSubType_NewTimePitch;
    desc.componentManufacturer = kAudioUnitManufacturer_Apple;
    AudioComponent comp = AudioComponentFindNext(nullptr, &desc);
    if (!comp) return;
    AudioComponentInstance unit = nullptr;
    if (AudioComponentInstanceNew(comp, &unit) != noErr || !unit) return;

    AudioStreamBasicDescription asbd = {};
    asbd.mSampleRate = sampleRate;
    asbd.mFormatID = kAudioFormatLinearPCM;
    asbd.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved;
    asbd.mBytesPerPacket = sizeof(float);
    asbd.mFramesPerPacket = 1;
    asbd.mBytesPerFrame = sizeof(float);
    asbd.mChannelsPerFrame = 2;
    asbd.mBitsPerChannel = 32;

    if (AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &asbd, sizeof(asbd)) != noErr ||
        AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &asbd, sizeof(asbd)) != noErr) {
        AudioComponentInstanceDispose(unit);
        return;
    }

    AURenderCallbackStruct cb = {};
    cb.inputProc = FurinaTimePitchInputCallback;
    cb.inputProcRefCon = (__bridge void *)self;
    if (AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &cb, sizeof(cb)) != noErr ||
        AudioUnitInitialize(unit) != noErr) {
        AudioComponentInstanceDispose(unit);
        return;
    }

    _timePitchUnit = unit;
    _timePitchRate = sampleRate;
    AudioUnitSetParameter(unit, kNewTimePitchParam_Rate, kAudioUnitScope_Global, 0, _playbackRateAtom.load(std::memory_order_acquire), 0);
    AudioUnitSetParameter(unit, kNewTimePitchParam_Pitch, kAudioUnitScope_Global, 0, _pitchSemitonesAtom.load(std::memory_order_acquire) * 100.0f, 0);
}

- (void)teardownAudioUnit {
    _playing.store(false, std::memory_order_release);
    if (_outputUnit) {
        AudioOutputUnitStop(_outputUnit);
        AURenderCallbackStruct nullCb = {};
        AudioUnitSetProperty(_outputUnit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &nullCb, sizeof(nullCb));
        AudioUnitUninitialize(_outputUnit);
        AudioComponentInstanceDispose(_outputUnit);
        _outputUnit = nullptr;
    }
    [self teardownTimePitchUnit];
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

    [self setupTimePitchWithSampleRate:sampleRate];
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

    os_unfair_lock_lock(&_renderLock);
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
    os_unfair_lock_unlock(&_renderLock);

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

- (void)setPlaybackRate:(float)playbackRate {
    float clamped = std::clamp(playbackRate, 0.5f, 2.0f);
    _playbackRate = clamped;
    _playbackRateAtom.store(clamped, std::memory_order_release);
    if (_timePitchUnit) {
        AudioUnitSetParameter(_timePitchUnit, kNewTimePitchParam_Rate, kAudioUnitScope_Global, 0, clamped, 0);
    }
}

- (void)setPitchSemitones:(float)pitchSemitones {
    float clamped = std::clamp(pitchSemitones, -12.0f, 12.0f);
    _pitchSemitones = clamped;
    _pitchSemitonesAtom.store(clamped, std::memory_order_release);
    if (_timePitchUnit) {
        AudioUnitSetParameter(_timePitchUnit, kNewTimePitchParam_Pitch, kAudioUnitScope_Global, 0, clamped * 100.0f, 0);
    }
}

- (void)setCrossfadeEnabled:(BOOL)crossfadeEnabled {
    _crossfadeEnabled = crossfadeEnabled;
    _crossfadeEnabledAtom.store(crossfadeEnabled == YES, std::memory_order_release);
}

- (void)setFadeDurationSeconds:(float)fadeDurationSeconds {
    float clamped = std::clamp(fadeDurationSeconds, 0.15f, 4.0f);
    _fadeDurationSeconds = clamped;
    _fadeDurationAtom.store(clamped, std::memory_order_release);
}

- (BOOL)play {
    if (!_outputUnit || _totalFrames.load(std::memory_order_acquire) == 0) {
        return NO;
    }
    _fadeTargetAtom.store(1.0f, std::memory_order_release);
    _fadeGain = _crossfadeEnabledAtom.load(std::memory_order_acquire) ? 0.0f : 1.0f;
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

- (void)pauseWithFadeOutCompletion:(void (^)(void))completion {
    if (!_playing.load(std::memory_order_acquire) || !_crossfadeEnabledAtom.load(std::memory_order_acquire)) {
        [self pause];
        if (completion) completion();
        return;
    }
    _fadeTargetAtom.store(0.0f, std::memory_order_release);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.38 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [self pause];
        self->_fadeTargetAtom.store(1.0f, std::memory_order_release);
        self->_fadeGain = 1.0f;
        if (completion) completion();
    });
}

- (void)stop {
    _playing.store(false, std::memory_order_release);
    if (_outputUnit) {
        AudioOutputUnitStop(_outputUnit);
    }
    _playheadFrame.store(0, std::memory_order_release);
    _fadeTargetAtom.store(1.0f, std::memory_order_release);
    _fadeGain = 1.0f;
    if (_timePitchUnit) {
        AudioUnitReset(_timePitchUnit, kAudioUnitScope_Global, 0);
    }
}

- (void)seekToSeconds:(double)seconds {
    int64_t total = _totalFrames.load(std::memory_order_acquire);
    int64_t target = (int64_t)std::clamp(seconds * _sampleRate, 0.0, (double)total);
    _playheadFrame.store(target, std::memory_order_release);
    _endedNotified.store(false, std::memory_order_release);
    _srcOutStagingFrames = 0;
    if (_srcResampler) furina_src_reset(_srcResampler);
    if (_timePitchUnit) AudioUnitReset(_timePitchUnit, kAudioUnitScope_Global, 0);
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

- (BOOL)pullSourceFrames:(UInt32)frameCount intoInterleaved:(float *)outBuffer {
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
    return reachedEnd ? YES : NO;
}

- (void)provideTimePitchInput:(UInt32)frameCount bufferList:(AudioBufferList *)ioData {
    if (!_bridgeAlive.load(std::memory_order_acquire) || !ioData || ioData->mNumberBuffers == 0) {
        return;
    }
    const UInt32 safeFrames = std::min<UInt32>(frameCount, (UInt32)(_tpInScratch.size() / 2));
    [self pullSourceFrames:safeFrames intoInterleaved:_tpInScratch.data()];
    float *outL = (float *)ioData->mBuffers[0].mData;
    float *outR = (ioData->mNumberBuffers > 1) ? (float *)ioData->mBuffers[1].mData : nullptr;
    for (UInt32 i = 0; i < safeFrames; ++i) {
        if (outL) outL[i] = _tpInScratch[i * 2];
        if (outR) outR[i] = _tpInScratch[i * 2 + 1];
    }
    for (UInt32 i = safeFrames; i < frameCount; ++i) {
        if (outL) outL[i] = 0.0f;
        if (outR) outR[i] = 0.0f;
    }
}

- (void)renderFrames:(UInt32)frameCount intoBuffer:(float *)outBuffer {
    if (!outBuffer || frameCount == 0) return;
    if (!_bridgeAlive.load(std::memory_order_acquire) || !_playing.load(std::memory_order_acquire)) {
        std::memset(outBuffer, 0, frameCount * 2 * sizeof(float));
        return;
    }
    if (!os_unfair_lock_trylock(&_renderLock)) {
        std::memset(outBuffer, 0, frameCount * 2 * sizeof(float));
        return;
    }

    if (_pcmBuffer.empty() || !_playing.load(std::memory_order_acquire)) {
        os_unfair_lock_unlock(&_renderLock);
        std::memset(outBuffer, 0, frameCount * 2 * sizeof(float));
        return;
    }

    const int64_t total = _totalFrames.load(std::memory_order_acquire);
    const float reqRate = _playbackRateAtom.load(std::memory_order_acquire);
    const float reqPitch = _pitchSemitonesAtom.load(std::memory_order_acquire);
    const bool useTimePitch = (_timePitchUnit != nullptr) && (std::fabs(reqRate - 1.0f) > 0.005f || std::fabs(reqPitch) > 0.05f) && frameCount <= _tpOutL.size();

    bool reachedEnd = false;
    if (useTimePitch) {
        AudioUnitRenderActionFlags tpFlags = 0;
        AudioTimeStamp ts = {};
        ts.mFlags = kAudioTimeStampSampleTimeValid;
        ts.mSampleTime = _tpSamplePos;
        _tpSamplePos += (double)frameCount;

        AudioBufferList abl = {};
        abl.mNumberBuffers = 2;
        abl.mBuffers[0].mNumberChannels = 1;
        abl.mBuffers[0].mDataByteSize = frameCount * sizeof(float);
        abl.mBuffers[0].mData = _tpOutL.data();
        abl.mBuffers[1].mNumberChannels = 1;
        abl.mBuffers[1].mDataByteSize = frameCount * sizeof(float);
        abl.mBuffers[1].mData = _tpOutR.data();

        OSStatus tpStatus = AudioUnitRender(_timePitchUnit, &tpFlags, &ts, 0, frameCount, &abl);
        if (tpStatus == noErr) {
            for (UInt32 i = 0; i < frameCount; ++i) {
                outBuffer[i * 2] = _tpOutL[i];
                outBuffer[i * 2 + 1] = _tpOutR[i];
            }
            if (_playheadFrame.load(std::memory_order_acquire) >= total && total > 0) {
                reachedEnd = true;
            }
        } else {
            UInt32 done = 0;
            while (done < frameCount) {
                UInt32 chunk = std::min<UInt32>(frameCount - done, 16384u);
                if ([self pullSourceFrames:chunk intoInterleaved:outBuffer + done * 2] == YES) reachedEnd = true;
                done += chunk;
            }
        }
    } else {
        UInt32 done = 0;
        while (done < frameCount) {
            UInt32 chunk = std::min<UInt32>(frameCount - done, 16384u);
            if ([self pullSourceFrames:chunk intoInterleaved:outBuffer + done * 2] == YES) reachedEnd = true;
            done += chunk;
        }
    }

    const float vol = _volumeAtom.load(std::memory_order_acquire);
    const float fadeTarget = _fadeTargetAtom.load(std::memory_order_acquire);
    const bool fadeActive = _crossfadeEnabledAtom.load(std::memory_order_acquire) || (std::fabs(_fadeGain - fadeTarget) > 1e-4f);
    if (fadeActive) {
        const double sr = (_timePitchRate > 0 ? _timePitchRate : (_sampleRate > 0 ? _sampleRate : 48000.0));
        const float fadeDur = std::max(0.15f, fadeTarget < 0.5f ? 0.35f : _fadeDurationAtom.load(std::memory_order_acquire));
        const float step = 1.0f / (float)(sr * fadeDur);
        for (UInt32 i = 0; i < frameCount; ++i) {
            if (_fadeGain < fadeTarget) _fadeGain = std::min(fadeTarget, _fadeGain + step);
            else if (_fadeGain > fadeTarget) _fadeGain = std::max(fadeTarget, _fadeGain - step);
            const float g = vol * _fadeGain;
            outBuffer[i * 2] *= g;
            outBuffer[i * 2 + 1] *= g;
        }
    } else if (vol != 1.0f) {
        for (UInt32 i = 0; i < frameCount * 2; ++i) {
            outBuffer[i] *= vol;
        }
    }

    if (_dsp) {
        furina_dsp_process_interleaved(_dsp, outBuffer, (int32_t)frameCount);
    }

    BOOL shouldNotifyEnd = (reachedEnd && total > 0 && !_endedNotified.exchange(true, std::memory_order_acq_rel));
    if (shouldNotifyEnd) {
        _playing.store(false, std::memory_order_release);
    }
    os_unfair_lock_unlock(&_renderLock);

    if (shouldNotifyEnd) {
        __weak FurinaAudioEngineBridge *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong FurinaAudioEngineBridge *strongSelf = weakSelf;
            if (!strongSelf) return;
            void (^cb)(void) = strongSelf.onPlaybackEnded;
            if (cb) cb();
        });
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
        cache.countLimit = 4;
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
    if (!DecodeStereoPcmFromURL(url, pcm, srcSr, nullptr, nullptr)) return nil;

    FurinaAuditionEnvelope *env = ComputeAuditionEnvelopeFromPcm(pcm, srcSr, bucketCount);
    if (env) {
        [[FurinaAudioEngineBridge auditionEnvelopeCache] setObject:env forKey:cacheKey];
    }
    return env;
}

static FurinaAuditionEnvelope *ComputeAuditionEnvelopeFromPcm(const std::vector<float> &pcm, double srcSr, NSInteger bucketCount) {
    if (bucketCount <= 0) return nil;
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
    std::vector<float> pcm;
    double sr = 48000.0;
    if (!DecodeStereoPcmFromURL(sourceURL, pcm, sr, nullptr, error)) return NO;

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

    return WriteStereoWavToURL(destURL, outPcm, sr, error);
}

static BOOL WriteStereoWavToURL(NSURL *destURL, const std::vector<float> &pcm, double sr, NSError **error) {
    const int64_t outFrames = (int64_t)(pcm.size() / 2);
    if (!destURL || outFrames <= 0) return NO;

    AudioStreamBasicDescription clientFmt = {};
    clientFmt.mSampleRate = sr;
    clientFmt.mFormatID = kAudioFormatLinearPCM;
    clientFmt.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    clientFmt.mBytesPerPacket = sizeof(float) * 2;
    clientFmt.mFramesPerPacket = 1;
    clientFmt.mBytesPerFrame = sizeof(float) * 2;
    clientFmt.mChannelsPerFrame = 2;
    clientFmt.mBitsPerChannel = 32;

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
    OSStatus status = ExtAudioFileCreateWithURL((__bridge CFURLRef)destURL, kAudioFileWAVEType, &outFileFmt, nullptr, kAudioFileFlags_EraseFile, &outFile);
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
        abl.mBuffers[0].mData = (void *)(pcm.data() + written * 2);
        status = ExtAudioFileWrite(outFile, batch, &abl);
        if (status != noErr) break;
        written += batch;
    }
    ExtAudioFileDispose(outFile);
    return status == noErr;
}

static BOOL DecodeStereoPcmFromURL(NSURL *url, std::vector<float> &outPcm, double &outSampleRate, int32_t *outChannels, NSError **error) {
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
    if (outChannels) {
        *outChannels = fileFmt.mChannelsPerFrame > 0 ? (int32_t)fileFmt.mChannelsPerFrame : 2;
    }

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
    if (!DecodeStereoPcmFromURL(url, pcm, irSr, nullptr, error)) return NO;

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
    if (!DecodeStereoPcmFromURL(sourceURL, pcm, srcSr, nullptr, error)) return NO;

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
    if (!DecodeStereoPcmFromURL(sourceURL, pcm, srcSr, nullptr, error)) return NO;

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

// MARK: - MTAudioProcessingTap DSP Bridge for fallback AVPlayer streams

typedef struct FurinaTapContext {
    CFTypeRef holderRef;
    int32_t preparedSampleRate;
    AudioStreamBasicDescription asbd;
    std::vector<float> *interleavedScratch;
} FurinaTapContext;

static void FurinaTapInit(MTAudioProcessingTapRef tap, void *clientInfo, void **tapStorageOut) {
    auto *ctx = new FurinaTapContext();
    FurinaTapHolder *holder = [[FurinaTapHolder alloc] init];
    holder.bridge = (__bridge FurinaAudioEngineBridge *)clientInfo;
    ctx->holderRef = CFBridgingRetain(holder);
    ctx->preparedSampleRate = 0;
    memset(&ctx->asbd, 0, sizeof(ctx->asbd));
    ctx->interleavedScratch = new std::vector<float>(8192 * 2, 0.0f);
    *tapStorageOut = ctx;
}

static void FurinaTapFinalize(MTAudioProcessingTapRef tap) {
    auto *ctx = (FurinaTapContext *)MTAudioProcessingTapGetStorage(tap);
    if (ctx) {
        if (ctx->holderRef) {
            CFBridgingRelease(ctx->holderRef);
            ctx->holderRef = nullptr;
        }
        delete ctx->interleavedScratch;
        delete ctx;
    }
}

static void FurinaTapPrepare(MTAudioProcessingTapRef tap, CMItemCount maxFrames, const AudioStreamBasicDescription *processingFormat) {
    auto *ctx = (FurinaTapContext *)MTAudioProcessingTapGetStorage(tap);
    if (!ctx || !processingFormat) return;
    ctx->asbd = *processingFormat;

    FurinaTapHolder *holder = ctx->holderRef ? (__bridge FurinaTapHolder *)ctx->holderRef : nil;
    FurinaAudioEngineBridge *bridge = holder ? holder.bridge : nil;
    if (!bridge || !bridge->_bridgeAlive.load(std::memory_order_acquire)) return;

    const int32_t newSr = (processingFormat->mSampleRate > 0)
        ? (int32_t)std::llround(processingFormat->mSampleRate)
        : 0;
    if (newSr > 0 && newSr != ctx->preparedSampleRate) {
        if (os_unfair_lock_trylock(&bridge->_renderLock)) {
            if (bridge->_bridgeAlive.load(std::memory_order_acquire) && bridge->_dsp) {
                furina_dsp_set_sample_rate(bridge->_dsp, newSr);
                ctx->preparedSampleRate = newSr;
            }
            os_unfair_lock_unlock(&bridge->_renderLock);
        }
    }

    size_t needed = (size_t)std::max<CMItemCount>(maxFrames, 1024) * 2;
    if (ctx->interleavedScratch->size() < needed) {
        ctx->interleavedScratch->assign(needed, 0.0f);
    }
}

static void FurinaTapUnprepare(MTAudioProcessingTapRef tap) {
    (void)tap;
}

static void FurinaTapProcess(MTAudioProcessingTapRef tap,
                             CMItemCount numberFrames,
                             MTAudioProcessingTapFlags flags,
                             AudioBufferList *bufferListInOut,
                             CMItemCount *numberFramesOut,
                             MTAudioProcessingTapFlags *flagsOut) {
    (void)flags;
    OSStatus status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nullptr, numberFramesOut);
    if (status != noErr || !bufferListInOut) return;

    auto *ctx = (FurinaTapContext *)MTAudioProcessingTapGetStorage(tap);
    if (!ctx || numberFrames <= 0) return;

    const int32_t frames = (int32_t)*numberFramesOut;
    if (frames <= 0) return;

    const bool isFloat = (ctx->asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0;
    const bool isNonInterleaved = (ctx->asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0;
    if (!isFloat) return;

    FurinaTapHolder *holder = ctx->holderRef ? (__bridge FurinaTapHolder *)ctx->holderRef : nil;
    FurinaAudioEngineBridge *bridge = holder ? holder.bridge : nil;
    if (!bridge || !bridge->_bridgeAlive.load(std::memory_order_acquire)) return;

    if (!os_unfair_lock_trylock(&bridge->_renderLock)) return;
    if (!bridge->_bridgeAlive.load(std::memory_order_acquire) || !bridge->_dsp) {
        os_unfair_lock_unlock(&bridge->_renderLock);
        return;
    }

    FurinaDspEngine *dsp = bridge->_dsp;
    const int32_t tapSr = (ctx->asbd.mSampleRate > 0) ? (int32_t)std::llround(ctx->asbd.mSampleRate) : 0;
    if (tapSr > 0 && tapSr != ctx->preparedSampleRate) {
        furina_dsp_set_sample_rate(dsp, tapSr);
        ctx->preparedSampleRate = tapSr;
    }

    const size_t needed = (size_t)frames * 2;
    if (ctx->interleavedScratch->size() < needed) {
        ctx->interleavedScratch->resize(needed, 0.0f);
    }
    float *scratch = ctx->interleavedScratch->data();

    if (isNonInterleaved && bufferListInOut->mNumberBuffers >= 1) {
        const float *inL = (const float *)bufferListInOut->mBuffers[0].mData;
        const float *inR = (bufferListInOut->mNumberBuffers > 1 && bufferListInOut->mBuffers[1].mData)
            ? (const float *)bufferListInOut->mBuffers[1].mData
            : inL;
        if (!inL) {
            os_unfair_lock_unlock(&bridge->_renderLock);
            return;
        }
        for (int32_t i = 0; i < frames; ++i) {
            scratch[i * 2] = inL[i];
            scratch[i * 2 + 1] = inR[i];
        }
        furina_dsp_process_interleaved(dsp, scratch, frames);
        float *outL = (float *)bufferListInOut->mBuffers[0].mData;
        float *outR = (bufferListInOut->mNumberBuffers > 1) ? (float *)bufferListInOut->mBuffers[1].mData : nullptr;
        for (int32_t i = 0; i < frames; ++i) {
            if (outL) outL[i] = scratch[i * 2];
            if (outR) outR[i] = scratch[i * 2 + 1];
        }
    } else if (!isNonInterleaved && bufferListInOut->mNumberBuffers >= 1 && bufferListInOut->mBuffers[0].mData) {
        float *buf = (float *)bufferListInOut->mBuffers[0].mData;
        UInt32 ch = std::max<UInt32>(1, bufferListInOut->mBuffers[0].mNumberChannels);
        if (ch == 2) {
            furina_dsp_process_interleaved(dsp, buf, frames);
        } else if (ch == 1) {
            for (int32_t i = 0; i < frames; ++i) {
                scratch[i * 2] = buf[i];
                scratch[i * 2 + 1] = buf[i];
            }
            furina_dsp_process_interleaved(dsp, scratch, frames);
            for (int32_t i = 0; i < frames; ++i) {
                buf[i] = 0.5f * (scratch[i * 2] + scratch[i * 2 + 1]);
            }
        }
    }

    os_unfair_lock_unlock(&bridge->_renderLock);
}

- (nullable AVAudioMix *)createDspAudioMixForAsset:(AVAsset *)asset {
    if (!_dsp || !asset) return nil;
    NSArray<AVAssetTrack *> *tracks = [asset tracksWithMediaType:AVMediaTypeAudio];
    AVAssetTrack *audioTrack = tracks.firstObject;
    if (!audioTrack) return nil;

    MTAudioProcessingTapCallbacks callbacks = {
        kMTAudioProcessingTapCallbacksVersion_0,
        (__bridge void *)self,
        FurinaTapInit,
        FurinaTapFinalize,
        FurinaTapPrepare,
        FurinaTapUnprepare,
        FurinaTapProcess
    };
    MTAudioProcessingTapRef tap = nullptr;
    OSStatus status = MTAudioProcessingTapCreate(
        kCFAllocatorDefault,
        &callbacks,
        kMTAudioProcessingTapCreationFlag_PostEffects,
        &tap
    );
    if (status != noErr || !tap) return nil;

    AVMutableAudioMixInputParameters *params = [AVMutableAudioMixInputParameters audioMixInputParametersWithTrack:audioTrack];
    params.audioTapProcessor = tap;
    CFRelease(tap);

    AVMutableAudioMix *mix = [AVMutableAudioMix audioMix];
    mix.inputParameters = @[params];
    return mix;
}

// MARK: - Independent Audio Editor (PCM Buffer, Undo/Redo, Live AVAudioEngine Preview, Insight Pro)

static float EvalFadeCurveGain(float t, int32_t curveType) {
    const float x = std::clamp(t, 0.0f, 1.0f);
    switch (curveType) {
        case 1: // Exponential
            return (std::exp(3.0f * x) - 1.0f) / (std::exp(3.0f) - 1.0f);
        case 2: // S-Curve
            return 0.5f * (1.0f - std::cos((float)M_PI * x));
        case 0:
        default: // Linear
            return x;
    }
}

- (BOOL)editorHasAudio {
    return _editorTotalFrames.load(std::memory_order_acquire) > 0;
}

- (double)editorDurationSeconds {
    const int64_t total = _editorTotalFrames.load(std::memory_order_acquire);
    return (_editorSampleRate > 0.0 && total > 0) ? (double)total / _editorSampleRate : 0.0;
}

- (double)editorSampleRate {
    return _editorSampleRate;
}

- (int32_t)editorChannels {
    return _editorChannels;
}

- (double)editorCurrentTimeSeconds {
    const int64_t cur = _editorPlayheadFrame.load(std::memory_order_acquire);
    return (_editorSampleRate > 0.0 && cur > 0) ? (double)cur / _editorSampleRate : 0.0;
}

- (BOOL)editorIsPlaying {
    return _editorPlaying.load(std::memory_order_acquire);
}

- (BOOL)editorCanUndo {
    os_unfair_lock_lock(&_editorRenderLock);
    BOOL can = !_editorUndoStack.empty();
    os_unfair_lock_unlock(&_editorRenderLock);
    return can;
}

- (BOOL)editorCanRedo {
    os_unfair_lock_lock(&_editorRenderLock);
    BOOL can = !_editorRedoStack.empty();
    os_unfair_lock_unlock(&_editorRenderLock);
    return can;
}

- (void)pushEditorUndoStateLocked {
    _editorUndoStack.push_back(_editorPcmBuffer);
    if (_editorUndoStack.size() > 12) {
        _editorUndoStack.erase(_editorUndoStack.begin());
    }
    _editorRedoStack.clear();
}

- (BOOL)loadEditorAudioAtURL:(NSURL *)url error:(NSError **)error {
    if (!url) return NO;
    [self editorStopPreview];

    std::vector<float> pcm;
    double sr = 48000.0;
    int32_t ch = 2;
    if (!DecodeStereoPcmFromURL(url, pcm, sr, &ch, error)) {
        return NO;
    }

    os_unfair_lock_lock(&_editorRenderLock);
    _editorPcmBuffer = std::move(pcm);
    _editorUndoStack.clear();
    _editorRedoStack.clear();
    _editorSampleRate = sr > 0.0 ? sr : 48000.0;
    _editorChannels = std::max<int32_t>(1, ch);
    _editorTotalFrames.store((int64_t)(_editorPcmBuffer.size() / 2), std::memory_order_release);
    _editorPlayheadFrame.store(0, std::memory_order_release);
    if (_editorDsp) {
        furina_dsp_set_sample_rate(_editorDsp, (int32_t)std::llround(_editorSampleRate));
        furina_dsp_reset(_editorDsp);
    }
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);

    return YES;
}

- (BOOL)editorTrimToStartSeconds:(double)startSec endSeconds:(double)endSec {
    [self editorPausePreview];
    os_unfair_lock_lock(&_editorRenderLock);
    const int64_t totalFrames = (int64_t)(_editorPcmBuffer.size() / 2);
    if (totalFrames <= 0 || _editorSampleRate <= 0.0) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    const int64_t sFrame = std::clamp((int64_t)std::llround(startSec * _editorSampleRate), (int64_t)0, totalFrames - 1);
    const int64_t eFrame = std::clamp((int64_t)std::llround(endSec * _editorSampleRate), sFrame + 1, totalFrames);
    if (eFrame <= sFrame) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    [self pushEditorUndoStateLocked];
    std::vector<float> trimmed(_editorPcmBuffer.begin() + sFrame * 2, _editorPcmBuffer.begin() + eFrame * 2);
    _editorPcmBuffer = std::move(trimmed);
    _editorTotalFrames.store((int64_t)(_editorPcmBuffer.size() / 2), std::memory_order_release);
    _editorPlayheadFrame.store(0, std::memory_order_release);
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);
    return YES;
}

- (BOOL)editorDeleteStartSeconds:(double)startSec endSeconds:(double)endSec {
    [self editorPausePreview];
    os_unfair_lock_lock(&_editorRenderLock);
    const int64_t totalFrames = (int64_t)(_editorPcmBuffer.size() / 2);
    if (totalFrames <= 1 || _editorSampleRate <= 0.0) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    const int64_t sFrame = std::clamp((int64_t)std::llround(startSec * _editorSampleRate), (int64_t)0, totalFrames - 1);
    const int64_t eFrame = std::clamp((int64_t)std::llround(endSec * _editorSampleRate), sFrame + 1, totalFrames);
    if (eFrame <= sFrame || (eFrame - sFrame) >= totalFrames) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    [self pushEditorUndoStateLocked];
    _editorPcmBuffer.erase(_editorPcmBuffer.begin() + sFrame * 2, _editorPcmBuffer.begin() + eFrame * 2);
    const int64_t newTotal = (int64_t)(_editorPcmBuffer.size() / 2);
    _editorTotalFrames.store(newTotal, std::memory_order_release);
    const int64_t curPos = _editorPlayheadFrame.load(std::memory_order_acquire);
    _editorPlayheadFrame.store(std::clamp<int64_t>(curPos, 0, newTotal), std::memory_order_release);
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);
    return YES;
}

- (BOOL)editorApplyFadeInSeconds:(double)fadeInSec fadeOutSeconds:(double)fadeOutSec curveType:(int32_t)curveType {
    if (fadeInSec <= 0.0 && fadeOutSec <= 0.0) return NO;
    [self editorPausePreview];
    os_unfair_lock_lock(&_editorRenderLock);
    const int64_t totalFrames = (int64_t)(_editorPcmBuffer.size() / 2);
    if (totalFrames <= 0 || _editorSampleRate <= 0.0) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    [self pushEditorUndoStateLocked];
    const int64_t fadeInFrames = std::min(totalFrames, (int64_t)std::llround(std::max(0.0, fadeInSec * _editorSampleRate)));
    for (int64_t i = 0; i < fadeInFrames; ++i) {
        const float g = EvalFadeCurveGain((float)i / (float)std::max<int64_t>(1, fadeInFrames), curveType);
        _editorPcmBuffer[(size_t)(i * 2)] *= g;
        _editorPcmBuffer[(size_t)(i * 2 + 1)] *= g;
    }
    const int64_t fadeOutFrames = std::min(totalFrames, (int64_t)std::llround(std::max(0.0, fadeOutSec * _editorSampleRate)));
    for (int64_t i = 0; i < fadeOutFrames; ++i) {
        const float g = EvalFadeCurveGain((float)i / (float)std::max<int64_t>(1, fadeOutFrames), curveType);
        const int64_t idx = totalFrames - 1 - i;
        _editorPcmBuffer[(size_t)(idx * 2)] *= g;
        _editorPcmBuffer[(size_t)(idx * 2 + 1)] *= g;
    }
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);
    return YES;
}

- (BOOL)editorNormalizeToDbfs:(float)targetDbfs {
    [self editorPausePreview];
    os_unfair_lock_lock(&_editorRenderLock);
    if (_editorPcmBuffer.empty()) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    float maxPeak = 0.0f;
    for (float v : _editorPcmBuffer) {
        maxPeak = std::max(maxPeak, std::fabs(v));
    }
    if (maxPeak <= 1e-7f) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    [self pushEditorUndoStateLocked];
    const float targetLin = std::pow(10.0f, std::clamp(targetDbfs, -48.0f, 0.0f) / 20.0f);
    const float scale = targetLin / maxPeak;
    for (float &v : _editorPcmBuffer) {
        v *= scale;
    }
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);
    return YES;
}

- (BOOL)editorApplyDspConfig:(const FurinaDspConfig *)config speedRatio:(float)speedRatio pitchSemitones:(float)pitchSemitones {
    [self editorPausePreview];
    os_unfair_lock_lock(&_editorRenderLock);
    const int64_t inFrames = (int64_t)(_editorPcmBuffer.size() / 2);
    if (inFrames <= 0) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    [self pushEditorUndoStateLocked];

    const int32_t sr = std::max(8000, (int32_t)std::llround(_editorSampleRate));
    if (config != nullptr) {
        FurinaDspEngine *offlineDsp = furina_dsp_create(sr);
        if (offlineDsp) {
            FurinaDspConfig localCfg = *config;
            localCfg.sampleRate = sr;
            furina_dsp_update_config(offlineDsp, &localCfg);
            constexpr int32_t kChunk = 4096;
            for (int64_t offset = 0; offset < inFrames; offset += kChunk) {
                const int32_t count = (int32_t)std::min<int64_t>(kChunk, inFrames - offset);
                furina_dsp_process_buffer(offlineDsp, _editorPcmBuffer.data() + offset * 2, count);
            }
            furina_dsp_destroy(offlineDsp);
        }
    }

    if (std::fabs(speedRatio - 1.0f) > 1e-3f || std::fabs(pitchSemitones) > 1e-2f) {
        const float safeSpeed = std::clamp(speedRatio, 0.25f, 4.0f);
        const int32_t maxOut = (int32_t)std::ceil((double)inFrames / (double)safeSpeed) + 4096;
        std::vector<float> stretched((size_t)maxOut * 2, 0.0f);
        int32_t outFrames = 0;
        furina_dsp_wsola_stretch_pitch(
            _editorPcmBuffer.data(), (int32_t)inFrames,
            stretched.data(), maxOut, &outFrames,
            speedRatio, pitchSemitones, sr
        );
        if (outFrames > 0) {
            stretched.resize((size_t)outFrames * 2);
            _editorPcmBuffer = std::move(stretched);
        }
    }

    const int64_t newTotal = (int64_t)(_editorPcmBuffer.size() / 2);
    _editorTotalFrames.store(newTotal, std::memory_order_release);
    const int64_t curPos = _editorPlayheadFrame.load(std::memory_order_acquire);
    _editorPlayheadFrame.store(std::clamp<int64_t>(curPos, 0, newTotal), std::memory_order_release);
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);
    return YES;
}

- (BOOL)editorUndo {
    [self editorPausePreview];
    os_unfair_lock_lock(&_editorRenderLock);
    if (_editorUndoStack.empty()) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    _editorRedoStack.push_back(std::move(_editorPcmBuffer));
    if (_editorRedoStack.size() > 12) {
        _editorRedoStack.erase(_editorRedoStack.begin());
    }
    _editorPcmBuffer = std::move(_editorUndoStack.back());
    _editorUndoStack.pop_back();
    const int64_t newTotal = (int64_t)(_editorPcmBuffer.size() / 2);
    _editorTotalFrames.store(newTotal, std::memory_order_release);
    const int64_t curPos = _editorPlayheadFrame.load(std::memory_order_acquire);
    _editorPlayheadFrame.store(std::clamp<int64_t>(curPos, 0, newTotal), std::memory_order_release);
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);
    return YES;
}

- (BOOL)editorRedo {
    [self editorPausePreview];
    os_unfair_lock_lock(&_editorRenderLock);
    if (_editorRedoStack.empty()) {
        os_unfair_lock_unlock(&_editorRenderLock);
        return NO;
    }
    _editorUndoStack.push_back(std::move(_editorPcmBuffer));
    if (_editorUndoStack.size() > 12) {
        _editorUndoStack.erase(_editorUndoStack.begin());
    }
    _editorPcmBuffer = std::move(_editorRedoStack.back());
    _editorRedoStack.pop_back();
    const int64_t newTotal = (int64_t)(_editorPcmBuffer.size() / 2);
    _editorTotalFrames.store(newTotal, std::memory_order_release);
    const int64_t curPos = _editorPlayheadFrame.load(std::memory_order_acquire);
    _editorPlayheadFrame.store(std::clamp<int64_t>(curPos, 0, newTotal), std::memory_order_release);
    _editorInsightDirty.store(true, std::memory_order_release);
    os_unfair_lock_unlock(&_editorRenderLock);
    return YES;
}

- (nullable FurinaAuditionEnvelope *)editorComputeCurrentEnvelopeWithBuckets:(NSInteger)bucketCount {
    std::vector<float> copy;
    double sr = 48000.0;
    os_unfair_lock_lock(&_editorRenderLock);
    copy = _editorPcmBuffer;
    sr = _editorSampleRate;
    os_unfair_lock_unlock(&_editorRenderLock);
    if (copy.empty()) return nil;
    return ComputeAuditionEnvelopeFromPcm(copy, sr, bucketCount);
}

- (BOOL)editorExportWavToURL:(NSURL *)destURL error:(NSError **)error {
    std::vector<float> copy;
    double sr = 48000.0;
    os_unfair_lock_lock(&_editorRenderLock);
    copy = _editorPcmBuffer;
    sr = _editorSampleRate;
    os_unfair_lock_unlock(&_editorRenderLock);
    return WriteStereoWavToURL(destURL, copy, sr, error);
}

- (BOOL)setupEditorAudioEngineIfNeeded {
    const double sr = _editorSampleRate > 0.0 ? _editorSampleRate : 48000.0;
    if (_editorAudioEngine && std::fabs(_editorEngineSampleRate - sr) < 1.0) {
        return YES;
    }
    if (_editorAudioEngine) {
        [_editorAudioEngine stop];
        _editorAudioEngine = nil;
        _editorSourceNode = nil;
        _editorTimePitch = nil;
    }

    AVAudioFormat *format = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:sr channels:2];
    if (!format) return NO;

    _editorAudioEngine = [[AVAudioEngine alloc] init];
    _editorTimePitch = [[AVAudioUnitTimePitch alloc] init];
    __weak FurinaAudioEngineBridge *weakSelf = self;
    _editorSourceNode = [[AVAudioSourceNode alloc] initWithFormat:format renderBlock:^OSStatus(
        BOOL *isSilence, const AudioTimeStamp *timestamp, AVAudioFrameCount frameCount, AudioBufferList *outputData) {
        (void)timestamp;
        __strong FurinaAudioEngineBridge *strongSelf = weakSelf;
        if (!strongSelf || !outputData || outputData->mNumberBuffers == 0) {
            if (isSilence) *isSilence = YES;
            return noErr;
        }
        BOOL hasAudio = [strongSelf renderEditorFrames:frameCount intoBufferList:outputData];
        if (isSilence) *isSilence = !hasAudio;
        return noErr;
    }];

    [_editorAudioEngine attachNode:_editorSourceNode];
    [_editorAudioEngine attachNode:_editorTimePitch];
    [_editorAudioEngine connect:_editorSourceNode to:_editorTimePitch format:format];
    [_editorAudioEngine connect:_editorTimePitch to:_editorAudioEngine.mainMixerNode format:format];
    [_editorAudioEngine prepare];
    _editorEngineSampleRate = sr;
    return YES;
}

- (BOOL)renderEditorFrames:(AVAudioFrameCount)frameCount intoBufferList:(AudioBufferList *)outputData {
    auto zeroOutput = [&]() {
        for (UInt32 b = 0; b < outputData->mNumberBuffers; ++b) {
            if (outputData->mBuffers[b].mData && outputData->mBuffers[b].mDataByteSize > 0) {
                std::memset(outputData->mBuffers[b].mData, 0, outputData->mBuffers[b].mDataByteSize);
            }
        }
    };

    if (!_bridgeAlive.load(std::memory_order_acquire) || !_editorPlaying.load(std::memory_order_acquire)) {
        zeroOutput();
        return NO;
    }
    if (!os_unfair_lock_trylock(&_editorRenderLock)) {
        zeroOutput();
        return NO;
    }
    if (_editorPcmBuffer.empty() || !_editorPlaying.load(std::memory_order_acquire)) {
        os_unfair_lock_unlock(&_editorRenderLock);
        zeroOutput();
        return NO;
    }

    const UInt32 safeFrames = std::min<UInt32>((UInt32)frameCount, (UInt32)(_editorPreviewScratch.size() / 2));
    const int64_t total = (int64_t)(_editorPcmBuffer.size() / 2);
    int64_t pos = _editorPlayheadFrame.load(std::memory_order_acquire);
    const int64_t avail = std::max<int64_t>(0, total - pos);
    const UInt32 toCopy = (UInt32)std::min<int64_t>(avail, (int64_t)safeFrames);

    if (toCopy > 0) {
        std::memcpy(_editorPreviewScratch.data(), _editorPcmBuffer.data() + pos * 2, (size_t)toCopy * 2 * sizeof(float));
        pos += toCopy;
        _editorPlayheadFrame.store(pos, std::memory_order_release);
    }
    if (toCopy < safeFrames) {
        std::memset(_editorPreviewScratch.data() + toCopy * 2, 0, (size_t)(safeFrames - toCopy) * 2 * sizeof(float));
    }

    if (_editorDsp && safeFrames > 0) {
        furina_dsp_process_interleaved(_editorDsp, _editorPreviewScratch.data(), (int32_t)safeFrames);
    }

    if (outputData->mNumberBuffers >= 2) {
        float *outL = (float *)outputData->mBuffers[0].mData;
        float *outR = (float *)outputData->mBuffers[1].mData;
        for (UInt32 i = 0; i < safeFrames; ++i) {
            if (outL) outL[i] = _editorPreviewScratch[i * 2];
            if (outR) outR[i] = _editorPreviewScratch[i * 2 + 1];
        }
        for (UInt32 i = safeFrames; i < frameCount; ++i) {
            if (outL) outL[i] = 0.0f;
            if (outR) outR[i] = 0.0f;
        }
    } else if (outputData->mNumberBuffers == 1 && outputData->mBuffers[0].mData) {
        float *outInterleaved = (float *)outputData->mBuffers[0].mData;
        const UInt32 ch = std::max<UInt32>(1, outputData->mBuffers[0].mNumberChannels);
        if (ch == 2) {
            std::memcpy(outInterleaved, _editorPreviewScratch.data(), (size_t)safeFrames * 2 * sizeof(float));
            if (safeFrames < frameCount) {
                std::memset(outInterleaved + safeFrames * 2, 0, (size_t)(frameCount - safeFrames) * 2 * sizeof(float));
            }
        } else {
            for (UInt32 i = 0; i < safeFrames; ++i) {
                outInterleaved[i] = 0.5f * (_editorPreviewScratch[i * 2] + _editorPreviewScratch[i * 2 + 1]);
            }
            for (UInt32 i = safeFrames; i < frameCount; ++i) {
                outInterleaved[i] = 0.0f;
            }
        }
    }

    const bool reachedEnd = (pos >= total && total > 0);
    if (reachedEnd) {
        _editorPlaying.store(false, std::memory_order_release);
    }
    os_unfair_lock_unlock(&_editorRenderLock);

    if (reachedEnd) {
        __weak FurinaAudioEngineBridge *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong FurinaAudioEngineBridge *strongSelf = weakSelf;
            if (strongSelf && !strongSelf->_editorPlaying.load(std::memory_order_acquire) && strongSelf->_editorAudioEngine) {
                [strongSelf->_editorAudioEngine pause];
            }
        });
    }
    return toCopy > 0;
}

- (void)editorPlayPreviewFromSeconds:(double)startSec
                          speedRatio:(float)speed
                      pitchSemitones:(float)pitch
                          liveConfig:(const FurinaDspConfig *)liveConfig {
    if (_editorTotalFrames.load(std::memory_order_acquire) <= 0) return;
    if (![self setupEditorAudioEngineIfNeeded]) return;

    [self editorUpdateLiveConfig:liveConfig speedRatio:speed pitchSemitones:pitch];
    [self editorSeekPreviewSeconds:startSec];

    if (_editorDsp) {
        furina_dsp_reset(_editorDsp);
    }

    _editorPlaying.store(true, std::memory_order_release);
    NSError *startErr = nil;
    if (![_editorAudioEngine isRunning]) {
        if (![_editorAudioEngine startAndReturnError:&startErr]) {
            _editorPlaying.store(false, std::memory_order_release);
        }
    }
}

- (void)editorPausePreview {
    _editorPlaying.store(false, std::memory_order_release);
    if (_editorAudioEngine && [_editorAudioEngine isRunning]) {
        [_editorAudioEngine pause];
    }
}

- (void)editorStopPreview {
    _editorPlaying.store(false, std::memory_order_release);
    if (_editorAudioEngine && [_editorAudioEngine isRunning]) {
        [_editorAudioEngine stop];
    }
    _editorPlayheadFrame.store(0, std::memory_order_release);
    if (_editorDsp) {
        furina_dsp_reset(_editorDsp);
    }
    _editorInsightDirty.store(true, std::memory_order_release);
}

- (void)editorSeekPreviewSeconds:(double)seconds {
    const int64_t total = _editorTotalFrames.load(std::memory_order_acquire);
    const int64_t target = (int64_t)std::clamp(seconds * _editorSampleRate, 0.0, (double)std::max<int64_t>(0, total));
    _editorPlayheadFrame.store(target, std::memory_order_release);
    if (_editorDsp) {
        furina_dsp_reset(_editorDsp);
    }
    _editorInsightDirty.store(true, std::memory_order_release);
}

- (void)editorUpdateLiveConfig:(const FurinaDspConfig *)liveConfig speedRatio:(float)speed pitchSemitones:(float)pitch {
    if (_editorTimePitch) {
        _editorTimePitch.rate = std::clamp(speed, 0.25f, 4.0f);
        _editorTimePitch.pitch = std::clamp(pitch, -24.0f, 24.0f) * 100.0f;
    }
    if (_editorDsp && liveConfig) {
        FurinaDspConfig cfg = *liveConfig;
        cfg.sampleRate = std::max(8000, (int32_t)std::llround(_editorSampleRate));
        furina_dsp_update_config(_editorDsp, &cfg);
    }
}

- (void)feedPausedEditorInsightIfDirtyLocked {
    if (!_editorDsp) return;
    if (!_editorPlaying.load(std::memory_order_acquire) && _editorInsightDirty.exchange(false, std::memory_order_acq_rel)) {
        os_unfair_lock_lock(&_editorRenderLock);
        if (!_editorPcmBuffer.empty() && !_editorPlaying.load(std::memory_order_acquire)) {
            const int64_t total = (int64_t)(_editorPcmBuffer.size() / 2);
            const int64_t pos = _editorPlayheadFrame.load(std::memory_order_acquire);
            const int32_t window = (int32_t)std::min<int64_t>(8192, total);
            const int64_t start = std::clamp<int64_t>(pos, 0, std::max<int64_t>(0, total - window));
            furina_dsp_push_insight_samples(_editorDsp, _editorPcmBuffer.data() + start * 2, window);
        }
        os_unfair_lock_unlock(&_editorRenderLock);
    }
}

- (FurinaInsightSnapshot)editorCurrentInsightSnapshot {
    FurinaInsightSnapshot snap = {};
    if (!_editorDsp) return snap;
    [self feedPausedEditorInsightIfDirtyLocked];
    furina_dsp_get_insight_snapshot(_editorDsp, &snap);
    return snap;
}

- (FurinaInsightProFrame)currentInsightProFrame {
    FurinaInsightProFrame frame = {};
    if (_dsp) {
        furina_dsp_get_insight_pro_frame(_dsp, &frame);
    }
    return frame;
}

- (void)resetInsightProMeters {
    if (_dsp) {
        furina_dsp_reset_insight_pro(_dsp);
    }
}

- (FurinaInsightProFrame)editorCurrentInsightProFrame {
    FurinaInsightProFrame frame = {};
    if (!_editorDsp) return frame;
    [self feedPausedEditorInsightIfDirtyLocked];
    furina_dsp_get_insight_pro_frame(_editorDsp, &frame);
    return frame;
}

- (void)editorResetInsightProMeters {
    if (_editorDsp) {
        furina_dsp_reset_insight_pro(_editorDsp);
    }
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
    __unsafe_unretained FurinaAudioEngineBridge *bridge = (__bridge FurinaAudioEngineBridge *)inRefCon;
    if (!bridge || !ioData || ioData->mNumberBuffers == 0) {
        return noErr;
    }
    float *outBuf = (float *)ioData->mBuffers[0].mData;
    if (outBuf) {
        [bridge renderFrames:inNumberFrames intoBuffer:outBuf];
    }
    return noErr;
}

static OSStatus FurinaTimePitchInputCallback(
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
    __unsafe_unretained FurinaAudioEngineBridge *bridge = (__bridge FurinaAudioEngineBridge *)inRefCon;
    if (!bridge || !ioData || ioData->mNumberBuffers == 0) {
        return noErr;
    }
    [bridge provideTimePitchInput:inNumberFrames bufferList:ioData];
    return noErr;
}
