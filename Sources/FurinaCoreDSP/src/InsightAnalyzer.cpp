#include "InsightAnalyzer.hpp"
#include "DspProcessors.hpp"
#include <cmath>
#include <algorithm>

namespace furina {

InsightAnalyzer::InsightAnalyzer() {
    _fftSetup = vDSP_create_fftsetup(11, FFT_RADIX2); // 2^11 = 2048
    vDSP_hann_window(_window.data(), kFftSize, vDSP_HANN_NORM);
}

InsightAnalyzer::~InsightAnalyzer() {
    if (_fftSetup) {
        vDSP_destroy_fftsetup(_fftSetup);
        _fftSetup = nullptr;
    }
}

void InsightAnalyzer::pushAudio(const float* interleavedLR, int32_t frameCount) noexcept {
    if (!interleavedLR || frameCount <= 0) return;
    _ring.pushInterleaved(interleavedLR, static_cast<size_t>(frameCount));
}

void InsightAnalyzer::reset() noexcept {
    _ring.clear();
    _corrSmooth = 1.0f;
    _balSmooth = 0.0f;
}

void InsightAnalyzer::computeSnapshot(FurinaInsightSnapshot& outSnapshot, int32_t sampleRate) noexcept {
    _ring.readLatest(_leftBuf.data(), _rightBuf.data(), kFftSize);

    // 1. Copy 256-sample oscilloscope trace (from latest 256 frames)
    constexpr size_t scopeStart = kFftSize - 256;
    for (size_t i = 0; i < 256; ++i) {
        outSnapshot.scopeLeft[i] = _leftBuf[scopeStart + i];
        outSnapshot.scopeRight[i] = _rightBuf[scopeStart + i];
    }

    // 2. Peak, RMS, Inter-sample True Peak, Stereo Balance & Phase Correlation via vDSP
    float peakL = 0.0f, peakR = 0.0f;
    float rmsL = 0.0f, rmsR = 0.0f;
    vDSP_maxmgv(_leftBuf.data(), 1, &peakL, kFftSize);
    vDSP_maxmgv(_rightBuf.data(), 1, &peakR, kFftSize);
    vDSP_rmsqv(_leftBuf.data(), 1, &rmsL, kFftSize);
    vDSP_rmsqv(_rightBuf.data(), 1, &rmsR, kFftSize);

    // 1st-order oversampling inter-sample peak estimation: 0.5*(|s0|+|s1|) + 0.125*|s1-s0|
    float maxTruePeak = std::max(peakL, peakR);
    for (size_t i = 1; i < kFftSize; ++i) {
        const float tpL = 0.5f * (std::fabs(_leftBuf[i - 1]) + std::fabs(_leftBuf[i]))
                        + 0.125f * std::fabs(_leftBuf[i] - _leftBuf[i - 1]);
        const float tpR = 0.5f * (std::fabs(_rightBuf[i - 1]) + std::fabs(_rightBuf[i]))
                        + 0.125f * std::fabs(_rightBuf[i] - _rightBuf[i - 1]);
        maxTruePeak = std::max(maxTruePeak, std::max(tpL, tpR));
    }

    outSnapshot.peakLeftDb = std::max(linearToDb(peakL), -90.0f);
    outSnapshot.peakRightDb = std::max(linearToDb(peakR), -90.0f);
    outSnapshot.rmsLeftDb = std::max(linearToDb(rmsL), -90.0f);
    outSnapshot.rmsRightDb = std::max(linearToDb(rmsR), -90.0f);
    outSnapshot.truePeakDb = std::max(linearToDb(maxTruePeak), -90.0f);

    const float meanSquare = 0.5f * (rmsL * rmsL + rmsR * rmsR);
    outSnapshot.momentaryLufs = (meanSquare > 1e-12f)
        ? std::max(-0.691f + 10.0f * std::log10(meanSquare), -70.0f)
        : -70.0f;

    float dotLR = 0.0f, energyL = 0.0f, energyR = 0.0f;
    vDSP_dotpr(_leftBuf.data(), 1, _rightBuf.data(), 1, &dotLR, kFftSize);
    vDSP_dotpr(_leftBuf.data(), 1, _leftBuf.data(), 1, &energyL, kFftSize);
    vDSP_dotpr(_rightBuf.data(), 1, _rightBuf.data(), 1, &energyR, kFftSize);

    const float denom = std::sqrt(energyL * energyR);
    const float rawCorr = (denom > 1e-9f) ? std::clamp(dotLR / denom, -1.0f, 1.0f) : 1.0f;
    _corrSmooth = 0.65f * _corrSmooth + 0.35f * rawCorr;
    outSnapshot.phaseCorrelation = std::clamp(_corrSmooth, -1.0f, 1.0f);

    const float totalEnergy = energyL + energyR;
    const float rawBal = (totalEnergy > 1e-9f) ? std::clamp((energyR - energyL) / totalEnergy, -1.0f, 1.0f) : 0.0f;
    _balSmooth = 0.65f * _balSmooth + 0.35f * rawBal;
    outSnapshot.stereoBalance = std::clamp(_balSmooth, -1.0f, 1.0f);

    // 2b. 64 Stereo Vector Points (64 sub-blocks, subtle HF pre-emphasis +1.15 * diff, peak energy pair)
    constexpr size_t kSubBlock = kFftSize / 64; // 32 samples per block
    const float vecNorm = std::max(0.05f, maxTruePeak);
    for (size_t b = 0; b < 64; ++b) {
        const size_t start = b * kSubBlock;
        float bestE = -1.0f;
        float bestL = 0.0f;
        float bestR = 0.0f;
        for (size_t k = 0; k < kSubBlock; ++k) {
            const size_t idx = start + k;
            const float prevL = idx > 0 ? _leftBuf[idx - 1] : _leftBuf[idx];
            const float prevR = idx > 0 ? _rightBuf[idx - 1] : _rightBuf[idx];
            const float lPre = _leftBuf[idx] + 1.15f * (_leftBuf[idx] - prevL);
            const float rPre = _rightBuf[idx] + 1.15f * (_rightBuf[idx] - prevR);
            const float e = lPre * lPre + rPre * rPre;
            if (e > bestE) {
                bestE = e;
                bestL = lPre;
                bestR = rPre;
            }
        }
        outSnapshot.vectorPoints[b * 2] = std::clamp(bestL / vecNorm, -1.0f, 1.0f);
        outSnapshot.vectorPoints[b * 2 + 1] = std::clamp(bestR / vecNorm, -1.0f, 1.0f);
    }

    // 3. 2048-pt FFT -> 64 decimal-log spectrum bands (25 Hz .. min(20 kHz, 0.485*sr)) w/ +4.5 dB/oct tilt
    if (!_fftSetup) return;
    for (size_t i = 0; i < kFftSize; ++i) {
        _monoBuf[i] = 0.5f * (_leftBuf[i] + _rightBuf[i]) * _window[i];
    }

    DSPSplitComplex split{_realBuf.data(), _imagBuf.data()};
    vDSP_ctoz(reinterpret_cast<const DSPComplex*>(_monoBuf.data()), 2, &split, 1, kFftSize / 2);
    vDSP_fft_zrip(_fftSetup, &split, 1, 11, FFT_FORWARD);
    vDSP_zvmags(&split, 1, _magnitudes.data(), 1, kFftSize / 2);

    const float sr = static_cast<float>(std::max(8000, sampleRate));
    const float fMin = 25.0f;
    const float fMax = std::min(20000.0f, sr * 0.485f);
    const float ratio = std::max(1.1f, fMax / fMin);
    const float normScale = 1.0f / static_cast<float>(kFftSize * kFftSize);
    const size_t maxBin = kFftSize / 2 - 2;

    for (int b = 0; b < 64; ++b) {
        const float u0 = static_cast<float>(b) / 64.0f;
        const float u1 = static_cast<float>(b + 1) / 64.0f;
        const float uMid = (static_cast<float>(b) + 0.5f) / 64.0f;
        const float hz0 = fMin * std::pow(ratio, u0);
        const float hz1 = fMin * std::pow(ratio, u1);
        const float fCenter = fMin * std::pow(ratio, uMid);

        const float binWidth = (hz1 - hz0) * static_cast<float>(kFftSize) / sr;
        float bandPower = 0.0f;

        if (binWidth < 1.5f) {
            const float kf = std::clamp(fCenter * static_cast<float>(kFftSize) / sr, 1.0f, static_cast<float>(maxBin));
            const size_t ki = static_cast<size_t>(kf);
            const float frac = kf - static_cast<float>(ki);
            const float p0 = _magnitudes[ki] * normScale;
            const float p1 = _magnitudes[ki + 1] * normScale;
            bandPower = p0 * (1.0f - frac) + p1 * frac;
        } else {
            size_t k0 = static_cast<size_t>(std::floor(hz0 * static_cast<float>(kFftSize) / sr));
            size_t k1 = static_cast<size_t>(std::ceil(hz1 * static_cast<float>(kFftSize) / sr));
            k0 = std::clamp<size_t>(k0, 1, maxBin);
            k1 = std::clamp<size_t>(std::max(k1, k0 + 1), k0 + 1, maxBin + 1);
            float peakP = 0.0f;
            float sumP = 0.0f;
            for (size_t k = k0; k < k1; ++k) {
                const float p = _magnitudes[k] * normScale;
                peakP = std::max(peakP, p);
                sumP += p;
            }
            const float rmsBin = std::sqrt(peakP) * 0.65f + std::sqrt(sumP) * 0.35f;
            bandPower = rmsBin * rmsBin;
        }

        const float rawDb = 10.0f * std::log10(std::max(bandPower, 1e-10f));
        const float displayDb = rawDb + 4.5f * std::log2(std::max(35.0f, fCenter) / 140.0f);
        outSnapshot.spectrumBins[b] = std::clamp((displayDb + 54.0f) / 52.0f, 0.0f, 1.0f);
    }
}

} // namespace furina
