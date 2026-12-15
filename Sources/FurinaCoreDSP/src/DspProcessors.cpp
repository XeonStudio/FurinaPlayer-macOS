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

template <size_t MaxDelay>
void NeoverbFdnTank<MaxDelay>::reset() noexcept {
    for (auto& b : delayBuf) b.fill(0.0f);
    writePos.fill(0);
    xoLpState.fill(0.0f);
    dampState.fill(0.0f);
    for (auto& b : apBufL) b.fill(0.0f);
    for (auto& b : apBufR) b.fill(0.0f);
    apPosL.fill(0);
    apPosR.fill(0);
    attackEnv = 0.0f;
}

template <size_t MaxDelay>
void NeoverbFdnTank<MaxDelay>::configure(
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
) noexcept {
    const float sr = std::max(sampleRate, 8000.0f);
    const float srScale = std::clamp(sr / 48000.0f, 0.25f, 4.0f);
    const float sizeScale = std::clamp(0.45f + sizeParam * 0.07f, 0.4f, 2.6f);
    const float typeScale = (tankType == 1) ? 1.12f : (tankType == 2 ? 0.90f : 1.0f);
    const float t60 = std::clamp(spaceSeconds, 0.15f, 20.0f);

    for (size_t c = 0; c < kChannels; ++c) {
        const size_t rawLen = static_cast<size_t>(static_cast<float>(baseDelays[c]) * srScale * sizeScale * typeScale);
        delayLen[c] = std::clamp<size_t>(rawLen, 128, MaxDelay - 8);
        if (writePos[c] >= delayLen[c]) {
            writePos[c] %= delayLen[c];
        }
        const float effectiveDelaySec = static_cast<float>(delayLen[c]) * 0.88f / sr;
        const float g = std::pow(10.0f, -3.0f * effectiveDelaySec / t60);
        decayGain[c] = std::clamp(g, 0.10f, 0.985f);
    }

    for (size_t a = 0; a < kAllpassCount; ++a) {
        apLenL[a] = std::clamp<size_t>(static_cast<size_t>(static_cast<float>(baseApL[a]) * srScale), 32, 1023);
        apLenR[a] = std::clamp<size_t>(static_cast<size_t>(static_cast<float>(baseApR[a]) * srScale), 32, 1023);
        if (apPosL[a] >= apLenL[a]) apPosL[a] %= apLenL[a];
        if (apPosR[a] >= apLenR[a]) apPosR[a] %= apLenR[a];
    }

    diffusionGain = std::clamp(diffusionPct, 0.0f, 100.0f) * 0.0062f;

    const float xoFreq = std::clamp(crossoverHz, 60.0f, std::min(6000.0f, sr * 0.42f));
    xoAlpha = std::clamp(1.0f - std::exp(-2.0f * kPi * xoFreq / sr), 0.001f, 0.99f);

    const float dampFreq = std::clamp(dampingHz, 250.0f, std::min(19000.0f, sr * 0.46f));
    dampAlpha = std::clamp(1.0f - std::exp(-2.0f * kPi * dampFreq / sr), 0.005f, 0.995f);

    // hiLoBalance: 0.0 = warm/low-dominant, 0.5 = balanced, 1.0 = bright/high-dominant
    const float bal = std::clamp(hiLoBalance, 0.0f, 1.0f);
    loScale = std::clamp(1.12f - bal * 0.36f, 0.65f, 1.15f);
    hiScale = std::clamp(0.55f + bal * 0.55f, 0.45f, 1.10f);

    const float atkNorm = std::clamp(attackPct, 0.0f, 100.0f) * 0.01f;
    attackDepth = atkNorm * 0.65f;
    const float atkMs = 5.0f + atkNorm * 95.0f;
    attackCoeff = std::exp(-1.0f / (atkMs * 0.001f * sr));
}

