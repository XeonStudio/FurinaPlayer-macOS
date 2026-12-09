#include "ExtraDspProcessors.hpp"
#include <Accelerate/Accelerate.h>
#include <algorithm>
#include <cmath>
#include <cstring>

namespace furina {

namespace {
constexpr float kTwoPi = 6.28318530717958647692f;
} // namespace

// ============================================================================
// SoundEffectsProcessor (22 ECHO presets)
// ============================================================================

SoundEffectsProcessor::SoundEffectsProcessor()
    : _delayL(kDelayLen, 0.0f), _delayR(kDelayLen, 0.0f) {}

void SoundEffectsProcessor::configure(float sampleRate, int32_t presetId, float mix) noexcept {
    _sampleRate = std::max(sampleRate, 8000.0f);
    _presetId = std::clamp(presetId, 0, 22);
    _mix = std::clamp(mix, 0.0f, 1.5f);

    _eqLow.setLowShelf(_sampleRate, 120.0f, 0.7f, 0.0f);
    _eqMid.setPeaking(_sampleRate, 1500.0f, 1.0f, 0.0f);
    _eqHigh.setHighShelf(_sampleRate, 7000.0f, 0.7f, 0.0f);

    switch (_presetId) {
        case 1: // vocal
            _eqLow.setLowShelf(_sampleRate, 140.0f, 0.7f, -3.0f);
            _eqMid.setPeaking(_sampleRate, 2800.0f, 1.1f, 4.2f);
            _eqHigh.setHighShelf(_sampleRate, 9000.0f, 0.7f, 1.8f);
            break;
        case 2: // bass
            _eqLow.setLowShelf(_sampleRate, 95.0f, 0.7f, 6.2f);
            _eqMid.setPeaking(_sampleRate, 450.0f, 1.0f, -1.5f);
            _eqHigh.setHighShelf(_sampleRate, 8000.0f, 0.7f, 0.5f);
            break;
        case 3: // warm
            _eqLow.setLowShelf(_sampleRate, 160.0f, 0.7f, 3.2f);
            _eqMid.setPeaking(_sampleRate, 1200.0f, 1.0f, 1.0f);
            _eqHigh.setHighShelf(_sampleRate, 5500.0f, 0.7f, -3.5f);
            break;
        case 7: // tape
            _eqLow.setLowShelf(_sampleRate, 130.0f, 0.7f, 2.4f);
            _eqMid.setPeaking(_sampleRate, 900.0f, 1.0f, 1.2f);
            _eqHigh.setLowPass(_sampleRate, 7600.0f, 0.7f);
            break;
        case 12: // vinyl
            _eqLow.setHighPass(_sampleRate, 55.0f, 0.7f);
            _eqMid.setPeaking(_sampleRate, 1800.0f, 1.0f, 1.5f);
            _eqHigh.setLowPass(_sampleRate, 6800.0f, 0.7f);
            break;
        case 14: // deess
            _eqMid.setPeaking(_sampleRate, 6600.0f, 2.6f, -5.5f);
            break;
        case 19: // telephone
            _eqLow.setHighPass(_sampleRate, 380.0f, 0.9f);
            _eqMid.setPeaking(_sampleRate, 1400.0f, 1.1f, 4.0f);
            _eqHigh.setLowPass(_sampleRate, 3200.0f, 0.9f);
            break;
        default:
            break;
    }
}

void SoundEffectsProcessor::reset() noexcept {
    std::fill(_delayL.begin(), _delayL.end(), 0.0f);
    std::fill(_delayR.begin(), _delayR.end(), 0.0f);
    _delayPos = 0;
    _lfoPhase = 0.0;
    _envFollower = 0.0f;
    _prevL = _prevR = _lpL = _lpR = _holdL = _holdR = 0.0f;
    _holdCount = 0;
    _eqLow.reset();
    _eqMid.reset();
    _eqHigh.reset();
}

void SoundEffectsProcessor::process(float* interleavedLR, int32_t frameCount) noexcept {
    if (_presetId == 0 || _mix <= 0.005f || !interleavedLR || frameCount <= 0) return;

    double lfoRate = 1.0;
    switch (_presetId) {
        case 13: lfoRate = 0.45; break; // autopan
        case 15: lfoRate = 5.20; break; // tremolo
        case 16: lfoRate = 0.65; break; // phaser
        case 18: lfoRate = 0.38; break; // flanger
        default: lfoRate = 1.0; break;
    }
    const double lfoInc = kTwoPi * lfoRate / static_cast<double>(_sampleRate);
    const float blend = std::clamp(_mix, 0.0f, 1.0f);

    for (int32_t i = 0; i < frameCount; ++i) {
        const float inL = interleavedLR[i * 2];
        const float inR = interleavedLR[i * 2 + 1];

        _lfoPhase += lfoInc;
        if (_lfoPhase >= kTwoPi) _lfoPhase -= kTwoPi;
        const double lfo = std::sin(_lfoPhase);

        float fxL = inL;
        float fxR = inR;

        switch (_presetId) {
            case 1:  // vocal
            case 2:  // bass
            case 3:  // warm
            case 14: // deess
                _eqLow.processSample(fxL, fxR);
                _eqMid.processSample(fxL, fxR);
                _eqHigh.processSample(fxL, fxR);
                break;

            case 4: { // wide
                const float mid = 0.5f * (fxL + fxR);
                const float side = 0.5f * (fxL - fxR) * 1.65f;
                fxL = mid + side;
                fxR = mid - side;
                break;
            }

            case 7: // tape
                _eqLow.processSample(fxL, fxR);
                _eqMid.processSample(fxL, fxR);
                _eqHigh.processSample(fxL, fxR);
                fxL = std::tanh(fxL * 1.35f) * 0.92f;
                fxR = std::tanh(fxR * 1.35f) * 0.92f;
                break;

            case 8: { // night
                const float peak = std::max(std::fabs(fxL), std::fabs(fxR));
                _envFollower = _envFollower * 0.996f + peak * 0.004f;
                const float gain = peak > 0.22f
                    ? (0.22f + (peak - 0.22f) * 0.45f) / std::max(1e-4f, peak)
                    : 1.15f;
                fxL *= gain;
                fxR *= gain;
                break;
            }

            case 11: // tube
                fxL = std::tanh(fxL * 1.55f) / std::tanh(1.55f);
                fxR = std::tanh(fxR * 1.55f) / std::tanh(1.55f);
                break;

            case 12: { // vinyl
                _eqLow.processSample(fxL, fxR);
                _eqMid.processSample(fxL, fxR);
                _eqHigh.processSample(fxL, fxR);
                _rng ^= _rng << 13; _rng ^= _rng >> 17; _rng ^= _rng << 5;
                const float crackle = (_rng & 0xFFu) == 0u ? 0.008f : 0.0f;
                fxL += crackle;
                fxR += crackle * 0.6f;
                break;
            }

            case 13: { // autopan
                const float p = static_cast<float>(0.5 + 0.42 * lfo);
                fxL *= 1.3f * (1.0f - p);
                fxR *= 1.3f * p;
                break;
            }

            case 15: { // tremolo
                const float mod = static_cast<float>(0.62 + 0.38 * lfo);
                fxL *= mod;
                fxR *= mod;
                break;
            }

            case 17: { // transient
                const float peak = std::max(std::fabs(fxL), std::fabs(fxR));
                _envFollower = _envFollower * 0.994f + peak * 0.006f;
                const float boost = peak > _envFollower * 1.4f ? 1.32f : 0.95f;
                fxL *= boost;
                fxR *= boost;
                break;
            }

            case 19: // telephone
                _eqLow.processSample(fxL, fxR);
                _eqMid.processSample(fxL, fxR);
                _eqHigh.processSample(fxL, fxR);
                fxL = std::tanh(fxL * 2.1f) * 0.72f;
                fxR = std::tanh(fxR * 2.1f) * 0.72f;
                break;

            case 20: // digital (retro bitcrush + hold)
                if (_holdCount++ % 4 == 0) {
                    _holdL = std::round(fxL * 32.0f) / 32.0f;
                    _holdR = std::round(fxR * 32.0f) / 32.0f;
                }
                fxL = _holdL;
                fxR = _holdR;
                break;

            case 21: { // autowah
                const float peak = std::max(std::fabs(fxL), std::fabs(fxR));
                _envFollower = _envFollower * 0.992f + peak * 0.008f;
                const float cut = std::clamp(0.04f + _envFollower * 0.55f, 0.04f, 0.75f);
                _lpL += cut * (fxL - _lpL);
                _lpR += cut * (fxR - _lpR);
                fxL = _lpL * 1.35f;
                fxR = _lpR * 1.35f;
                break;
            }

            case 22: { // ringmod
                const float carrier = static_cast<float>(std::sin(_lfoPhase * 120.0));
                fxL = fxL * 0.45f + fxL * carrier * 0.55f;
                fxR = fxR * 0.45f + fxR * carrier * 0.55f;
                break;
            }

            case 5:  // live
            case 6:  // hall
            case 9:  // headphones
            case 10: // echo
            case 16: // phaser
            case 18: { // flanger
                double tapSec = 0.16;
                if (_presetId == 18) tapSec = 0.0025 + 0.002 * (0.5 + 0.5 * lfo);
                else if (_presetId == 16) tapSec = 0.004 + 0.003 * (0.5 + 0.5 * lfo);
                else if (_presetId == 9) tapSec = 0.00045;
                else if (_presetId == 5) tapSec = 0.038;
                else if (_presetId == 6) tapSec = 0.085;

                const size_t tapSamples = std::clamp<size_t>(
                    static_cast<size_t>(_sampleRate * tapSec), 4, kDelayLen - 2);
                const size_t rIdx = (_delayPos + kDelayLen - tapSamples) % kDelayLen;
                const float dL = _delayL[rIdx];
                const float dR = _delayR[rIdx];
                const float fb = (_presetId == 10 || _presetId == 6) ? 0.42f : 0.28f;
                const float wetTap = (_presetId == 9) ? 0.35f : 0.48f;

                if (_presetId == 9) {
                    _delayL[_delayPos] = inL;
                    _delayR[_delayPos] = inR;
                    fxL = inL + dR * wetTap;
                    fxR = inR + dL * wetTap;
                } else {
                    _delayL[_delayPos] = inL + dR * fb;
                    _delayR[_delayPos] = inR + dL * fb;
                    fxL = inL + dL * wetTap;
                    fxR = inR + dR * wetTap;
                }
                _delayPos = (_delayPos + 1) % kDelayLen;
                break;
            }
            default:
                break;
        }

        interleavedLR[i * 2] = std::clamp(inL * (1.0f - blend) + fxL * blend, -1.5f, 1.5f);
        interleavedLR[i * 2 + 1] = std::clamp(inR * (1.0f - blend) + fxR * blend, -1.5f, 1.5f);
    }
}

// ============================================================================
// RoomCorrectionProcessor (Modes + Tilt + vDSP FIR Convolution)
// ============================================================================

RoomCorrectionProcessor::RoomCorrectionProcessor()
    : _histL(kMaxIrTaps * 2, 0.0f), _histR(kMaxIrTaps * 2, 0.0f) {}

void RoomCorrectionProcessor::configure(float sampleRate, const FurinaDspConfig& cfg) noexcept {
    _sampleRate = std::max(sampleRate, 8000.0f);
    _trimGain = dbToLinear(std::clamp(cfg.roomTrimDb, -24.0f, 12.0f));
    _irEnabled = cfg.roomIrEnabled;
    _lowTilt.setLowShelf(_sampleRate, 120.0f, 0.707f, std::clamp(cfg.roomLowTiltDb, -12.0f, 12.0f));
    _highTilt.setHighShelf(_sampleRate, 6000.0f, 0.707f, std::clamp(cfg.roomHighTiltDb, -12.0f, 12.0f));

    for (size_t i = 0; i < 6; ++i) {
        const float freq = std::clamp(cfg.roomModeFreqs[i], 20.0f, _sampleRate * 0.48f);
        const float gain = std::clamp(cfg.roomModeGainsDb[i], -18.0f, 12.0f);
        const float q = std::clamp(cfg.roomModeQs[i], 0.5f, 12.0f);
        _modeActive[i] = std::fabs(gain) > 0.05f;
        _modes[i].setPeaking(_sampleRate, freq, q, gain);
    }
}

void RoomCorrectionProcessor::reset() noexcept {
    _lowTilt.reset();
    _highTilt.reset();
    for (auto& m : _modes) m.reset();
    std::fill(_histL.begin(), _histL.end(), 0.0f);
    std::fill(_histR.begin(), _histR.end(), 0.0f);
    _histWritePos = 0;
}

bool RoomCorrectionProcessor::loadImpulseResponse(
    const float* leftTaps, const float* rightTaps, int32_t tapCount, int32_t irSampleRate, int32_t targetSampleRate
) noexcept {
    if (!leftTaps || tapCount <= 0) {
        clearImpulseResponse();
        return false;
    }

    const double srcSr = irSampleRate > 0 ? static_cast<double>(irSampleRate) : static_cast<double>(_sampleRate);
    const double dstSr = targetSampleRate > 0 ? static_cast<double>(targetSampleRate) : static_cast<double>(_sampleRate);
    const int32_t dstCount = std::clamp<int32_t>(
        static_cast<int32_t>(std::ceil(static_cast<double>(tapCount) * dstSr / srcSr)),
        1, kMaxIrTaps
    );
    const double ratio = srcSr / dstSr;

    std::vector<float> revL(static_cast<size_t>(dstCount), 0.0f);
    std::vector<float> revR(static_cast<size_t>(dstCount), 0.0f);

    const float* rSrc = rightTaps ? rightTaps : leftTaps;
    for (int32_t s = 0; s < dstCount; ++s) {
        const double pos = static_cast<double>(s) * ratio;
        const int32_t i0 = std::min(static_cast<int32_t>(std::floor(pos)), tapCount - 1);
        const int32_t i1 = std::min(i0 + 1, tapCount - 1);
        const float frac = static_cast<float>(pos - std::floor(pos));
        const float vL = leftTaps[i0] + (leftTaps[i1] - leftTaps[i0]) * frac;
        const float vR = rSrc[i0] + (rSrc[i1] - rSrc[i0]) * frac;
        revL[static_cast<size_t>(dstCount - 1 - s)] = std::isfinite(vL) ? vL : 0.0f;
        revR[static_cast<size_t>(dstCount - 1 - s)] = std::isfinite(vR) ? vR : 0.0f;
    }

    _irRevL = std::move(revL);
    _irRevR = std::move(revR);
    _irTapCount = dstCount;
    std::fill(_histL.begin(), _histL.end(), 0.0f);
    std::fill(_histR.begin(), _histR.end(), 0.0f);
    _histWritePos = 0;
    return true;
}

void RoomCorrectionProcessor::clearImpulseResponse() noexcept {
    _irTapCount = 0;
    _irRevL.clear();
    _irRevR.clear();
    std::fill(_histL.begin(), _histL.end(), 0.0f);
    std::fill(_histR.begin(), _histR.end(), 0.0f);
    _histWritePos = 0;
}

void RoomCorrectionProcessor::process(float* interleavedLR, int32_t frameCount) noexcept {
    if (!interleavedLR || frameCount <= 0) return;

    for (int32_t i = 0; i < frameCount; ++i) {
        float l = interleavedLR[i * 2] * _trimGain;
        float r = interleavedLR[i * 2 + 1] * _trimGain;

        _lowTilt.processSample(l, r);
        _highTilt.processSample(l, r);
        for (size_t m = 0; m < 6; ++m) {
            if (_modeActive[m]) _modes[m].processSample(l, r);
        }

        if (_irEnabled && _irTapCount > 0 && static_cast<int32_t>(_irRevL.size()) == _irTapCount) {
            // Double-buffered ring write for contiguous vDSP_dotpr forward read
            _histL[static_cast<size_t>(_histWritePos)] = l;
            _histL[static_cast<size_t>(_histWritePos + kMaxIrTaps)] = l;
            _histR[static_cast<size_t>(_histWritePos)] = r;
            _histR[static_cast<size_t>(_histWritePos + kMaxIrTaps)] = r;

            const int32_t startIdx = _histWritePos + kMaxIrTaps - _irTapCount + 1;
            float convL = 0.0f, convR = 0.0f;
            vDSP_dotpr(&_histL[static_cast<size_t>(startIdx)], 1, _irRevL.data(), 1, &convL, static_cast<vDSP_Length>(_irTapCount));
            vDSP_dotpr(&_histR[static_cast<size_t>(startIdx)], 1, _irRevR.data(), 1, &convR, static_cast<vDSP_Length>(_irTapCount));
            l = convL;
            r = convR;
            _histWritePos = (_histWritePos + 1) % kMaxIrTaps;
        }

        interleavedLR[i * 2] = l;
        interleavedLR[i * 2 + 1] = r;
    }
}

void RoomCorrectionProcessor::evalCurve(const FurinaDspConfig& cfg, float* outDb, int32_t pointCount) const noexcept {
    if (!outDb || pointCount <= 0) return;
    const float sr = std::max(static_cast<float>(cfg.sampleRate), 8000.0f);
    for (int32_t p = 0; p < pointCount; ++p) {
        const float t = pointCount > 1 ? static_cast<float>(p) / static_cast<float>(pointCount - 1) : 0.0f;
        const float freq = 20.0f * std::pow(1000.0f, t);
        float db = cfg.roomTrimDb;
        db += _lowTilt.magnitudeDbAt(sr, freq);
        db += _highTilt.magnitudeDbAt(sr, freq);
        for (size_t m = 0; m < 6; ++m) {
            if (_modeActive[m]) db += _modes[m].magnitudeDbAt(sr, freq);
        }
        outDb[p] = db;
    }
}

// ============================================================================
// VirtualSoundstageProcessor (ITD + Reflections + HRTF)
// ============================================================================

VirtualSoundstageProcessor::VirtualSoundstageProcessor()
    : _ringL(kRingSize, 0.0f), _ringR(kRingSize, 0.0f) {}

void VirtualSoundstageProcessor::configure(float sampleRate, float strength, float azimuthDeg, float reflection, bool hrtf) noexcept {
    _sampleRate = std::max(sampleRate, 8000.0f);
    _strength = std::clamp(strength, 0.0f, 1.0f);
    _azimuthDeg = std::clamp(azimuthDeg, 15.0f, 75.0f);
    _reflection = std::clamp(reflection, 0.0f, 1.0f);
    _hrtf = hrtf;
    _pinnaNotch.setPeaking(_sampleRate, 7200.0f, 2.2f, hrtf ? -2.4f : 0.0f);
    _pinnaPresence.setPeaking(_sampleRate, 2600.0f, 1.2f, hrtf ? 1.8f : 0.0f);
}

void VirtualSoundstageProcessor::reset() noexcept {
    std::fill(_ringL.begin(), _ringL.end(), 0.0f);
    std::fill(_ringR.begin(), _ringR.end(), 0.0f);
    _writePos = 0;
    _lpL = _lpR = 0.0f;
    _pinnaNotch.reset();
    _pinnaPresence.reset();
}

void VirtualSoundstageProcessor::process(float* interleavedLR, int32_t frameCount) noexcept {
    if (!interleavedLR || frameCount <= 0 || _strength <= 0.005f) return;

    const double thetaRad = static_cast<double>(_azimuthDeg) * 3.14159265358979323846 / 180.0;
    const double itdSec = (0.0875 / 343.0) * (std::sin(thetaRad) + thetaRad);
    const size_t itdSamples = std::clamp<size_t>(
        static_cast<size_t>(std::llround(itdSec * _sampleRate)), 1, kRingSize - 100);

    const float lpCoeff = 1.0f - std::exp(-kTwoPi * 2800.0f / _sampleRate);
    const size_t r1 = std::clamp<size_t>(static_cast<size_t>(0.005f * _sampleRate), 1, kRingSize - 1);
    const size_t r2 = std::clamp<size_t>(static_cast<size_t>(0.012f * _sampleRate), 1, kRingSize - 1);
    const size_t r3 = std::clamp<size_t>(static_cast<size_t>(0.019f * _sampleRate), 1, kRingSize - 1);
    const float reflGain = _reflection * 0.12f * _strength;

    for (int32_t i = 0; i < frameCount; ++i) {
        const float l = interleavedLR[i * 2];
        const float r = interleavedLR[i * 2 + 1];

        _ringL[_writePos] = l;
        _ringR[_writePos] = r;

        const size_t readPos = (_writePos + kRingSize - itdSamples) % kRingSize;
        const float delayedL = _ringL[readPos];
        const float delayedR = _ringR[readPos];

        _lpL += lpCoeff * (delayedR - _lpL);
        _lpR += lpCoeff * (delayedL - _lpR);

        const size_t r1Pos = (_writePos + kRingSize - r1) % kRingSize;
        const size_t r2Pos = (_writePos + kRingSize - r2) % kRingSize;
        const size_t r3Pos = (_writePos + kRingSize - r3) % kRingSize;
        const float refLL = (_ringL[r1Pos] * 0.5f + _ringR[r2Pos] * 0.3f + _ringL[r3Pos] * 0.2f) * reflGain;
        const float refRR = (_ringR[r1Pos] * 0.5f + _ringL[r2Pos] * 0.3f + _ringR[r3Pos] * 0.2f) * reflGain;

        _writePos = (_writePos + 1) % kRingSize;

        float outL = l + _strength * (0.35f * _lpL + refLL);
        float outR = r + _strength * (0.35f * _lpR + refRR);
        if (_hrtf) {
            _pinnaNotch.processSample(outL, outR);
            _pinnaPresence.processSample(outL, outR);
        }

        interleavedLR[i * 2] = outL;
        interleavedLR[i * 2 + 1] = outR;
    }
}

// ============================================================================
// StereoFieldProcessor (M/S Width, Mono-Bass, 2x2 Matrix, Balance & Phase)
// ============================================================================

void StereoFieldProcessor::configure(float sampleRate, const FurinaDspConfig&) noexcept {
    _sampleRate = std::max(sampleRate, 8000.0f);
}

void StereoFieldProcessor::reset() noexcept {
    _sideLpState = 0.0f;
}

void StereoFieldProcessor::process(float* interleavedLR, int32_t frameCount, const FurinaDspConfig& cfg) noexcept {
    if (!interleavedLR || frameCount <= 0) return;

    if (cfg.stereoFieldEnabled || cfg.stereoWidthEnabled) {
        const float width = std::clamp(cfg.stereoWidth, 0.0f, 2.0f);
        const float midGain = cfg.stereoFieldEnabled ? dbToLinear(std::clamp(cfg.stereoCenterGainDb, -18.0f, 12.0f)) : 1.0f;
        const float sideGain = (cfg.stereoFieldEnabled ? dbToLinear(std::clamp(cfg.stereoSideGainDb, -18.0f, 12.0f)) : 1.0f) * width;
        const bool monoBass = cfg.stereoFieldEnabled && cfg.stereoMonoBassHz >= 20.0f && sideGain > 1e-4f;
        const float lpCoeff = monoBass
            ? (1.0f - std::exp(-kTwoPi * std::clamp(cfg.stereoMonoBassHz, 20.0f, 300.0f) / _sampleRate))
            : 0.0f;

        for (int32_t i = 0; i < frameCount; ++i) {
            const float l = interleavedLR[i * 2];
            const float r = interleavedLR[i * 2 + 1];
            const float mid = 0.5f * (l + r) * midGain;
            float rawSide = 0.5f * (l - r);
            if (monoBass) {
                _sideLpState += lpCoeff * (rawSide - _sideLpState);
                rawSide -= _sideLpState;
            }
            const float side = rawSide * sideGain;
            interleavedLR[i * 2] = mid + side;
            interleavedLR[i * 2 + 1] = mid - side;
        }
    }

    if (cfg.channelMatrixEnabled) {
        for (int32_t i = 0; i < frameCount; ++i) {
            const float lIn = interleavedLR[i * 2];
            const float rIn = interleavedLR[i * 2 + 1];
            interleavedLR[i * 2] = lIn * cfg.matrixLL + rIn * cfg.matrixRL;
            interleavedLR[i * 2 + 1] = lIn * cfg.matrixLR + rIn * cfg.matrixRR;
        }
    }

    if (cfg.channelMonoMode != 0 || cfg.swapLeftRight || cfg.channelBalance != 0.0f || cfg.invertPhaseLeft || cfg.invertPhaseRight) {
        const float bal = std::clamp(cfg.channelBalance, -1.0f, 1.0f);
        const float gL = (bal > 0.0f ? (1.0f - bal) : 1.0f) * (cfg.invertPhaseLeft ? -1.0f : 1.0f);
        const float gR = (bal < 0.0f ? (1.0f + bal) : 1.0f) * (cfg.invertPhaseRight ? -1.0f : 1.0f);
        for (int32_t i = 0; i < frameCount; ++i) {
            float l = interleavedLR[i * 2];
            float r = interleavedLR[i * 2 + 1];
            if (cfg.channelMonoMode == 1) {
                const float m = 0.5f * (l + r);
                l = m; r = m;
            } else if (cfg.channelMonoMode == 2) {
                r = l;
            } else if (cfg.channelMonoMode == 3) {
                l = r;
            }
            if (cfg.swapLeftRight) std::swap(l, r);
            interleavedLR[i * 2] = l * gL;
            interleavedLR[i * 2 + 1] = r * gR;
        }
    }
}

} // namespace furina
