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

class NeoverbProcessor {
public:
    void configure(float sampleRate, float roomSize, float damping, float mix) noexcept;
    void reset() noexcept;
    void process(float* interleavedLR, int32_t frameCount) noexcept;

private:
    static constexpr size_t kNumCombs = 4;
    static constexpr size_t kNumAllpass = 2;
    std::array<std::array<float, 2048>, kNumCombs> _combBufL{};
    std::array<std::array<float, 2048>, kNumCombs> _combBufR{};
    std::array<size_t, kNumCombs> _combLenL{1116, 1188, 1277, 1356};
    std::array<size_t, kNumCombs> _combLenR{1139, 1211, 1300, 1379};
    std::array<size_t, kNumCombs> _combPosL{};
    std::array<size_t, kNumCombs> _combPosR{};
    std::array<float, kNumCombs> _combFilterL{};
    std::array<float, kNumCombs> _combFilterR{};

    std::array<std::array<float, 1024>, kNumAllpass> _apBufL{};
    std::array<std::array<float, 1024>, kNumAllpass> _apBufR{};
    std::array<size_t, kNumAllpass> _apLenL{556, 441};
    std::array<size_t, kNumAllpass> _apLenR{579, 464};
    std::array<size_t, kNumAllpass> _apPosL{};
    std::array<size_t, kNumAllpass> _apPosR{};

    float _feedback = 0.78f;
    float _damp = 0.35f;
    float _mix = 0.18f;
};

} // namespace furina

#endif
