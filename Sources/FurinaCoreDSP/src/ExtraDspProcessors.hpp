#ifndef FURINA_EXTRA_DSP_PROCESSORS_HPP
#define FURINA_EXTRA_DSP_PROCESSORS_HPP

#include "DspProcessors.hpp"
#include "FurinaDspBridge.h"
#include <array>
#include <cstdint>
#include <vector>

namespace furina {

/// Real-time 22-preset ECHO sound effects processor (zero-allocation during process).
class SoundEffectsProcessor {
public:
    SoundEffectsProcessor();
    void configure(float sampleRate, int32_t presetId, float mix) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    static constexpr size_t kDelayLen = 65536;
    float _sampleRate = 48000.0f;
    int32_t _presetId = 0; // 0=off, 1..22
    float _mix = 1.0f;

    StereoBiquad _eqLow;
    StereoBiquad _eqMid;
    StereoBiquad _eqHigh;

    std::vector<float> _delayL;
    std::vector<float> _delayR;
    size_t _delayPos = 0;
    double _lfoPhase = 0.0;
    float _envFollower = 0.0f;
    float _prevL = 0.0f;
    float _prevR = 0.0f;
    float _lpL = 0.0f;
    float _lpR = 0.0f;
    float _holdL = 0.0f;
    float _holdR = 0.0f;
    int32_t _holdCount = 0;
    uint32_t _rng = 0x13572468u;
};

/// Room correction processor: 6 parametric room modes + low/high tilt + optional FIR IR convolution via vDSP.
class RoomCorrectionProcessor {
public:
    static constexpr int32_t kMaxIrTaps = 16384;

    RoomCorrectionProcessor();
    void configure(float sampleRate, const FurinaDspConfig& cfg) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;
    void evalCurve(const FurinaDspConfig& cfg, float* outDb, int32_t pointCount) const noexcept;

    bool loadImpulseResponse(const float* leftTaps, const float* rightTaps, int32_t tapCount, int32_t irSampleRate, int32_t targetSampleRate) noexcept;
    void clearImpulseResponse() noexcept;
    bool hasLoadedIr() const noexcept { return _irTapCount > 0; }
    int32_t irTapCount() const noexcept { return _irTapCount; }

private:
    float _sampleRate = 48000.0f;
    float _trimGain = 1.0f;
    bool _irEnabled = false;

    StereoBiquad _lowTilt;
    StereoBiquad _highTilt;
    std::array<StereoBiquad, 6> _modes{};
    std::array<bool, 6> _modeActive{};

    // Pre-allocated FIR convolution state (reversed taps for forward vDSP_dotpr)
    std::vector<float> _irRevL;
    std::vector<float> _irRevR;
    std::vector<float> _histL;
    std::vector<float> _histR;
    int32_t _irTapCount = 0;
    int32_t _histWritePos = 0;
};

/// Virtual Soundstage processor: ITD delay, head-shadow LPF, early reflections, optional pinna HRTF EQ.
class VirtualSoundstageProcessor {
public:
    VirtualSoundstageProcessor();
    void configure(float sampleRate, float strength, float azimuthDeg, float reflection, bool hrtf) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    static constexpr size_t kRingSize = 8192;
    float _sampleRate = 48000.0f;
    float _strength = 0.45f;
    float _azimuthDeg = 30.0f;
    float _reflection = 0.85f;
    bool _hrtf = false;

    std::vector<float> _ringL;
    std::vector<float> _ringR;
    size_t _writePos = 0;
    float _lpL = 0.0f;
    float _lpR = 0.0f;
    StereoBiquad _pinnaNotch;
    StereoBiquad _pinnaPresence;
};

/// Extended Stereo Field, Mono-Bass, 2x2 Channel Matrix & Channel Balance/Phase processor.
class StereoFieldProcessor {
public:
    void configure(float sampleRate, const FurinaDspConfig& cfg) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount, const FurinaDspConfig& cfg) noexcept;

private:
    float _sampleRate = 48000.0f;
    float _sideLpState = 0.0f;
};

} // namespace furina

#endif // FURINA_EXTRA_DSP_PROCESSORS_HPP