template <size_t MaxDelay>
void NeoverbFdnTank<MaxDelay>::processSample(float inL, float inR, const std::array<float, kChannels>& modSamples, float& outL, float& outR) noexcept {
    const float inLevel = std::max(std::fabs(inL), std::fabs(inR));
    attackEnv = attackCoeff * attackEnv + (1.0f - attackCoeff) * inLevel;
    float atkGain = 1.0f;
    if (attackDepth > 0.001f && inLevel > attackEnv && inLevel > 1e-6f) {
        const float ratio = std::clamp(attackEnv / inLevel, 0.0f, 1.0f);
        atkGain = (1.0f - attackDepth) + attackDepth * ratio;
    }
    float diffL = inL * atkGain;
    float diffR = inR * atkGain;

    for (size_t a = 0; a < kAllpassCount; ++a) {
        const size_t pL = apPosL[a];
        const float bufL = apBufL[a][pL];
        const float vnL = diffL - diffusionGain * bufL;
        apBufL[a][pL] = vnL;
        diffL = bufL + diffusionGain * vnL;
        apPosL[a] = (pL + 1) % apLenL[a];

        const size_t pR = apPosR[a];
        const float bufR = apBufR[a][pR];
        const float vnR = diffR - diffusionGain * bufR;
        apBufR[a][pR] = vnR;
        diffR = bufR + diffusionGain * vnR;
        apPosR[a] = (pR + 1) % apLenR[a];
    }

    std::array<float, kChannels> taps{};
    std::array<float, kChannels> filtered{};
    for (size_t c = 0; c < kChannels; ++c) {
        const size_t len = delayLen[c];
        const float margin = static_cast<float>(std::min<size_t>(160, len / 8));
        const float mod = std::clamp(modSamples[c], -margin * 0.65f, margin * 0.65f);
        const float d = std::clamp(static_cast<float>(len) - margin + mod, 8.0f, static_cast<float>(len - 4));
        float readPos = static_cast<float>(writePos[c]) - d;
        while (readPos < 0.0f) readPos += static_cast<float>(len);
        const size_t idx0 = static_cast<size_t>(readPos) % len;
        const size_t idx1 = (idx0 + 1) % len;
        const float frac = readPos - std::floor(readPos);
        const float tap = delayBuf[c][idx0] * (1.0f - frac) + delayBuf[c][idx1] * frac;
        taps[c] = tap;

        xoLpState[c] += xoAlpha * (tap - xoLpState[c]);
        if (std::fabs(xoLpState[c]) < 1e-20f) xoLpState[c] = 0.0f;
        const float lo = xoLpState[c];
        const float hi = tap - lo;
        dampState[c] += dampAlpha * (hi - dampState[c]);
        if (std::fabs(dampState[c]) < 1e-20f) dampState[c] = 0.0f;

        const float fbVal = (lo * loScale + dampState[c] * hiScale) * decayGain[c];
        filtered[c] = std::clamp(fbVal, -4.0f, 4.0f);
    }

    // 4-channel unitary Hadamard matrix H4 * 0.5
    const float h0 = 0.5f * (filtered[0] + filtered[1] + filtered[2] + filtered[3]);
    const float h1 = 0.5f * (filtered[0] - filtered[1] + filtered[2] - filtered[3]);
    const float h2 = 0.5f * (filtered[0] + filtered[1] - filtered[2] - filtered[3]);
    const float h3 = 0.5f * (filtered[0] - filtered[1] - filtered[2] + filtered[3]);

    const std::array<float, kChannels> mixed{
        h0 + diffL * 0.5f,
        h1 + diffR * 0.5f,
        h2 + diffL * 0.5f,
        h3 + diffR * 0.5f
    };

    for (size_t c = 0; c < kChannels; ++c) {
        float val = mixed[c];
        if (std::fabs(val) < 1e-20f) val = 0.0f;
        delayBuf[c][writePos[c]] = val;
        writePos[c] = (writePos[c] + 1) % delayLen[c];
    }

    outL = 0.5f * (taps[0] + taps[2] - 0.35f * taps[1]);
    outR = 0.5f * (taps[1] + taps[3] - 0.35f * taps[0]);
}

