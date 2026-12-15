#ifndef FURINA_DSP_PROCESSORS_HPP
#define FURINA_DSP_PROCESSORS_HPP

#include <array>
#include <cmath>
#include <cstdint>
#include <algorithm>
#include "FurinaDspBridge.h"

namespace furina {

inline float dbToLinear(float db) noexcept {
    return std::pow(10.0f, db * 0.05f);
}

inline float linearToDb(float lin) noexcept {
    return 20.0f * std::log10(std::max(lin, 1e-9f));
}

class StereoBiquad {
public:
    void setPeaking(float sampleRate, float freq, float q, float gainDb) noexcept;
    void setLowPass(float sampleRate, float freq, float q) noexcept;
    void setHighPass(float sampleRate, float freq, float q) noexcept;
    void setLowShelf(float sampleRate, float freq, float slopeOrQ, float gainDb) noexcept;
    void setHighShelf(float sampleRate, float freq, float slopeOrQ, float gainDb) noexcept;
    void setNotch(float sampleRate, float freq, float q) noexcept;
    void reset() noexcept;

    inline void processLeft(float& l) noexcept {
        const float yl = _b0 * l + _b1 * _x1L + _b2 * _x2L - _a1 * _y1L - _a2 * _y2L;
        _x2L = _x1L; _x1L = l; _y2L = _y1L; _y1L = yl;
        l = yl;
    }

    inline void processRight(float& r) noexcept {
        const float yr = _b0 * r + _b1 * _x1R + _b2 * _x2R - _a1 * _y1R - _a2 * _y2R;
        _x2R = _x1R; _x1R = r; _y2R = _y1R; _y1R = yr;
        r = yr;
    }

    inline void processSample(float& l, float& r) noexcept {
        processLeft(l);
        processRight(r);
    }

    float magnitudeDbAt(float sampleRate, float freq) const noexcept;

private:
    float _b0 = 1.0f, _b1 = 0.0f, _b2 = 0.0f, _a1 = 0.0f, _a2 = 0.0f;
    float _x1L = 0.0f, _x2L = 0.0f, _y1L = 0.0f, _y2L = 0.0f;
    float _x1R = 0.0f, _x2R = 0.0f, _y1R = 0.0f, _y2R = 0.0f;
};

class ParametricEq10Band {
public:
    static constexpr std::array<float, 10> kBandFreqs = {
        31.0f, 62.0f, 125.0f, 250.0f, 500.0f, 1000.0f, 2000.0f, 4000.0f, 8000.0f, 16000.0f
    };

    void configure(float sampleRate, float preampDb, const float bands[10]) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    std::array<StereoBiquad, 10> _filters{};
    float _preampGain = 1.0f;
};

class ArbitraryParametricEq {
public:
    static constexpr size_t kMaxBands = 16;

    void configure(
        float sampleRate,
        float preampDb,
        const FurinaParametricBand* bands,
        int32_t bandCount,
        float tiltDb,
        float strengthPercent,
        bool applyVoicingAdjustment
    ) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;
    float magnitudeDbAt(float sampleRate, float freqHz) const noexcept;

    static FurinaParametricBand adjustVoicingBand(const FurinaParametricBand& band) noexcept;
    static float adjustVoicingPreamp(float origPreampDb, const FurinaParametricBand* bands, int32_t count) noexcept;

private:
    std::array<StereoBiquad, kMaxBands> _filters{};
    std::array<bool, kMaxBands> _active{};
    std::array<int32_t, kMaxBands> _scopes{};
    StereoBiquad _tiltLow;
    StereoBiquad _tiltHigh;
    bool _hasTilt = false;
    float _preampGain = 1.0f;
    float _preampDb = 0.0f;
    int32_t _count = 0;
};

class DynamicsCompressor {
public:
    void configure(float sampleRate, float thresholdDb, float ratio, float attackMs, float releaseMs, float makeupDb) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    float _thresholdDb = -18.0f;
    float _ratio = 3.0f;
    float _attackCoeff = 0.99f;
    float _releaseCoeff = 0.999f;
    float _makeupGain = 1.0f;
    float _envelope = 0.0f;
};

class TruePeakLimiter {
public:
    void configure(float sampleRate, float ceilingDb) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;
    bool wasProtecting() const noexcept { return _protecting; }

private:
    float _ceiling = 0.9885f; // -0.1 dBFS
    float _releaseCoeff = 0.9995f;
    float _gainReduction = 1.0f;
    bool _protecting = false;
};

class BauerCrossfeed {
public:
    void configure(float sampleRate, float level, float cutoffHz) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    StereoBiquad _lowpass;
    float _feed = 0.25f;
    float _direct = 0.85f;
};

class DeEsserProcessor {
public:
    void configure(float sampleRate, float freqHz, float thresholdDb, float amount) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    StereoBiquad _sidechainBp;
    float _threshold = 0.1f;
    float _amount = 0.5f;
    float _envelope = 0.0f;
    float _attackCoeff = 0.9f;
    float _releaseCoeff = 0.995f;
};

class MultibandCompressor3Band {
public:
    void configure(float sampleRate, float thresholdDb, float ratio, float lowGainDb, float midGainDb, float highGainDb) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    StereoBiquad _lowLp;
    StereoBiquad _highHp;
    float _thresholdDb = -20.0f;
    float _ratio = 2.5f;
    float _lowGain = 1.0f, _midGain = 1.0f, _highGain = 1.0f;
    float _envLow = 0.0f, _envMid = 0.0f, _envHigh = 0.0f;
    float _attackCoeff = 0.95f, _releaseCoeff = 0.998f;
};

template <size_t MaxDelay>
struct NeoverbFdnTank {
    static constexpr size_t kChannels = 4;
    static constexpr size_t kAllpassCount = 2;

