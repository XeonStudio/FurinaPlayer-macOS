#ifndef FURINA_SRC_SDM_ENGINE_HPP
#define FURINA_SRC_SDM_ENGINE_HPP

#include "FurinaDspBridge.h"
#include "DspProcessors.hpp"
#include <array>
#include <cstdint>
#include <mutex>
#include <vector>

namespace furina {

enum class SrcWindowType { Kaiser, Gaussian, BlackmanHarris, Hann };
enum class SrcPhaseType { Linear, Minimum };

struct SrcProfileSpec {
    const char* id;
    const char* name;
    const char* family;
    const char* description;
    SrcWindowType window;
    SrcPhaseType phase;
    int32_t referenceTaps;
    float attenuationDb;
    float transitionRatio;
    float cutoffScale;
    float windowParam;
};

const std::vector<SrcProfileSpec>& getSrcProfileCatalog();
void synthesizeSrcLowpassTaps(
    const SrcProfileSpec& spec,
    int32_t tapCount,
    double normalizedCutoff,
    double gain,
    std::vector<float>& outTaps
);

class PolyphaseSrcResampler {
public:
    PolyphaseSrcResampler(int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode);
    void configure(int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode, bool abCompareBypass);
    void reset();
    int32_t processInterleaved(const float* inputLR, int32_t inputFrames, float* outputLR, int32_t maxOutputFrames);

    int32_t sourceRate() const { return _sourceRate; }
    int32_t targetRate() const { return _targetRate; }

private:
    struct TwoXStage {
        int32_t subTaps = 0;
        std::vector<float> evenRevTaps;
        std::vector<float> oddRevTaps;
        std::array<std::vector<float>, 2> history;
        std::array<std::vector<float>, 2> work;
        std::array<bool, 2> primed{false, false};
    };

    void rebuildStages();
    float applyDither(float val, int32_t ch);

    std::mutex _mutex;
    int32_t _sourceRate = 48000;
    int32_t _targetRate = 48000;
    int32_t _filter1xIdx = 0;
    int32_t _filterNxIdx = 3; // Halfband default for Nx
    int32_t _quality = 0;
    int32_t _ditherMode = 0;
    bool _abCompareBypass = false;

    std::vector<TwoXStage> _stages;
    std::array<std::vector<float>, 2> _inDeint;
    std::array<std::vector<float>, 2> _stageScratch0;
    std::array<std::vector<float>, 2> _stageScratch1;
    std::array<std::vector<float>, 2> _outDeint;

    // Arbitrary ratio 64-tap x 256-phase polyphase fallback
    static constexpr int32_t kArbTaps = 64;
    static constexpr int32_t kArbPhases = 256;
    std::vector<std::vector<float>> _arbTable;
    std::array<std::array<float, kArbTaps>, 2> _arbHistory{};
    std::array<float, kArbTaps> _arbScratch{};
    double _phase = 0.0;
    bool _firstBlock = true;

    // Noise shaping state (NS-5 / NS-9)
    std::array<std::array<float, 16>, 2> _noiseErr{};
    std::array<int32_t, 2> _noisePos{0, 0};
    uint32_t _rngState = 0x9E3779B9u;
};

class SdmModulatorProcessor {
public:
    SdmModulatorProcessor();
    void configure(const FurinaDspConfig& cfg, float activeSampleRate) noexcept;
    void reset() noexcept;

    int modulateSample(double inputSample, int channel) noexcept;
    void processLiveAudition(float* interleavedLR, int32_t frameCount) noexcept;

    static void evaluateTelemetry(const FurinaDspConfig& cfg, FurinaSdmTelemetry& outTelemetry) noexcept;
    double computeNtfDb(double freqHz, double nativeRate) const noexcept;

    int32_t stabilityRecoveries() const noexcept { return _stabilityRecoveries; }
    float peakFeedbackState() const noexcept { return static_cast<float>(_peakFeedbackState); }
    float recommendedHeadroomDb() const noexcept { return static_cast<float>(_recommendedHeadroomDb); }

private:
    void rebuildCoefficients(int32_t qualityProfile, int32_t explicitOrder, int32_t targetDsdRate, int32_t extraLoopMode, double baseSampleRate) noexcept;
    double nextDither() noexcept;

    int32_t _qualityProfile = 4; // Adaptive default
    int32_t _order = 7;
    int32_t _targetRate = 128;
    int32_t _extraLoopMode = 0;  // 0=Dither, 1=Extra, 2=Horizon, 3=Off
    int32_t _soundProfile = 0;
    bool _dsd512PreMod = false;
    double _baseSampleRate = 44100.0;
    double _poleRadius = 0.87;
    double _peakGain = 1.60;
    double _inputLimit = 0.92;
    double _stabilityLimit = 3.75;
    double _ditherAmp = 1.5e-4;
    double _recommendedHeadroomDb = 4.5;
    bool _isAdaptive = false;
    bool _hasEc = false;
    bool _is512FsBand = false;

    std::array<double, 8> _fbCoeffs{};
    std::array<double, 8> _denCoeffs{};
    std::array<double, 8> _relaxedFbCoeffs{};
    std::array<double, 8> _relaxedDenCoeffs{};
    std::array<std::array<double, 8>, 2> _states{};
    std::array<double, 2> _envelope{0.0, 0.0};

    uint32_t _rng = 0x6d2b79f5u;
    int32_t _stabilityRecoveries = 0;
    double _peakFeedbackState = 0.0;

    // Live audition real-time SDM + CIC3 reconstruction engine
    float _liveSr = 48000.0f;
    int32_t _liveOsr = 128;
    int32_t _liveWarmupFrames = 0;
    float _prevL = 0.0f;
    float _prevR = 0.0f;
    std::array<std::array<double, 3>, 2> _liveErr{};
    std::array<std::array<uint64_t, 3>, 2> _cicInt{};
    std::array<std::array<uint64_t, 3>, 2> _cicComb{};
    std::array<float, 2> _liveCompZ1{};
    std::array<float, 2> _liveCompZ2{};
    StereoBiquad _liveLp1;
    StereoBiquad _liveLp2;
};

} // namespace furina

#endif // FURINA_SRC_SDM_ENGINE_HPP