void NeoverbProcessor::configureParametricBiquad(StereoBiquad& biquad, float sampleRate, const FurinaParametricBand& band) noexcept {
    const float sr = std::max(sampleRate, 8000.0f);
    const float freq = std::clamp(band.freqHz, 20.0f, sr * 0.485f);
    const float q = std::clamp(band.q, 0.1f, 20.0f);
    const float gain = std::clamp(band.gainDb, -24.0f, 24.0f);
    switch (band.filterType) {
        case 1: biquad.setLowShelf(sr, freq, q, gain); break;
        case 2: biquad.setHighShelf(sr, freq, q, gain); break;
        case 3: biquad.setLowPass(sr, freq, q); break;
        case 4: biquad.setHighPass(sr, freq, q); break;
        case 5: biquad.setNotch(sr, freq, q); break;
        case 0:
        default: biquad.setPeaking(sr, freq, q, gain); break;
    }
}

void NeoverbProcessor::configure(float sampleRate, float roomSize, float damping, float mix) noexcept {
    FurinaNeoverbConfig legacy{};
    legacy.enabled = true;
    legacy.blendX = 0.5f;
    legacy.blendY = 0.65f;
    legacy.reflectionsSpace = 20.0f + std::clamp(roomSize, 0.0f, 1.0f) * 40.0f;
    legacy.reflectionsTimeMs = 18.0f + std::clamp(roomSize, 0.0f, 1.0f) * 45.0f;
    legacy.reflectionsSize = 5.0f + std::clamp(roomSize, 0.0f, 1.0f) * 8.0f;
    legacy.reflectionsDiffusion = 85.0f;
    legacy.reflectionsAngle = 35.0f;
    legacy.reflectionsLowpassHz = 2500.0f + (1.0f - std::clamp(damping, 0.0f, 1.0f)) * 9000.0f;
    legacy.plateSpace = 0.55f + std::clamp(roomSize, 0.0f, 1.0f) * 2.2f;
    legacy.plateSize = 6.0f + std::clamp(roomSize, 0.0f, 1.0f) * 6.0f;
    legacy.plateDiffusion = 45.0f;
    legacy.plateAttackPct = 20.0f;
    legacy.plateCrossoverHz = 400.0f;
    legacy.plateHiLoBalance = 0.5f - std::clamp(damping, 0.0f, 1.0f) * 0.35f;
    legacy.plateDampingHz = 1800.0f + (1.0f - std::clamp(damping, 0.0f, 1.0f)) * 10000.0f;
    legacy.hallSpace = 0.85f + std::clamp(roomSize, 0.0f, 1.0f) * 3.8f;
    legacy.hallSize = 8.0f + std::clamp(roomSize, 0.0f, 1.0f) * 10.0f;
    legacy.hallDiffusion = 35.0f;
    legacy.hallAttackPct = 35.0f;
    legacy.hallCrossoverHz = 550.0f;
    legacy.hallHiLoBalance = 0.5f - std::clamp(damping, 0.0f, 1.0f) * 0.35f;
    legacy.hallDampingHz = 1600.0f + (1.0f - std::clamp(damping, 0.0f, 1.0f)) * 10000.0f;
    legacy.modMode = 0;
    legacy.modRateHz = 0.45f;
    legacy.modDepthPct = 20.0f;
    legacy.preDelayMs = 8.0f;
    legacy.smoothPct = 50.0f;
    legacy.dryWetPct = std::clamp(mix, 0.0f, 1.0f) * 100.0f;
    legacy.levelDb = 0.0f;
    configure(sampleRate, legacy);
}