    std::array<std::array<float, MaxDelay>, kChannels> delayBuf{};
    std::array<size_t, kChannels> delayLen{1000, 1300, 1700, 2100};
    std::array<size_t, kChannels> writePos{};
    std::array<float, kChannels> xoLpState{};
    std::array<float, kChannels> dampState{};
    std::array<float, kChannels> decayGain{0.75f, 0.75f, 0.75f, 0.75f};

    std::array<std::array<float, 1024>, kAllpassCount> apBufL{};
    std::array<std::array<float, 1024>, kAllpassCount> apBufR{};
    std::array<size_t, kAllpassCount> apLenL{179, 283};
    std::array<size_t, kAllpassCount> apLenR{193, 307};
    std::array<size_t, kAllpassCount> apPosL{};
    std::array<size_t, kAllpassCount> apPosR{};

    float xoAlpha = 0.1f;
    float dampAlpha = 0.4f;
    float loScale = 1.0f;
    float hiScale = 1.0f;
    float diffusionGain = 0.4f;
    float attackEnv = 0.0f;
    float attackCoeff = 0.99f;
    float attackDepth = 0.0f;

    void reset() noexcept;
    void configure(
        float sampleRate,
        float spaceSeconds,
        int32_t tankType,
        float sizeParam,
        float diffusionPct,
        float attackPct,
        float crossoverHz,
        float hiLoBalance,
        float dampingHz,
        const std::array<size_t, kChannels>& baseDelays,
        const std::array<size_t, kAllpassCount>& baseApL,
        const std::array<size_t, kAllpassCount>& baseApR
    ) noexcept;
    void processSample(float inL, float inR, const std::array<float, kChannels>& modSamples, float& outL, float& outR) noexcept;
};

class NeoverbProcessor {
public:
    void configure(float sampleRate, float roomSize, float damping, float mix) noexcept;
    void configure(float sampleRate, const FurinaNeoverbConfig& cfg) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

    static void configureParametricBiquad(StereoBiquad& biquad, float sampleRate, const FurinaParametricBand& band) noexcept;

private:
    static constexpr size_t kPreDelayMaxFrames = 24000;
    static constexpr size_t kErMaxFrames = 16384;
    static constexpr size_t kNumErTaps = 8;
    static constexpr size_t kErApCount = 2;
    static constexpr size_t kPlateMaxDelay = 8192;
    static constexpr size_t kHallMaxDelay = 16384;

    std::array<float, kPreDelayMaxFrames> _preDelayBufL{};
    std::array<float, kPreDelayMaxFrames> _preDelayBufR{};
    size_t _preDelayWritePos = 0;
    size_t _preDelayFrames = 960;

    std::array<float, kErMaxFrames> _erBufL{};
    std::array<float, kErMaxFrames> _erBufR{};
    size_t _erWritePos = 0;
    std::array<size_t, kNumErTaps> _erTapOffsetL{};
    std::array<size_t, kNumErTaps> _erTapOffsetR{};
    std::array<float, kNumErTaps> _erTapGainL{};
    std::array<float, kNumErTaps> _erTapGainR{};
    std::array<std::array<float, 1024>, kErApCount> _erApBufL{};
    std::array<std::array<float, 1024>, kErApCount> _erApBufR{};
    std::array<size_t, kErApCount> _erApLenL{142, 379};
    std::array<size_t, kErApCount> _erApLenR{157, 401};
    std::array<size_t, kErApCount> _erApPosL{};
    std::array<size_t, kErApCount> _erApPosR{};
    float _erDiffusionGain = 0.5f;
    StereoBiquad _erLowpass{};

    NeoverbFdnTank<kPlateMaxDelay> _plateTank{};
    NeoverbFdnTank<kHallMaxDelay> _hallTank{};

    std::array<StereoBiquad, 3> _preEqFilters{};
    std::array<bool, 3> _preEqActive{};
    bool _preEqEnabled = false;

    std::array<StereoBiquad, 3> _reverbEqFilters{};
    std::array<bool, 3> _reverbEqActive{};
    bool _reverbEqEnabled = false;

    StereoBiquad _autoCutHpf{};
    StereoBiquad _autoCutMudDip{};
    bool _autoCutEnabled = false;

    float _wRefl = 0.55f;
    float _wPlate = 0.225f;
    float _wHall = 0.225f;

    int32_t _modMode = 0;
    float _modPhase = 0.0f;
    float _modPhaseInc = 0.0f;
    float _modDepthSamples = 0.0f;
    uint32_t _rngState = 0x12345678u;
    std::array<float, 4> _modRandTarget{};
    std::array<float, 4> _modRandSmooth{};
    float _modRandAlpha = 0.001f;

    float _smoothAmount = 0.8f;
    float _smoothEnv = 0.0f;
    float _smoothAttackCoeff = 0.99f;
    float _smoothReleaseCoeff = 0.999f;

    bool _unmaskEnabled = false;
    float _unmaskAmount = 0.0f;
    float _unmaskEnv = 0.0f;
    float _unmaskAttackCoeff = 0.99f;
    float _unmaskReleaseCoeff = 0.9995f;

    float _dryGain = 0.85f;
    float _wetGain = 0.30f;
    float _levelGain = 1.0f;
};

} // namespace furina

#endif
