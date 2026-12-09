#include "DspProcessors.hpp"
#include <cmath>

namespace furina {

namespace {
constexpr float kPi = 3.14159265358979323846f;
}

void StereoBiquad::setPeaking(float sampleRate, float freq, float q, float gainDb) noexcept {
    if (sampleRate <= 0.0f || freq <= 0.0f || freq >= sampleRate * 0.49f) {
        _b0 = 1.0f; _b1 = 0.0f; _b2 = 0.0f; _a1 = 0.0f; _a2 = 0.0f;
        return;
    }
    const float A = std::pow(10.0f, gainDb / 40.0f);
    const float w0 = 2.0f * kPi * freq / sampleRate;
    const float cosW0 = std::cos(w0);
    const float sinW0 = std::sin(w0);
    const float alpha = sinW0 / (2.0f * std::max(q, 0.1f));

    const float b0 = 1.0f + alpha * A;
    const float b1 = -2.0f * cosW0;
    const float b2 = 1.0f - alpha * A;
    const float a0 = 1.0f + alpha / A;
    const float a1 = -2.0f * cosW0;
    const float a2 = 1.0f - alpha / A;

    const float invA0 = 1.0f / a0;
    _b0 = b0 * invA0;
    _b1 = b1 * invA0;
    _b2 = b2 * invA0;
    _a1 = a1 * invA0;
    _a2 = a2 * invA0;
}

void StereoBiquad::setLowPass(float sampleRate, float freq, float q) noexcept {
    if (sampleRate <= 0.0f || freq <= 0.0f || freq >= sampleRate * 0.49f) {
        _b0 = 1.0f; _b1 = 0.0f; _b2 = 0.0f; _a1 = 0.0f; _a2 = 0.0f;
        return;
    }
    const float w0 = 2.0f * kPi * freq / sampleRate;
    const float cosW0 = std::cos(w0);
    const float sinW0 = std::sin(w0);
    const float alpha = sinW0 / (2.0f * std::max(q, 0.1f));

    const float b0 = (1.0f - cosW0) * 0.5f;
    const float b1 = 1.0f - cosW0;
    const float b2 = (1.0f - cosW0) * 0.5f;
    const float a0 = 1.0f + alpha;
    const float a1 = -2.0f * cosW0;
    const float a2 = 1.0f - alpha;

    const float invA0 = 1.0f / a0;
    _b0 = b0 * invA0;
    _b1 = b1 * invA0;
    _b2 = b2 * invA0;
    _a1 = a1 * invA0;
    _a2 = a2 * invA0;
}

void StereoBiquad::setHighPass(float sampleRate, float freq, float q) noexcept {
    if (sampleRate <= 0.0f || freq <= 0.0f || freq >= sampleRate * 0.49f) {
        _b0 = 1.0f; _b1 = 0.0f; _b2 = 0.0f; _a1 = 0.0f; _a2 = 0.0f;
        return;
    }
    const float w0 = 2.0f * kPi * freq / sampleRate;
    const float cosW0 = std::cos(w0);
    const float sinW0 = std::sin(w0);
    const float alpha = sinW0 / (2.0f * std::max(q, 0.1f));

    const float b0 = (1.0f + cosW0) * 0.5f;
    const float b1 = -(1.0f + cosW0);
    const float b2 = (1.0f + cosW0) * 0.5f;
    const float a0 = 1.0f + alpha;
    const float a1 = -2.0f * cosW0;
    const float a2 = 1.0f - alpha;

    const float invA0 = 1.0f / a0;
    _b0 = b0 * invA0;
    _b1 = b1 * invA0;
    _b2 = b2 * invA0;
    _a1 = a1 * invA0;
    _a2 = a2 * invA0;
}

void StereoBiquad::setLowShelf(float sampleRate, float freq, float slopeOrQ, float gainDb) noexcept {
    if (sampleRate <= 0.0f || freq <= 0.0f || freq >= sampleRate * 0.49f || std::fabs(gainDb) < 0.01f) {
        _b0 = 1.0f; _b1 = 0.0f; _b2 = 0.0f; _a1 = 0.0f; _a2 = 0.0f;
        return;
    }
    const float A = std::pow(10.0f, gainDb / 40.0f);
    const float w0 = 2.0f * kPi * freq / sampleRate;
    const float cosW0 = std::cos(w0);
    const float sinW0 = std::sin(w0);
    const float alpha = sinW0 / (2.0f * std::max(slopeOrQ, 0.25f));
    const float twoSqrtAAlpha = 2.0f * std::sqrt(A) * alpha;

    const float b0 = A * ((A + 1.0f) - (A - 1.0f) * cosW0 + twoSqrtAAlpha);
    const float b1 = 2.0f * A * ((A - 1.0f) - (A + 1.0f) * cosW0);
    const float b2 = A * ((A + 1.0f) - (A - 1.0f) * cosW0 - twoSqrtAAlpha);
    const float a0 = (A + 1.0f) + (A - 1.0f) * cosW0 + twoSqrtAAlpha;
    const float a1 = -2.0f * ((A - 1.0f) + (A + 1.0f) * cosW0);
    const float a2 = (A + 1.0f) + (A - 1.0f) * cosW0 - twoSqrtAAlpha;

    const float invA0 = 1.0f / a0;
    _b0 = b0 * invA0;
    _b1 = b1 * invA0;
    _b2 = b2 * invA0;
    _a1 = a1 * invA0;
    _a2 = a2 * invA0;
}

void StereoBiquad::setHighShelf(float sampleRate, float freq, float slopeOrQ, float gainDb) noexcept {
    if (sampleRate <= 0.0f || freq <= 0.0f || freq >= sampleRate * 0.49f || std::fabs(gainDb) < 0.01f) {
        _b0 = 1.0f; _b1 = 0.0f; _b2 = 0.0f; _a1 = 0.0f; _a2 = 0.0f;
        return;
    }
    const float A = std::pow(10.0f, gainDb / 40.0f);
    const float w0 = 2.0f * kPi * freq / sampleRate;
    const float cosW0 = std::cos(w0);
    const float sinW0 = std::sin(w0);
    const float alpha = sinW0 / (2.0f * std::max(slopeOrQ, 0.25f));
    const float twoSqrtAAlpha = 2.0f * std::sqrt(A) * alpha;

    const float b0 = A * ((A + 1.0f) + (A - 1.0f) * cosW0 + twoSqrtAAlpha);
    const float b1 = -2.0f * A * ((A - 1.0f) + (A + 1.0f) * cosW0);
    const float b2 = A * ((A + 1.0f) + (A - 1.0f) * cosW0 - twoSqrtAAlpha);
    const float a0 = (A + 1.0f) - (A - 1.0f) * cosW0 + twoSqrtAAlpha;
    const float a1 = 2.0f * ((A - 1.0f) - (A + 1.0f) * cosW0);
    const float a2 = (A + 1.0f) - (A - 1.0f) * cosW0 - twoSqrtAAlpha;

    const float invA0 = 1.0f / a0;
    _b0 = b0 * invA0;
    _b1 = b1 * invA0;
    _b2 = b2 * invA0;
    _a1 = a1 * invA0;
    _a2 = a2 * invA0;
}

void StereoBiquad::setNotch(float sampleRate, float freq, float q) noexcept {
    if (sampleRate <= 0.0f || freq <= 0.0f || freq >= sampleRate * 0.49f) {
        _b0 = 1.0f; _b1 = 0.0f; _b2 = 0.0f; _a1 = 0.0f; _a2 = 0.0f;
        return;
    }
    const float w0 = 2.0f * kPi * freq / sampleRate;
    const float cosW0 = std::cos(w0);
    const float sinW0 = std::sin(w0);
    const float alpha = sinW0 / (2.0f * std::max(q, 0.1f));

    const float b0 = 1.0f;
    const float b1 = -2.0f * cosW0;
    const float b2 = 1.0f;
    const float a0 = 1.0f + alpha;
    const float a1 = -2.0f * cosW0;
    const float a2 = 1.0f - alpha;

    const float invA0 = 1.0f / a0;
    _b0 = b0 * invA0;
    _b1 = b1 * invA0;
    _b2 = b2 * invA0;
    _a1 = a1 * invA0;
    _a2 = a2 * invA0;
}

float StereoBiquad::magnitudeDbAt(float sampleRate, float freq) const noexcept {
    if (sampleRate <= 0.0f || freq <= 0.0f) return 0.0f;
    const float w = 2.0f * kPi * freq / sampleRate;
    const float cosW = std::cos(w);
    const float sinW = std::sin(w);
    const float cos2W = cosW * cosW - sinW * sinW;
    const float sin2W = 2.0f * sinW * cosW;
    const float numRe = _b0 + _b1 * cosW + _b2 * cos2W;
    const float numIm = -_b1 * sinW - _b2 * sin2W;
    const float denRe = 1.0f + _a1 * cosW + _a2 * cos2W;
    const float denIm = -_a1 * sinW - _a2 * sin2W;
    const float mag2 = (numRe * numRe + numIm * numIm) / std::max(denRe * denRe + denIm * denIm, 1e-12f);
    return 10.0f * std::log10(std::max(mag2, 1e-9f));
}

void StereoBiquad::reset() noexcept {
    _x1L = _x2L = _y1L = _y2L = 0.0f;
    _x1R = _x2R = _y1R = _y2R = 0.0f;
}

void ParametricEq10Band::configure(float sampleRate, float preampDb, const float bands[10]) noexcept {
    _preampGain = dbToLinear(std::clamp(preampDb, -24.0f, 12.0f));
    for (size_t i = 0; i < 10; ++i) {
        const float gain = std::clamp(bands[i], -18.0f, 18.0f);
        _filters[i].setPeaking(sampleRate, kBandFreqs[i], 1.414f, gain);
    }
}

void ParametricEq10Band::reset() noexcept {
    for (auto& f : _filters) {
        f.reset();
    }
}

void ParametricEq10Band::process(float* interleavedLR, int32_t frameCount) noexcept {
    for (int32_t i = 0; i < frameCount; ++i) {
        float l = interleavedLR[i * 2] * _preampGain;
        float r = interleavedLR[i * 2 + 1] * _preampGain;
        for (auto& f : _filters) {
            f.processSample(l, r);
        }
        interleavedLR[i * 2] = l;
        interleavedLR[i * 2 + 1] = r;
    }
}

FurinaParametricBand ArbitraryParametricEq::adjustVoicingBand(const FurinaParametricBand& band) noexcept {
    FurinaParametricBand out = band;
    if (!out.enabled) return out;
    // Perceptual voicing: ease broad midrange cuts (250..4kHz) and soften high peaks slightly
    if (out.freqHz >= 250.0f && out.freqHz <= 4000.0f && out.gainDb < -1.0f && out.q < 2.0f) {
        out.gainDb *= 0.68f;
    } else if (out.gainDb > 3.5f) {
        out.gainDb *= 0.82f;
    }
    return out;
}

float ArbitraryParametricEq::adjustVoicingPreamp(float origPreampDb, const FurinaParametricBand* bands, int32_t count) noexcept {
    if (!bands || count <= 0) return origPreampDb;
    float maxBoost = 0.0f;
    for (int32_t i = 0; i < count; ++i) {
        const auto adj = adjustVoicingBand(bands[i]);
        if (adj.enabled && adj.gainDb > maxBoost) maxBoost = adj.gainDb;
    }
    return std::clamp(-maxBoost * 0.85f, -18.0f, 6.0f);
}

void ArbitraryParametricEq::configure(
    float sampleRate,
    float preampDb,
    const FurinaParametricBand* bands,
    int32_t bandCount,
    float tiltDb,
    float strengthPercent,
    bool applyVoicingAdjustment
) noexcept {
    const float sr = std::max(sampleRate, 8000.0f);
    const float strength = std::clamp(strengthPercent, 0.0f, 200.0f) / 100.0f;
    const float effectivePreamp = applyVoicingAdjustment
        ? adjustVoicingPreamp(preampDb, bands, bandCount)
        : preampDb;
    _preampDb = std::clamp(effectivePreamp * strength, -24.0f, 12.0f);
    _preampGain = dbToLinear(_preampDb);

    _count = std::clamp<int32_t>(bandCount, 0, static_cast<int32_t>(kMaxBands));
    for (int32_t i = 0; i < static_cast<int32_t>(kMaxBands); ++i) {
        if (i >= _count || !bands || !bands[i].enabled) {
            _active[static_cast<size_t>(i)] = false;
            continue;
        }
        const FurinaParametricBand b = applyVoicingAdjustment ? adjustVoicingBand(bands[i]) : bands[i];
        const float freq = std::clamp(b.freqHz, 20.0f, sr * 0.485f);
        const float q = std::clamp(b.q, 0.1f, 20.0f);
        const float gain = std::clamp(b.gainDb * strength, -24.0f, 24.0f);
        _scopes[static_cast<size_t>(i)] = std::clamp(b.scope, 0, 4);
        _active[static_cast<size_t>(i)] = true;

        auto& flt = _filters[static_cast<size_t>(i)];
        switch (b.filterType) {
            case 1: flt.setLowShelf(sr, freq, q, gain); break;
            case 2: flt.setHighShelf(sr, freq, q, gain); break;
            case 3: flt.setLowPass(sr, freq, q); break;
            case 4: flt.setHighPass(sr, freq, q); break;
            case 5: flt.setNotch(sr, freq, q); break;
            case 0:
            default: flt.setPeaking(sr, freq, q, gain); break;
        }
    }

    const float tilt = std::clamp(tiltDb, -6.0f, 6.0f);
    _hasTilt = std::fabs(tilt) > 0.05f;
    _tiltLow.setLowShelf(sr, 220.0f, 0.55f, -tilt * 0.5f);
    _tiltHigh.setHighShelf(sr, 2800.0f, 0.55f, tilt * 0.5f);
}

void ArbitraryParametricEq::reset() noexcept {
    for (auto& f : _filters) f.reset();
    _tiltLow.reset();
    _tiltHigh.reset();
}

void ArbitraryParametricEq::process(float* interleavedLR, int32_t frameCount) noexcept {
    if (!interleavedLR || frameCount <= 0) return;
    for (int32_t i = 0; i < frameCount; ++i) {
        float l = interleavedLR[i * 2] * _preampGain;
        float r = interleavedLR[i * 2 + 1] * _preampGain;

        if (_hasTilt) {
            _tiltLow.processSample(l, r);
            _tiltHigh.processSample(l, r);
        }

        for (int32_t b = 0; b < _count; ++b) {
            if (!_active[static_cast<size_t>(b)]) continue;
            auto& flt = _filters[static_cast<size_t>(b)];
            switch (_scopes[static_cast<size_t>(b)]) {
                case 1: flt.processLeft(l); break;
                case 2: flt.processRight(r); break;
                case 3: { // Mid only
                    float m = 0.5f * (l + r);
                    const float s = 0.5f * (l - r);
                    flt.processLeft(m);
                    l = m + s; r = m - s;
                    break;
                }
                case 4: { // Side only
                    const float m = 0.5f * (l + r);
                    float s = 0.5f * (l - r);
                    flt.processRight(s);
                    l = m + s; r = m - s;
                    break;
                }
                case 0:
                default:
                    flt.processSample(l, r);
                    break;
            }
        }
        interleavedLR[i * 2] = l;
        interleavedLR[i * 2 + 1] = r;
    }
}

float ArbitraryParametricEq::magnitudeDbAt(float sampleRate, float freqHz) const noexcept {
    float db = _preampDb;
    if (_hasTilt) {
        db += _tiltLow.magnitudeDbAt(sampleRate, freqHz);
        db += _tiltHigh.magnitudeDbAt(sampleRate, freqHz);
    }
    for (int32_t b = 0; b < _count; ++b) {
        if (_active[static_cast<size_t>(b)]) {
            db += _filters[static_cast<size_t>(b)].magnitudeDbAt(sampleRate, freqHz);
        }
    }
    return db;
}

void DynamicsCompressor::configure(float sampleRate, float thresholdDb, float ratio, float attackMs, float releaseMs, float makeupDb) noexcept {
    _thresholdDb = std::clamp(thresholdDb, -60.0f, 0.0f);
    _ratio = std::clamp(ratio, 1.0f, 20.0f);
    const float sr = std::max(sampleRate, 8000.0f);
    _attackCoeff = std::exp(-1.0f / (std::max(attackMs, 0.1f) * 0.001f * sr));
    _releaseCoeff = std::exp(-1.0f / (std::max(releaseMs, 1.0f) * 0.001f * sr));
    _makeupGain = dbToLinear(std::clamp(makeupDb, -12.0f, 24.0f));
}

void DynamicsCompressor::reset() noexcept {
    _envelope = 0.0f;
}

void DynamicsCompressor::process(float* interleavedLR, int32_t frameCount) noexcept {
    for (int32_t i = 0; i < frameCount; ++i) {
        const float l = interleavedLR[i * 2];
        const float r = interleavedLR[i * 2 + 1];
        const float level = std::max(std::fabs(l), std::fabs(r));

        if (level > _envelope) {
            _envelope = _attackCoeff * _envelope + (1.0f - _attackCoeff) * level;
        } else {
            _envelope = _releaseCoeff * _envelope + (1.0f - _releaseCoeff) * level;
        }

        const float envDb = linearToDb(_envelope);
        float gainDb = 0.0f;
        if (envDb > _thresholdDb) {
            gainDb = (_thresholdDb + (envDb - _thresholdDb) / _ratio) - envDb;
        }
        const float g = dbToLinear(gainDb) * _makeupGain;
        interleavedLR[i * 2] = l * g;
        interleavedLR[i * 2 + 1] = r * g;
    }
}

void TruePeakLimiter::configure(float sampleRate, float ceilingDb) noexcept {
    _ceiling = dbToLinear(std::clamp(ceilingDb, -6.0f, 0.0f));
    const float sr = std::max(sampleRate, 8000.0f);
    _releaseCoeff = std::exp(-1.0f / (0.050f * sr)); // 50 ms release
}

void TruePeakLimiter::reset() noexcept {
    _gainReduction = 1.0f;
    _protecting = false;
}

void TruePeakLimiter::process(float* interleavedLR, int32_t frameCount) noexcept {
    bool protectedAny = false;
    for (int32_t i = 0; i < frameCount; ++i) {
        const float l = interleavedLR[i * 2];
        const float r = interleavedLR[i * 2 + 1];
        const float peak = std::max(std::fabs(l), std::fabs(r));
        const float targetGain = (peak > _ceiling && peak > 1e-9f) ? (_ceiling / peak) : 1.0f;

        if (targetGain < 0.999f) {
            protectedAny = true;
        }
        if (targetGain < _gainReduction) {
            _gainReduction = targetGain;
        } else {
            _gainReduction = _releaseCoeff * _gainReduction + (1.0f - _releaseCoeff) * targetGain;
        }

        interleavedLR[i * 2] = std::clamp(l * _gainReduction, -_ceiling, _ceiling);
        interleavedLR[i * 2 + 1] = std::clamp(r * _gainReduction, -_ceiling, _ceiling);
    }
    _protecting = protectedAny || (_gainReduction < 0.995f);
}

void BauerCrossfeed::configure(float sampleRate, float level, float cutoffHz) noexcept {
    _feed = std::clamp(level, 0.0f, 0.7f);
    _direct = 1.0f - _feed * 0.45f;
    _lowpass.setLowPass(sampleRate, std::clamp(cutoffHz, 200.0f, 2000.0f), 0.707f);
}

void BauerCrossfeed::reset() noexcept {
    _lowpass.reset();
}

void BauerCrossfeed::process(float* interleavedLR, int32_t frameCount) noexcept {
    for (int32_t i = 0; i < frameCount; ++i) {
        const float l = interleavedLR[i * 2];
        const float r = interleavedLR[i * 2 + 1];
        float lpL = l;
        float lpR = r;
        _lowpass.processSample(lpL, lpR);

        interleavedLR[i * 2] = l * _direct + lpR * _feed;
        interleavedLR[i * 2 + 1] = r * _direct + lpL * _feed;
    }
}

void DeEsserProcessor::configure(float sampleRate, float freqHz, float thresholdDb, float amount) noexcept {
    const float sr = std::max(sampleRate, 8000.0f);
    _sidechainBp.setPeaking(sr, std::clamp(freqHz, 3000.0f, 11000.0f), 2.2f, 12.0f);
    _threshold = dbToLinear(std::clamp(thresholdDb, -48.0f, 0.0f));
    _amount = std::clamp(amount, 0.0f, 1.0f);
    _attackCoeff = std::exp(-1.0f / (0.002f * sr));
    _releaseCoeff = std::exp(-1.0f / (0.045f * sr));
}

void DeEsserProcessor::reset() noexcept {
    _sidechainBp.reset();
    _envelope = 0.0f;
}

void DeEsserProcessor::process(float* interleavedLR, int32_t frameCount) noexcept {
    for (int32_t i = 0; i < frameCount; ++i) {
        const float l = interleavedLR[i * 2];
        const float r = interleavedLR[i * 2 + 1];
        float scL = l, scR = r;
        _sidechainBp.processSample(scL, scR);
        const float sibLevel = std::max(std::fabs(scL - l), std::fabs(scR - r));
        if (sibLevel > _envelope) {
            _envelope = _attackCoeff * _envelope + (1.0f - _attackCoeff) * sibLevel;
        } else {
            _envelope = _releaseCoeff * _envelope + (1.0f - _releaseCoeff) * sibLevel;
        }
        float gain = 1.0f;
        if (_envelope > _threshold && _envelope > 1e-9f) {
            const float over = (_envelope - _threshold) / _envelope;
            gain = 1.0f - std::clamp(over * _amount * 0.85f, 0.0f, 0.85f);
        }
        interleavedLR[i * 2] = l * gain;
        interleavedLR[i * 2 + 1] = r * gain;
    }
}

void MultibandCompressor3Band::configure(float sampleRate, float thresholdDb, float ratio, float lowGainDb, float midGainDb, float highGainDb) noexcept {
    const float sr = std::max(sampleRate, 8000.0f);
    _lowLp.setLowPass(sr, 250.0f, 0.707f);
    _highHp.setLowPass(sr, 3500.0f, 0.707f); // used to split mid vs high: high = x - lp3500(x)
    _thresholdDb = std::clamp(thresholdDb, -48.0f, 0.0f);
    _ratio = std::clamp(ratio, 1.0f, 12.0f);
    _lowGain = dbToLinear(std::clamp(lowGainDb, -12.0f, 12.0f));
    _midGain = dbToLinear(std::clamp(midGainDb, -12.0f, 12.0f));
    _highGain = dbToLinear(std::clamp(highGainDb, -12.0f, 12.0f));
    _attackCoeff = std::exp(-1.0f / (0.008f * sr));
    _releaseCoeff = std::exp(-1.0f / (0.110f * sr));
}

void MultibandCompressor3Band::reset() noexcept {
    _lowLp.reset();
    _highHp.reset();
    _envLow = _envMid = _envHigh = 0.0f;
}

void MultibandCompressor3Band::process(float* interleavedLR, int32_t frameCount) noexcept {
    auto compressGain = [&](float level, float& env) noexcept -> float {
        if (level > env) env = _attackCoeff * env + (1.0f - _attackCoeff) * level;
        else env = _releaseCoeff * env + (1.0f - _releaseCoeff) * level;
        const float db = linearToDb(env);
        if (db > _thresholdDb) {
            return dbToLinear((_thresholdDb + (db - _thresholdDb) / _ratio) - db);
        }
        return 1.0f;
    };

    for (int32_t i = 0; i < frameCount; ++i) {
        const float inL = interleavedLR[i * 2];
        const float inR = interleavedLR[i * 2 + 1];

        float lowL = inL, lowR = inR;
        _lowLp.processSample(lowL, lowR);

        float lpHighL = inL, lpHighR = inR;
        _highHp.processSample(lpHighL, lpHighR);

        const float highL = inL - lpHighL;
        const float highR = inR - lpHighR;
        const float midL = lpHighL - lowL;
        const float midR = lpHighR - lowR;

        const float gL = compressGain(std::max(std::fabs(lowL), std::fabs(lowR)), _envLow) * _lowGain;
        const float gM = compressGain(std::max(std::fabs(midL), std::fabs(midR)), _envMid) * _midGain;
        const float gH = compressGain(std::max(std::fabs(highL), std::fabs(highR)), _envHigh) * _highGain;

        interleavedLR[i * 2] = lowL * gL + midL * gM + highL * gH;
        interleavedLR[i * 2 + 1] = lowR * gL + midR * gM + highR * gH;
    }
}

void NeoverbProcessor::configure(float sampleRate, float roomSize, float damping, float mix) noexcept {
    const float scale = std::clamp(sampleRate / 44100.0f, 0.5f, 2.0f);
    constexpr std::array<size_t, kNumCombs> baseL{1116, 1188, 1277, 1356};
    constexpr std::array<size_t, kNumCombs> baseR{1139, 1211, 1300, 1379};
    for (size_t c = 0; c < kNumCombs; ++c) {
        _combLenL[c] = std::clamp<size_t>(static_cast<size_t>(baseL[c] * scale), 64, 2047);
        _combLenR[c] = std::clamp<size_t>(static_cast<size_t>(baseR[c] * scale), 64, 2047);
    }
    _feedback = 0.60f + std::clamp(roomSize, 0.0f, 1.0f) * 0.34f;
    _damp = std::clamp(damping, 0.0f, 0.9f) * 0.65f;
    _mix = std::clamp(mix, 0.0f, 1.0f);
}

void NeoverbProcessor::reset() noexcept {
    for (auto& b : _combBufL) b.fill(0.0f);
    for (auto& b : _combBufR) b.fill(0.0f);
    for (auto& b : _apBufL) b.fill(0.0f);
    for (auto& b : _apBufR) b.fill(0.0f);
    _combPosL.fill(0); _combPosR.fill(0);
    _combFilterL.fill(0.0f); _combFilterR.fill(0.0f);
    _apPosL.fill(0); _apPosR.fill(0);
}

void NeoverbProcessor::process(float* interleavedLR, int32_t frameCount) noexcept {
    const float dry = 1.0f - _mix * 0.5f;
    const float wet = _mix * 0.25f;
    for (int32_t i = 0; i < frameCount; ++i) {
        const float inL = interleavedLR[i * 2];
        const float inR = interleavedLR[i * 2 + 1];
        const float input = (inL + inR) * 0.5f;

        float outL = 0.0f, outR = 0.0f;
        for (size_t c = 0; c < kNumCombs; ++c) {
            const size_t pL = _combPosL[c];
            const float bufL = _combBufL[c][pL];
            _combFilterL[c] = bufL * (1.0f - _damp) + _combFilterL[c] * _damp;
            _combBufL[c][pL] = input + _combFilterL[c] * _feedback;
            _combPosL[c] = (pL + 1) % _combLenL[c];
            outL += bufL;

            const size_t pR = _combPosR[c];
            const float bufR = _combBufR[c][pR];
            _combFilterR[c] = bufR * (1.0f - _damp) + _combFilterR[c] * _damp;
            _combBufR[c][pR] = input + _combFilterR[c] * _feedback;
            _combPosR[c] = (pR + 1) % _combLenR[c];
            outR += bufR;
        }

        for (size_t a = 0; a < kNumAllpass; ++a) {
            const size_t pL = _apPosL[a];
            const float bL = _apBufL[a][pL];
            const float vL = -outL + bL;
            _apBufL[a][pL] = outL + bL * 0.5f;
            _apPosL[a] = (pL + 1) % _apLenL[a];
            outL = vL;

            const size_t pR = _apPosR[a];
            const float bR = _apBufR[a][pR];
            const float vR = -outR + bR;
            _apBufR[a][pR] = outR + bR * 0.5f;
            _apPosR[a] = (pR + 1) % _apLenR[a];
            outR = vR;
        }

        interleavedLR[i * 2] = inL * dry + outL * wet;
        interleavedLR[i * 2 + 1] = inR * dry + outR * wet;
    }
}

} // namespace furina