void NeoverbProcessor::configure(float sampleRate, const FurinaNeoverbConfig& cfg) noexcept {
    const float sr = std::max(sampleRate, 8000.0f);
    const float srScale = std::clamp(sr / 48000.0f, 0.25f, 4.0f);

    // Bilinear 3-engine blend: Top (y=0) = Early Reflections, Bottom-Left (x=0,y=1) = Plate, Bottom-Right (x=1,y=1) = Hall
    const float bx = std::clamp(cfg.blendX, 0.0f, 1.0f);
    const float by = std::clamp(cfg.blendY, 0.0f, 1.0f);
    _wRefl = 1.0f - by;
    _wPlate = by * (1.0f - bx);
    _wHall = by * bx;

    // Pre-delay
    const float preDelayMs = std::clamp(cfg.preDelayMs, 0.0f, 500.0f);
    _preDelayFrames = std::clamp<size_t>(static_cast<size_t>(preDelayMs * 0.001f * sr), 0, kPreDelayMaxFrames - 1);

    // Early reflections 8-tap stereo buffer + exponential angle slope
    constexpr std::array<float, kNumErTaps> kTapRatios{0.07f, 0.14f, 0.23f, 0.34f, 0.47f, 0.62f, 0.79f, 0.97f};
    const float reflTimeMs = std::clamp(cfg.reflectionsTimeMs, 5.0f, 350.0f);
    const float reflSpaceScale = 0.55f + std::clamp(cfg.reflectionsSpace, 1.0f, 100.0f) * 0.012f;
    const float reflSizeScale = 0.70f + std::clamp(cfg.reflectionsSize, 1.0f, 40.0f) * 0.05f;
    const float spanSamples = std::clamp(reflTimeMs * 0.001f * sr * reflSpaceScale * reflSizeScale, 64.0f, static_cast<float>(kErMaxFrames - 64));

    const float angleNorm = std::clamp(cfg.reflectionsAngle, 0.0f, 90.0f) / 90.0f;
    const float slope = 0.06f + angleNorm * 0.36f;
    float energyL = 0.0f, energyR = 0.0f;
    for (size_t t = 0; t < kNumErTaps; ++t) {
        const size_t baseOff = std::clamp<size_t>(static_cast<size_t>(kTapRatios[t] * spanSamples), 8, kErMaxFrames - 48);
        const size_t stereoSkew = static_cast<size_t>((7.0f + static_cast<float>(t) * 4.5f) * srScale);
        _erTapOffsetL[t] = baseOff;
        _erTapOffsetR[t] = std::min<size_t>(baseOff + stereoSkew, kErMaxFrames - 8);

        const float env = std::exp(-slope * static_cast<float>(t));
        const float pan = (t % 2 == 0) ? (0.65f + 0.20f * angleNorm) : (0.35f - 0.15f * angleNorm);
        _erTapGainL[t] = env * pan;
        _erTapGainR[t] = env * (1.0f - pan);
        energyL += _erTapGainL[t] * _erTapGainL[t];
        energyR += _erTapGainR[t] * _erTapGainR[t];
    }
    const float normL = 1.0f / std::max(std::sqrt(energyL), 1e-4f);
    const float normR = 1.0f / std::max(std::sqrt(energyR), 1e-4f);
    for (size_t t = 0; t < kNumErTaps; ++t) {
        _erTapGainL[t] *= normL * 0.65f;
        _erTapGainR[t] *= normR * 0.65f;
    }

    _erApLenL[0] = std::clamp<size_t>(static_cast<size_t>(142.0f * srScale), 32, 1023);
    _erApLenL[1] = std::clamp<size_t>(static_cast<size_t>(379.0f * srScale), 32, 1023);
    _erApLenR[0] = std::clamp<size_t>(static_cast<size_t>(157.0f * srScale), 32, 1023);
    _erApLenR[1] = std::clamp<size_t>(static_cast<size_t>(401.0f * srScale), 32, 1023);
    for (size_t a = 0; a < kErApCount; ++a) {
        if (_erApPosL[a] >= _erApLenL[a]) _erApPosL[a] %= _erApLenL[a];
        if (_erApPosR[a] >= _erApLenR[a]) _erApPosR[a] %= _erApLenR[a];
    }
    _erDiffusionGain = std::clamp(cfg.reflectionsDiffusion, 0.0f, 100.0f) * 0.0062f;
    _erLowpass.setLowPass(sr, std::clamp(cfg.reflectionsLowpassHz, 200.0f, sr * 0.46f), 0.707f);

    // Plate & Hall 4-channel Hadamard FDNs
    constexpr std::array<size_t, 4> kPlateDelays{1381, 1693, 2029, 2411};
    constexpr std::array<size_t, 2> kPlateApL{163, 271};
    constexpr std::array<size_t, 2> kPlateApR{181, 293};
    _plateTank.configure(
        sr, cfg.plateSpace, cfg.plateType, cfg.plateSize, cfg.plateDiffusion,
        cfg.plateAttackPct, cfg.plateCrossoverHz, cfg.plateHiLoBalance, cfg.plateDampingHz,
        kPlateDelays, kPlateApL, kPlateApR
    );

    constexpr std::array<size_t, 4> kHallDelays{2293, 2857, 3491, 4177};
    constexpr std::array<size_t, 2> kHallApL{211, 353};
    constexpr std::array<size_t, 2> kHallApR{227, 379};
    _hallTank.configure(
        sr, cfg.hallSpace, cfg.hallType, cfg.hallSize, cfg.hallDiffusion,
        cfg.hallAttackPct, cfg.hallCrossoverHz, cfg.hallHiLoBalance, cfg.hallDampingHz,
        kHallDelays, kHallApL, kHallApR
    );

    // Pre-EQ & Reverb-EQ (3 bands each)
    _preEqEnabled = cfg.preEqEnabled;
    for (size_t i = 0; i < 3; ++i) {
        _preEqActive[i] = cfg.preEqEnabled && cfg.preEqBands[i].enabled;
        if (_preEqActive[i]) {
            configureParametricBiquad(_preEqFilters[i], sr, cfg.preEqBands[i]);
        }
    }

    _reverbEqEnabled = cfg.reverbEqEnabled;
    for (size_t i = 0; i < 3; ++i) {
        _reverbEqActive[i] = cfg.reverbEqEnabled && cfg.reverbEqBands[i].enabled;
        if (_reverbEqActive[i]) {
            configureParametricBiquad(_reverbEqFilters[i], sr, cfg.reverbEqBands[i]);
        }
    }

    _autoCutEnabled = cfg.autoCutEnabled;
    _autoCutHpf.setHighPass(sr, 95.0f, 0.707f);
    _autoCutMudDip.setPeaking(sr, 280.0f, 0.85f, -3.5f);

    // LFO modulation
    _modMode = cfg.modMode;
    const float modRate = std::clamp(cfg.modRateHz, 0.05f, 10.0f);
    _modPhaseInc = modRate / sr;
    _modDepthSamples = std::clamp(cfg.modDepthPct, 0.0f, 100.0f) * 0.01f * (0.0025f * sr);
    _modRandAlpha = std::clamp(1.0f - std::exp(-2.0f * kPi * (modRate * 2.5f) / sr), 0.0001f, 0.5f);

    // Smooth transient softener
    _smoothAmount = std::clamp(cfg.smoothPct, 0.0f, 100.0f) * 0.01f;
    _smoothAttackCoeff = std::exp(-1.0f / (0.035f * sr));
    _smoothReleaseCoeff = std::exp(-1.0f / (0.140f * sr));

    // Unmask sidechain ducking
    _unmaskEnabled = cfg.unmaskEnabled;
    _unmaskAmount = std::clamp(cfg.unmaskAmountPct, 0.0f, 100.0f) * 0.01f;
    _unmaskAttackCoeff = std::exp(-1.0f / (0.006f * sr));
    _unmaskReleaseCoeff = std::exp(-1.0f / (0.150f * sr));

    // Dry/Wet + Output level
    const float wetNorm = std::clamp(cfg.dryWetPct, 0.0f, 100.0f) * 0.01f;
    _dryGain = std::cos(wetNorm * 0.5f * kPi);
    _wetGain = std::sin(wetNorm * 0.5f * kPi);
    _levelGain = dbToLinear(std::clamp(cfg.levelDb, -24.0f, 12.0f));
}

void NeoverbProcessor::reset() noexcept {
    _preDelayBufL.fill(0.0f);
    _preDelayBufR.fill(0.0f);
    _preDelayWritePos = 0;

    _erBufL.fill(0.0f);
    _erBufR.fill(0.0f);
    _erWritePos = 0;
    for (auto& b : _erApBufL) b.fill(0.0f);
    for (auto& b : _erApBufR) b.fill(0.0f);
    _erApPosL.fill(0);
    _erApPosR.fill(0);
    _erLowpass.reset();

    _plateTank.reset();
    _hallTank.reset();

    for (auto& f : _preEqFilters) f.reset();
    for (auto& f : _reverbEqFilters) f.reset();
    _autoCutHpf.reset();
    _autoCutMudDip.reset();

    _modPhase = 0.0f;
    _modRandTarget.fill(0.0f);
    _modRandSmooth.fill(0.0f);
    _smoothEnv = 0.0f;
    _unmaskEnv = 0.0f;
}

void NeoverbProcessor::process(float* interleavedLR, int32_t frameCount) noexcept {
    if (!interleavedLR || frameCount <= 0) return;

    for (int32_t i = 0; i < frameCount; ++i) {
        const float dryL = interleavedLR[i * 2];
        const float dryR = interleavedLR[i * 2 + 1];

        // 1. Pre-delay ring
        _preDelayBufL[_preDelayWritePos] = dryL;
        _preDelayBufR[_preDelayWritePos] = dryR;
        const size_t pdReadPos = (_preDelayWritePos + kPreDelayMaxFrames - _preDelayFrames) % kPreDelayMaxFrames;
        float preL = _preDelayBufL[pdReadPos];
        float preR = _preDelayBufR[pdReadPos];
        _preDelayWritePos = (_preDelayWritePos + 1) % kPreDelayMaxFrames;

        // 2. Pre-EQ
        if (_preEqEnabled) {
            for (size_t b = 0; b < 3; ++b) {
                if (_preEqActive[b]) _preEqFilters[b].processSample(preL, preR);
            }
        }

        // 3. Smooth transient softening on reverb send
        const float sendPeak = std::max(std::fabs(preL), std::fabs(preR));
        if (sendPeak > _smoothEnv) {
            _smoothEnv = _smoothAttackCoeff * _smoothEnv + (1.0f - _smoothAttackCoeff) * sendPeak;
        } else {
            _smoothEnv = _smoothReleaseCoeff * _smoothEnv + (1.0f - _smoothReleaseCoeff) * sendPeak;
        }
        if (_smoothAmount > 0.001f && sendPeak > _smoothEnv && sendPeak > 1e-6f) {
            const float softGain = (1.0f - _smoothAmount * 0.55f) + (_smoothAmount * 0.55f) * std::clamp(_smoothEnv / sendPeak, 0.0f, 1.0f);
            preL *= softGain;
            preR *= softGain;
        }

        // 4. LFO modulation offsets for 4 FDN channels
        std::array<float, 4> modOffsets{};
        if (_modDepthSamples > 0.001f) {
            const float prevPhase = _modPhase;
            _modPhase += _modPhaseInc;
            if (_modPhase >= 1.0f) {
                _modPhase -= std::floor(_modPhase);
                if (_modMode == 1) {
                    for (size_t c = 0; c < 4; ++c) {
                        _rngState = _rngState * 1664525u + 1013904223u;
                        const float u = static_cast<float>(_rngState & 0xFFFFu) / 32767.5f - 1.0f;
                        _modRandTarget[c] = u;
                    }
                }
            } else if (_modMode == 1 && prevPhase == 0.0f) {
                for (size_t c = 0; c < 4; ++c) {
                    _rngState = _rngState * 1664525u + 1013904223u;
                    _modRandTarget[c] = static_cast<float>(_rngState & 0xFFFFu) / 32767.5f - 1.0f;
                }
            }
            for (size_t c = 0; c < 4; ++c) {
                if (_modMode == 1) {
                    _modRandSmooth[c] += _modRandAlpha * (_modRandTarget[c] - _modRandSmooth[c]);
                    modOffsets[c] = _modRandSmooth[c] * _modDepthSamples;
                } else {
                    const float ph = _modPhase + 0.25f * static_cast<float>(c);
                    modOffsets[c] = std::sin(2.0f * kPi * ph) * _modDepthSamples;
                }
            }
        }

        // 5. Early Reflections (8-tap stereo + 2x allpass diffuser + LPF)
        float erL = 0.0f, erR = 0.0f;
        _erBufL[_erWritePos] = preL;
        _erBufR[_erWritePos] = preR;
        if (_wRefl > 1e-4f) {
            for (size_t t = 0; t < kNumErTaps; ++t) {
                const size_t rL = (_erWritePos + kErMaxFrames - _erTapOffsetL[t]) % kErMaxFrames;
                const size_t rR = (_erWritePos + kErMaxFrames - _erTapOffsetR[t]) % kErMaxFrames;
                erL += _erBufL[rL] * _erTapGainL[t];
                erR += _erBufR[rR] * _erTapGainR[t];
            }
            for (size_t a = 0; a < kErApCount; ++a) {
                const size_t pL = _erApPosL[a];
                const float bL = _erApBufL[a][pL];
                const float vnL = erL - _erDiffusionGain * bL;
                _erApBufL[a][pL] = vnL;
                erL = bL + _erDiffusionGain * vnL;
                _erApPosL[a] = (pL + 1) % _erApLenL[a];

                const size_t pR = _erApPosR[a];
                const float bR = _erApBufR[a][pR];
                const float vnR = erR - _erDiffusionGain * bR;
                _erApBufR[a][pR] = vnR;
                erR = bR + _erDiffusionGain * vnR;
                _erApPosR[a] = (pR + 1) % _erApLenR[a];
            }
            _erLowpass.processSample(erL, erR);
        }
        _erWritePos = (_erWritePos + 1) % kErMaxFrames;

        // 6. Plate & Hall FDN tanks
        float plateL = 0.0f, plateR = 0.0f;
        if (_wPlate > 1e-4f) {
            _plateTank.processSample(preL, preR, modOffsets, plateL, plateR);
        }

        float hallL = 0.0f, hallR = 0.0f;
        if (_wHall > 1e-4f) {
            _hallTank.processSample(preL, preR, modOffsets, hallL, hallR);
        }

        // 7. Bilinear engine blend
        float wetL = erL * _wRefl + plateL * _wPlate + hallL * _wHall;
        float wetR = erR * _wRefl + plateR * _wPlate + hallR * _wHall;

        // 8. AutoCut + Reverb-EQ
        if (_autoCutEnabled) {
            _autoCutHpf.processSample(wetL, wetR);
            _autoCutMudDip.processSample(wetL, wetR);
        }
        if (_reverbEqEnabled) {
            for (size_t b = 0; b < 3; ++b) {
                if (_reverbEqActive[b]) _reverbEqFilters[b].processSample(wetL, wetR);
            }
        }

        // 9. Unmask sidechain ducking from dry energy
        if (_unmaskEnabled && _unmaskAmount > 0.001f) {
            const float dryLevel = std::max(std::fabs(dryL), std::fabs(dryR));
            if (dryLevel > _unmaskEnv) {
                _unmaskEnv = _unmaskAttackCoeff * _unmaskEnv + (1.0f - _unmaskAttackCoeff) * dryLevel;
            } else {
                _unmaskEnv = _unmaskReleaseCoeff * _unmaskEnv + (1.0f - _unmaskReleaseCoeff) * dryLevel;
            }
            const float duck = std::clamp(1.0f / (1.0f + _unmaskAmount * _unmaskEnv * 5.0f), 0.15f, 1.0f);
            wetL *= duck;
            wetR *= duck;
        }

        // 10. Dry/Wet + Wet Level
        interleavedLR[i * 2] = dryL * _dryGain + wetL * _wetGain * _levelGain;
        interleavedLR[i * 2 + 1] = dryR * _dryGain + wetR * _wetGain * _levelGain;
    }
}

} // namespace furina
