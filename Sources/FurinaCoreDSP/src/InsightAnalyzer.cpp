#include "InsightAnalyzer.hpp"
#include "DspProcessors.hpp"
#include <algorithm>
#include <cmath>
#include <cstring>

namespace furina {

namespace {
constexpr double kPi = 3.14159265358979323846;

inline float sanitizeSample(float s) noexcept {
    if (!std::isfinite(s)) return 0.0f;
    return std::clamp(s, -8.0f, 8.0f);
}

inline float powerToLufs(double power) noexcept {
    if (power <= 1e-10) return -70.0f;
    const double lufs = -0.691 + 10.0 * std::log10(power);
    return static_cast<float>(std::clamp(lufs, -70.0, 6.0));
}

inline void addToHistogram(
    std::array<uint32_t, InsightAnalyzer::kHistBins>& counts,
    std::array<double, InsightAnalyzer::kHistBins>& powerSum,
    float lufs,
    double power
) noexcept {
    if (lufs <= -70.0f || power <= 1e-12) return;
    const int bin = std::clamp(
        static_cast<int>(std::floor((lufs + 70.0f) / 0.1f)),
        0,
        InsightAnalyzer::kHistBins - 1
    );
    counts[static_cast<size_t>(bin)] += 1;
    powerSum[static_cast<size_t>(bin)] += power;
}

#ifndef __APPLE__
void runRadix2FftFallback(float* real, float* imag, size_t n) noexcept {
    for (size_t i = 1, j = 0; i < n; ++i) {
        size_t bit = n >> 1;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) {
            std::swap(real[i], real[j]);
            std::swap(imag[i], imag[j]);
        }
    }
    for (size_t len = 2; len <= n; len <<= 1) {
        const double ang = -2.0 * kPi / static_cast<double>(len);
        const float wLenR = static_cast<float>(std::cos(ang));
        const float wLenI = static_cast<float>(std::sin(ang));
        for (size_t i = 0; i < n; i += len) {
            float wR = 1.0f;
            float wI = 0.0f;
            const size_t half = len >> 1;
            for (size_t j = 0; j < half; ++j) {
                const float uR = real[i + j];
                const float uI = imag[i + j];
                const float vR = real[i + j + half] * wR - imag[i + j + half] * wI;
                const float vI = real[i + j + half] * wI + imag[i + j + half] * wR;
                real[i + j] = uR + vR;
                imag[i + j] = uI + vI;
                real[i + j + half] = uR - vR;
                imag[i + j + half] = uI - vI;
                const float nextWR = wR * wLenR - wI * wLenI;
                wI = wR * wLenI + wI * wLenR;
                wR = nextWR;
            }
        }
    }
}
#endif
} // namespace

InsightAnalyzer::InsightAnalyzer() {
#ifdef __APPLE__
    _fftSetup = vDSP_create_fftsetup(13, FFT_RADIX2); // 2^13 = 8192
#endif
    buildPolyphaseSyncTable();
    buildBlackmanHarrisWindow();
    updateSampleRateCoefficients(48000);
    resetProducerState();
    resetConsumerState();
    _published.sampleRate = 48000;
}

InsightAnalyzer::~InsightAnalyzer() {
#ifdef __APPLE__
    if (_fftSetup) {
        vDSP_destroy_fftsetup(_fftSetup);
        _fftSetup = nullptr;
    }
#endif
}

void InsightAnalyzer::buildPolyphaseSyncTable() noexcept {
    // 4-phase, 12-tap windowed sinc (Hann) for 4x True Peak oversampling
    for (int32_t phase = 0; phase < kTruePeakPhases; ++phase) {
        const double frac = static_cast<double>(phase) / static_cast<double>(kTruePeakPhases);
        double sum = 0.0;
        for (int32_t k = 0; k < kTruePeakTaps; ++k) {
            const double x = (5.0 + frac) - static_cast<double>(k);
            const double sincVal = (std::fabs(x) < 1e-9)
                ? 1.0
                : std::sin(kPi * x) / (kPi * x);
            const double hannVal = (std::fabs(x) >= 6.0)
                ? 0.0
                : 0.5 * (1.0 + std::cos(kPi * x / 6.0));
            const double w = sincVal * hannVal;
            _tpTable[static_cast<size_t>(phase)][static_cast<size_t>(k)] = static_cast<float>(w);
            sum += w;
        }
        if (std::fabs(sum) > 1e-9) {
            const float inv = static_cast<float>(1.0 / sum);
            for (int32_t k = 0; k < kTruePeakTaps; ++k) {
                _tpTable[static_cast<size_t>(phase)][static_cast<size_t>(k)] *= inv;
            }
        }
    }
}

void InsightAnalyzer::buildBlackmanHarrisWindow() noexcept {
    constexpr double a0 = 0.35875;
    constexpr double a1 = 0.48829;
    constexpr double a2 = 0.14128;
    constexpr double a3 = 0.01168;
    const double denom = static_cast<double>(kFftSize - 1);
    for (size_t i = 0; i < kFftSize; ++i) {
        const double x = 2.0 * kPi * static_cast<double>(i) / denom;
        _bhWindow[i] = static_cast<float>(
            a0 - a1 * std::cos(x) + a2 * std::cos(2.0 * x) - a3 * std::cos(3.0 * x)
        );
    }
}

void InsightAnalyzer::setSampleRate(int32_t sampleRate) noexcept {
    if (sampleRate > 0) {
        _targetSampleRate.store(std::max(8000, sampleRate), std::memory_order_relaxed);
    }
}

void InsightAnalyzer::updateSampleRateCoefficients(int32_t sampleRate) noexcept {
    const int32_t safeSr = std::max(8000, sampleRate);
    _producerSampleRate = safeSr;
    _hopFrames = std::max<int32_t>(160, static_cast<int32_t>(std::llround(0.1 * safeSr)));
    _historyHopFrames = std::max<int32_t>(160, static_cast<int32_t>(std::llround(0.25 * safeSr)));

    const double fs = static_cast<double>(safeSr);

    // Stage 1: ITU-R BS.1770-4 Pre-filter (Head-effect High Shelf)
    constexpr double f0_1 = 1681.974450955533;
    constexpr double g1 = 3.999843853973347;
    constexpr double q1 = 0.7071752369554196;
    const double k1 = std::tan(kPi * f0_1 / fs);
    const double vh = std::pow(10.0, g1 / 20.0);
    const double vb = std::pow(vh, 0.4996667741545416);
    const double denom1 = 1.0 + k1 / q1 + k1 * k1;
    _k1b0 = (vh + vb * k1 / q1 + k1 * k1) / denom1;
    _k1b1 = 2.0 * (k1 * k1 - vh) / denom1;
    _k1b2 = (vh - vb * k1 / q1 + k1 * k1) / denom1;
    _k1a1 = 2.0 * (k1 * k1 - 1.0) / denom1;
    _k1a2 = (1.0 - k1 / q1 + k1 * k1) / denom1;

    // Stage 2: ITU-R BS.1770-4 RLB High-Pass Filter
    constexpr double f0_2 = 38.13547087602444;
    constexpr double q2 = 0.5003270373238773;
    const double k2 = std::tan(kPi * f0_2 / fs);
    const double denom2 = 1.0 + k2 / q2 + k2 * k2;
    _k2b0 = 1.0 / denom2;
    _k2b1 = -2.0 / denom2;
    _k2b2 = 1.0 / denom2;
    _k2a1 = 2.0 * (k2 * k2 - 1.0) / denom2;
    _k2a2 = (1.0 - k2 / q2 + k2 * k2) / denom2;
}

void InsightAnalyzer::resetProducerState() noexcept {
    _k1x1.fill(0.0); _k1x2.fill(0.0); _k1y1.fill(0.0); _k1y2.fill(0.0);
    _k2x1.fill(0.0); _k2x2.fill(0.0); _k2y1.fill(0.0); _k2y2.fill(0.0);

    _tpHistL.fill(0.0f);
    _tpHistR.fill(0.0f);
    _tpHistIdx = 0;
    _truePeakLin = 0.0f;

    _curSubEnergySum = 0.0;
    _curSubFrames = 0;
    _subBlockRing.fill(0.0);
    _subBlockWriteIdx = 0;
    _subBlockFilled = 0;

    _intHistCounts.fill(0);
    _intHistPowerSum.fill(0.0);
    _lraHistCounts.fill(0);
    _lraHistPowerSum.fill(0.0);

    _momentaryLufs = -70.0f;
    _shortTermLufs = -70.0f;
    _integratedLufs = -70.0f;
    _lraLu = 0.0f;

    _peakLinL = 0.0f;
    _peakLinR = 0.0f;
    _rmsLinL = 0.0f;
    _rmsLinR = 0.0f;
    _peakHoldDbL = -90.0f;
    _peakHoldDbR = -90.0f;
    _peakHoldTimerL = 0.0;
    _peakHoldTimerR = 0.0;

    _corrSmooth = 1.0f;
    _balSmooth = 0.0f;
    _polarSmooth.fill(0.0f);

    _framesSinceHistory = 0;
    _historyWriteIdx = 0;
    _historyCount = 0;
    _histInt.fill(-70.0f);
    _histShort.fill(-70.0f);
    _histMom.fill(-70.0f);

    _framesSinceReset = 0;
}

void InsightAnalyzer::resetConsumerState() noexcept {
    _spectrumBins.fill(0.0f);
    _spectrumPeakHold.fill(0.0f);
    _spectrumHoldTimers.fill(0.0f);
    _vectorPoints.fill(0.0f);
    _proVectorPoints.fill(0.0f);
    _spectrogramRing.fill(0.0f);
    _spectrogramWriteIdx = 0;
    _spectrogramCount = 0;
    _lastSpecFramesPushed = 0;
    _lastFftFramesPushed = 0;
    _hasComputedFft = false;
}

void InsightAnalyzer::reset() noexcept {
    const uint64_t nextGen = _requestedResetGen.fetch_add(1, std::memory_order_acq_rel) + 1;
    std::unique_lock<std::mutex> lock(_publishMutex, std::try_to_lock);
    if (lock.owns_lock()) {
        _published = PublishedMeters{};
        _published.sampleRate = std::max(8000, _targetSampleRate.load(std::memory_order_relaxed));
        _published.resetGen = nextGen;
    }
}

float InsightAnalyzer::evaluateTruePeak(const std::array<float, kTruePeakTaps>& hist, int32_t newestIdx) const noexcept {
    float maxTp = std::fabs(hist[static_cast<size_t>((newestIdx + kTruePeakTaps - 5) % kTruePeakTaps)]);
    for (int32_t phase = 1; phase < kTruePeakPhases; ++phase) {
        const auto& coeffs = _tpTable[static_cast<size_t>(phase)];
        float sum = 0.0f;
        for (int32_t k = 0; k < kTruePeakTaps; ++k) {
            const int32_t idx = (newestIdx + 1 + k) % kTruePeakTaps;
            sum += coeffs[static_cast<size_t>(k)] * hist[static_cast<size_t>(idx)];
        }
        maxTp = std::max(maxTp, std::fabs(sum));
    }
    return maxTp;
}

void InsightAnalyzer::commitSubBlock() noexcept {
    if (_curSubFrames <= 0) return;
    const double subPower = _curSubEnergySum / static_cast<double>(_curSubFrames);
    _subBlockRing[static_cast<size_t>(_subBlockWriteIdx)] = subPower;
    _subBlockWriteIdx = (_subBlockWriteIdx + 1) % kSubBlockCapacity;
    _subBlockFilled = std::min(kSubBlockCapacity, _subBlockFilled + 1);

    // 400ms Momentary (4 x 100ms sub-blocks)
    const int32_t momCount = std::min<int32_t>(4, _subBlockFilled);
    double momSum = 0.0;
    for (int32_t i = 0; i < momCount; ++i) {
        const int32_t idx = (_subBlockWriteIdx - 1 - i + kSubBlockCapacity) % kSubBlockCapacity;
        momSum += _subBlockRing[static_cast<size_t>(idx)];
    }
    const double momPower = momSum / static_cast<double>(momCount);
    _momentaryLufs = powerToLufs(momPower);

    if (_subBlockFilled >= 4) {
        addToHistogram(_intHistCounts, _intHistPowerSum, _momentaryLufs, momPower);
        computeIntegratedLufs();
    } else if (_momentaryLufs > -70.0f) {
        // Immediate running estimate before first 400ms block completes
        _integratedLufs = _momentaryLufs;
    }

    // 3.0s Short-Term (30 x 100ms sub-blocks)
    const int32_t shortCount = std::min<int32_t>(kSubBlockCapacity, _subBlockFilled);
    double shortSum = 0.0;
    for (int32_t i = 0; i < shortCount; ++i) {
        const int32_t idx = (_subBlockWriteIdx - 1 - i + kSubBlockCapacity) % kSubBlockCapacity;
        shortSum += _subBlockRing[static_cast<size_t>(idx)];
    }
    const double shortPower = shortSum / static_cast<double>(shortCount);
    _shortTermLufs = powerToLufs(shortPower);

    if (_subBlockFilled >= 10) {
        addToHistogram(_lraHistCounts, _lraHistPowerSum, _shortTermLufs, shortPower);
        computeLra();
    }

    _curSubEnergySum = 0.0;
    _curSubFrames = 0;
}

void InsightAnalyzer::updatePartialLoudnessEstimate() noexcept {
    if (_subBlockFilled == 0 && _curSubFrames > 0) {
        const float partial = powerToLufs(_curSubEnergySum / static_cast<double>(_curSubFrames));
        _momentaryLufs = partial;
        _shortTermLufs = partial;
        _integratedLufs = partial;
    }
}

void InsightAnalyzer::computeIntegratedLufs() noexcept {
    uint64_t totalCount = 0;
    double totalPower = 0.0;
    for (int32_t i = 0; i < kHistBins; ++i) {
        const uint32_t c = _intHistCounts[static_cast<size_t>(i)];
        if (c > 0) {
            totalCount += c;
            totalPower += _intHistPowerSum[static_cast<size_t>(i)];
        }
    }
    if (totalCount == 0 || totalPower <= 1e-12) {
        _integratedLufs = -70.0f;
        return;
    }
    const double ungatedLufs = -0.691 + 10.0 * std::log10(totalPower / static_cast<double>(totalCount));
    const double relThreshold = std::max(-70.0, ungatedLufs - 10.0);
    const int32_t startBin = std::clamp(
        static_cast<int32_t>(std::ceil((relThreshold + 70.0) / 0.1)),
        0,
        kHistBins - 1
    );
    uint64_t gatedCount = 0;
    double gatedPower = 0.0;
    for (int32_t i = startBin; i < kHistBins; ++i) {
        const uint32_t c = _intHistCounts[static_cast<size_t>(i)];
        if (c > 0) {
            gatedCount += c;
            gatedPower += _intHistPowerSum[static_cast<size_t>(i)];
        }
    }
    _integratedLufs = (gatedCount == 0)
        ? -70.0f
        : powerToLufs(gatedPower / static_cast<double>(gatedCount));
}

void InsightAnalyzer::computeLra() noexcept {
    uint64_t totalCount = 0;
    double totalPower = 0.0;
    for (int32_t i = 0; i < kHistBins; ++i) {
        const uint32_t c = _lraHistCounts[static_cast<size_t>(i)];
        if (c > 0) {
            totalCount += c;
            totalPower += _lraHistPowerSum[static_cast<size_t>(i)];
        }
    }
    if (totalCount < 2 || totalPower <= 1e-12) {
        _lraLu = 0.0f;
        return;
    }
    const double ungatedLufs = -0.691 + 10.0 * std::log10(totalPower / static_cast<double>(totalCount));
    const double relThreshold = std::max(-70.0, ungatedLufs - 20.0);
    const int32_t startBin = std::clamp(
        static_cast<int32_t>(std::ceil((relThreshold + 70.0) / 0.1)),
        0,
        kHistBins - 1
    );
    uint64_t gatedCount = 0;
    for (int32_t i = startBin; i < kHistBins; ++i) {
        gatedCount += _lraHistCounts[static_cast<size_t>(i)];
    }
    if (gatedCount < 2) {
        _lraLu = 0.0f;
        return;
    }

    const double target10 = 0.10 * static_cast<double>(gatedCount);
    const double target95 = 0.95 * static_cast<double>(gatedCount);
    uint64_t cum = 0;
    float p10 = -70.0f;
    float p95 = -70.0f;
    bool got10 = false;
    bool got95 = false;
    for (int32_t i = startBin; i < kHistBins; ++i) {
        cum += _lraHistCounts[static_cast<size_t>(i)];
        const float binLufs = -70.0f + (static_cast<float>(i) + 0.5f) * 0.1f;
        if (!got10 && static_cast<double>(cum) >= target10) {
            p10 = binLufs;
            got10 = true;
        }
        if (!got95 && static_cast<double>(cum) >= target95) {
            p95 = binLufs;
            got95 = true;
            break;
        }
    }
    _lraLu = std::max(0.0f, p95 - p10);
}

void InsightAnalyzer::appendHistoryPoint() noexcept {
    _histInt[static_cast<size_t>(_historyWriteIdx)] = _integratedLufs;
    _histShort[static_cast<size_t>(_historyWriteIdx)] = _shortTermLufs;
    _histMom[static_cast<size_t>(_historyWriteIdx)] = _momentaryLufs;
    _historyWriteIdx = (_historyWriteIdx + 1) % kHistoryCapacity;
    _historyCount = std::min(kHistoryCapacity, _historyCount + 1);
}

void InsightAnalyzer::pushAudio(const float* interleavedLR, int32_t frameCount) noexcept {
    if (!interleavedLR || frameCount <= 0) return;

    const uint64_t reqGen = _requestedResetGen.load(std::memory_order_acquire);
    if (reqGen != _producerResetGen) {
        resetProducerState();
        _producerResetGen = reqGen;
    }

    const int32_t sr = std::max(8000, _targetSampleRate.load(std::memory_order_relaxed));
    if (sr != _producerSampleRate) {
        updateSampleRateCoefficients(sr);
    }

    // Wait-free SPSC push for FFT / Scope / Vectorscope
    _ring.pushInterleaved(interleavedLR, static_cast<size_t>(frameCount));
    _framesSinceReset += static_cast<uint64_t>(frameCount);

    float blockMaxAbsL = 0.0f;
    float blockMaxAbsR = 0.0f;
    float blockMaxTp = 0.0f;
    double sumSqL = 0.0;
    double sumSqR = 0.0;
    double dotLR = 0.0;

    std::array<double, 64> polarSumSq{};
    std::array<uint32_t, 64> polarCounts{};

    for (int32_t i = 0; i < frameCount; ++i) {
        const float l = sanitizeSample(interleavedLR[i * 2]);
        const float r = sanitizeSample(interleavedLR[i * 2 + 1]);

        const float absL = std::fabs(l);
        const float absR = std::fabs(r);
        blockMaxAbsL = std::max(blockMaxAbsL, absL);
        blockMaxAbsR = std::max(blockMaxAbsR, absR);

        sumSqL += static_cast<double>(l) * static_cast<double>(l);
        sumSqR += static_cast<double>(r) * static_cast<double>(r);
        dotLR += static_cast<double>(l) * static_cast<double>(r);

        // 12-tap 4x polyphase True Peak evaluation
        _tpHistL[static_cast<size_t>(_tpHistIdx)] = l;
        _tpHistR[static_cast<size_t>(_tpHistIdx)] = r;
        const float tpL = evaluateTruePeak(_tpHistL, _tpHistIdx);
        const float tpR = evaluateTruePeak(_tpHistR, _tpHistIdx);
        blockMaxTp = std::max(blockMaxTp, std::max(tpL, tpR));
        _tpHistIdx = (_tpHistIdx + 1) % kTruePeakTaps;

        // Polar Level angular RMS accumulation across [0..pi]
        const float mid = (l + r) * 0.70710678f;
        const float side = (r - l) * 0.70710678f;
        const float magSq = mid * mid + side * side;
        if (magSq > 1e-10f) {
            const float y = std::fabs(mid);
            const float x = (mid >= 0.0f) ? side : -side;
            const double theta = std::atan2(static_cast<double>(y), static_cast<double>(x));
            const double u = 1.0 - theta / kPi;
            const int32_t bin = std::clamp(static_cast<int32_t>(u * 64.0), 0, 63);
            polarSumSq[static_cast<size_t>(bin)] += static_cast<double>(magSq);
            polarCounts[static_cast<size_t>(bin)] += 1;
        }

        // ITU-R BS.1770-4 K-Weighting Stage 1 + Stage 2 (L & R independently)
        const double xl = static_cast<double>(l);
        const double y1l = _k1b0 * xl + _k1b1 * _k1x1[0] + _k1b2 * _k1x2[0] - _k1a1 * _k1y1[0] - _k1a2 * _k1y2[0];
        _k1x2[0] = _k1x1[0]; _k1x1[0] = xl;
        _k1y2[0] = _k1y1[0]; _k1y1[0] = y1l;
        const double y2l = _k2b0 * y1l + _k2b1 * _k2x1[0] + _k2b2 * _k2x2[0] - _k2a1 * _k2y1[0] - _k2a2 * _k2y2[0];
        _k2x2[0] = _k2x1[0]; _k2x1[0] = y1l;
        _k2y2[0] = _k2y1[0]; _k2y1[0] = y2l;

        const double xr = static_cast<double>(r);
        const double y1r = _k1b0 * xr + _k1b1 * _k1x1[1] + _k1b2 * _k1x2[1] - _k1a1 * _k1y1[1] - _k1a2 * _k1y2[1];
        _k1x2[1] = _k1x1[1]; _k1x1[1] = xr;
        _k1y2[1] = _k1y1[1]; _k1y1[1] = y1r;
        const double y2r = _k2b0 * y1r + _k2b1 * _k2x1[1] + _k2b2 * _k2x2[1] - _k2a1 * _k2y1[1] - _k2a2 * _k2y2[1];
        _k2x2[1] = _k2x1[1]; _k2x1[1] = y1r;
        _k2y2[1] = _k2y1[1]; _k2y1[1] = y2r;

        _curSubEnergySum += y2l * y2l + y2r * y2r;
        _curSubFrames += 1;
        if (_curSubFrames >= _hopFrames) {
            commitSubBlock();
        }
    }

    updatePartialLoudnessEstimate();

    // Update 250ms history ring
    _framesSinceHistory += frameCount;
    while (_framesSinceHistory >= _historyHopFrames) {
        _framesSinceHistory -= _historyHopFrames;
        appendHistoryPoint();
    }

    const double dt = static_cast<double>(frameCount) / static_cast<double>(_producerSampleRate);
    const float peakDecay = std::exp(-static_cast<float>(dt) / 0.08f);
    const float tpDecay = std::exp(-static_cast<float>(dt) / 0.12f);
    const float rmsAlpha = 1.0f - std::exp(-static_cast<float>(dt) / 0.12f);
    const float corrAlpha = std::clamp(1.0f - std::exp(-static_cast<float>(dt) / 0.08f), 0.04f, 0.65f);

    _peakLinL = std::max(blockMaxAbsL, _peakLinL * peakDecay);
    _peakLinR = std::max(blockMaxAbsR, _peakLinR * peakDecay);
    _truePeakLin = std::max(blockMaxTp, _truePeakLin * tpDecay);

    const float blockRmsL = static_cast<float>(std::sqrt(sumSqL / static_cast<double>(frameCount)));
    const float blockRmsR = static_cast<float>(std::sqrt(sumSqR / static_cast<double>(frameCount)));
    _rmsLinL += rmsAlpha * (blockRmsL - _rmsLinL);
    _rmsLinR += rmsAlpha * (blockRmsR - _rmsLinR);

    const float peakDbL = std::clamp(20.0f * std::log10(std::max(_peakLinL, 1e-7f)), -90.0f, 12.0f);
    const float peakDbR = std::clamp(20.0f * std::log10(std::max(_peakLinR, 1e-7f)), -90.0f, 12.0f);
    const float rmsDbL = std::clamp(20.0f * std::log10(std::max(_rmsLinL, 1e-7f)), -90.0f, 12.0f);
    const float rmsDbR = std::clamp(20.0f * std::log10(std::max(_rmsLinR, 1e-7f)), -90.0f, 12.0f);
    const float tpDb = std::clamp(20.0f * std::log10(std::max(_truePeakLin, 1e-7f)), -90.0f, 12.0f);

    // Peak Hold with 1.25s hold + 10 dB/s release
    auto updatePeakHold = [&](float curDb, float& holdDb, double& timerSec) {
        if (curDb >= holdDb) {
            holdDb = curDb;
            timerSec = 1.25;
        } else if (timerSec > 0.0) {
            timerSec = std::max(0.0, timerSec - dt);
        } else {
            holdDb = std::max(-90.0f, holdDb - static_cast<float>(10.0 * dt));
        }
    };
    updatePeakHold(peakDbL, _peakHoldDbL, _peakHoldTimerL);
    updatePeakHold(peakDbR, _peakHoldDbR, _peakHoldTimerR);

    const double denom = std::sqrt(sumSqL * sumSqR);
    const float rawCorr = (denom > 1e-12) ? std::clamp(static_cast<float>(dotLR / denom), -1.0f, 1.0f) : 1.0f;
    _corrSmooth += corrAlpha * (rawCorr - _corrSmooth);
    _corrSmooth = std::clamp(_corrSmooth, -1.0f, 1.0f);

    const double rmsAmpSum = std::sqrt(sumSqL) + std::sqrt(sumSqR);
    const float rawBal = (rmsAmpSum > 1e-9)
        ? std::clamp(static_cast<float>((std::sqrt(sumSqR) - std::sqrt(sumSqL)) / rmsAmpSum), -1.0f, 1.0f)
        : 0.0f;
    _balSmooth += corrAlpha * (rawBal - _balSmooth);
    _balSmooth = std::clamp(_balSmooth, -1.0f, 1.0f);

    const float polarAlpha = std::clamp(1.0f - std::exp(-static_cast<float>(dt) / 0.08f), 0.08f, 0.55f);
    for (size_t b = 0; b < 64; ++b) {
        const float target = (polarCounts[b] > 0)
            ? std::clamp(static_cast<float>(std::sqrt(polarSumSq[b] / static_cast<double>(polarCounts[b]))), 0.0f, 0.985f)
            : 0.0f;
        const float rate = (target > _polarSmooth[b]) ? std::max(polarAlpha, 0.45f) : polarAlpha;
        _polarSmooth[b] = std::clamp(_polarSmooth[b] + rate * (target - _polarSmooth[b]), 0.0f, 0.985f);
    }

    // Publish without ever blocking the audio callback
    std::unique_lock<std::mutex> lock(_publishMutex, std::try_to_lock);
    if (lock.owns_lock()) {
        _published.shortTermLufs = _shortTermLufs;
        _published.integratedLufs = _integratedLufs;
        _published.momentaryLufs = _momentaryLufs;
        _published.lraLu = _lraLu;
        _published.truePeakDb = tpDb;
        _published.peakLeftDb = peakDbL;
        _published.peakRightDb = peakDbR;
        _published.rmsLeftDb = rmsDbL;
        _published.rmsRightDb = rmsDbR;
        _published.peakHoldLeftDb = _peakHoldDbL;
        _published.peakHoldRightDb = _peakHoldDbR;
        _published.phaseCorrelation = _corrSmooth;
        _published.stereoBalance = _balSmooth;
        _published.sampleRate = _producerSampleRate;
        _published.polarLevel = _polarSmooth;
        _published.historyCount = _historyCount;
        _published.historyWriteIdx = _historyWriteIdx;
        _published.historyInt = _histInt;
        _published.historyShort = _histShort;
        _published.historyMom = _histMom;
        _published.framesSinceReset = _framesSinceReset;
        _published.resetGen = _producerResetGen;
    }
}

void InsightAnalyzer::updateSpectrumAndVectorLocked(uint64_t framesSinceReset, int32_t sampleRate) noexcept {
    if (framesSinceReset == 0) {
        return;
    }
    if (_hasComputedFft && _lastFftFramesPushed == framesSinceReset) {
        return;
    }

    const size_t avail = static_cast<size_t>(std::min<uint64_t>(kFftSize, framesSinceReset));
    if (avail < kFftSize) {
        _leftBuf.fill(0.0f);
        _rightBuf.fill(0.0f);
        _ring.readLatest(_leftBuf.data() + (kFftSize - avail), _rightBuf.data() + (kFftSize - avail), avail);
    } else {
        _ring.readLatest(_leftBuf.data(), _rightBuf.data(), kFftSize);
    }

    // 512 Stereo Vector Points from latest up to 2048 frames, radially normalized
    // so hypot(L, R) == hypot(Mid, Side) <= 0.985 (never escapes unit semicircle)
    constexpr float kMaxVecRadius = 0.985f;
    const size_t vecSamples = std::min<size_t>(2048, avail);
    const size_t vecStart = kFftSize - vecSamples;
    std::array<float, kProVectorPairs> sampledL{};
    std::array<float, kProVectorPairs> sampledR{};
    float radialPeak = 0.08f;
    for (size_t i = 0; i < kProVectorPairs; ++i) {
        const size_t idx = std::min(kFftSize - 1, vecStart + (i * vecSamples) / kProVectorPairs);
        const float l = _leftBuf[idx];
        const float r = _rightBuf[idx];
        sampledL[i] = l;
        sampledR[i] = r;
        const float mag = std::hypot(l, r);
        if (std::isfinite(mag)) {
            radialPeak = std::max(radialPeak, mag);
        }
    }
    const float invRadialPeak = 1.0f / radialPeak;
    for (size_t i = 0; i < kProVectorPairs; ++i) {
        float nl = sampledL[i] * invRadialPeak;
        float nr = sampledR[i] * invRadialPeak;
        if (!std::isfinite(nl) || !std::isfinite(nr)) {
            nl = 0.0f;
            nr = 0.0f;
        } else {
            const float mag = std::hypot(nl, nr);
            if (mag > kMaxVecRadius) {
                const float s = kMaxVecRadius / mag;
                nl *= s;
                nr *= s;
            }
        }
        _proVectorPoints[i * 2] = nl;
        _proVectorPoints[i * 2 + 1] = nr;
    }

    // Downsample 512 -> 64 peak-representative radial-bounded pairs for lightweight snapshots
    constexpr size_t kGroupSize = kProVectorPairs / 64;
    for (size_t b = 0; b < 64; ++b) {
        float bestMagSq = -1.0f;
        float bestL = 0.0f;
        float bestR = 0.0f;
        const size_t base = b * kGroupSize;
        for (size_t k = 0; k < kGroupSize; ++k) {
            const float nl = _proVectorPoints[(base + k) * 2];
            const float nr = _proVectorPoints[(base + k) * 2 + 1];
            const float magSq = nl * nl + nr * nr;
            if (magSq > bestMagSq) {
                bestMagSq = magSq;
                bestL = nl;
                bestR = nr;
            }
        }
        _vectorPoints[b * 2] = bestL;
        _vectorPoints[b * 2 + 1] = bestR;
    }

    // 8192-point 4-term Blackman-Harris FFT on mono mid sum
    for (size_t i = 0; i < kFftSize; ++i) {
        _monoBuf[i] = 0.5f * (_leftBuf[i] + _rightBuf[i]) * _bhWindow[i];
    }

#ifdef __APPLE__
    if (!_fftSetup) return;
    DSPSplitComplex split{_fftReal.data(), _fftImag.data()};
    vDSP_ctoz(reinterpret_cast<const DSPComplex*>(_monoBuf.data()), 2, &split, 1, kFftSize / 2);
    vDSP_fft_zrip(_fftSetup, &split, 1, 13, FFT_FORWARD);
    // Clear Nyquist packed into imagp[0] before squared magnitude
    _fftImag[0] = 0.0f;
    vDSP_zvmags(&split, 1, _fftMagSq.data(), 1, kFftSize / 2);
    // vDSP_fft_zrip scales output by 2.0 relative to standard DFT; coherent gain of BH = 0.35875
    const float normScale = 1.0f / ((static_cast<float>(kFftSize) * 0.35875f) * (static_cast<float>(kFftSize) * 0.35875f));
#else
    std::array<float, kFftSize> fullReal{};
    std::array<float, kFftSize> fullImag{};
    std::copy(_monoBuf.begin(), _monoBuf.end(), fullReal.begin());
    runRadix2FftFallback(fullReal.data(), fullImag.data(), kFftSize);
    for (size_t k = 0; k < kFftSize / 2; ++k) {
        _fftMagSq[k] = fullReal[k] * fullReal[k] + fullImag[k] * fullImag[k];
    }
    const float normScale = 1.0f / ((0.5f * static_cast<float>(kFftSize) * 0.35875f) * (0.5f * static_cast<float>(kFftSize) * 0.35875f));
#endif

    const float sr = static_cast<float>(std::max(8000, sampleRate));
    const float nyquist = sr * 0.495f;
    constexpr size_t maxBin = kFftSize / 2 - 2;
    const uint64_t deltaFrames = (framesSinceReset >= _lastFftFramesPushed)
        ? (framesSinceReset - _lastFftFramesPushed)
        : framesSinceReset;
    const float dt = std::clamp(static_cast<float>(deltaFrames) / sr, 0.016f, 0.25f);
    const float attackAlpha = 0.72f;
    const float releaseAlpha = std::clamp(1.0f - std::exp(-dt / 0.07f), 0.15f, 0.65f);

    for (int32_t b = 0; b < kSpecBins; ++b) {
        const double uCenter = static_cast<double>(b) / static_cast<double>(kSpecBins - 1);
        const double u0 = (static_cast<double>(b) - 0.5) / static_cast<double>(kSpecBins - 1);
        const double u1 = (static_cast<double>(b) + 0.5) / static_cast<double>(kSpecBins - 1);
        const float fCenter = static_cast<float>(20.0 * std::pow(1000.0, uCenter));
        const float hz0 = static_cast<float>(std::max(10.0, 20.0 * std::pow(1000.0, u0)));
        const float hz1 = static_cast<float>(std::min<double>(nyquist, 20.0 * std::pow(1000.0, u1)));

        float bandPower = 0.0f;
        if (fCenter < nyquist && hz1 > hz0) {
            const float binWidth = (hz1 - hz0) * static_cast<float>(kFftSize) / sr;
            if (binWidth < 1.5f) {
                const float kf = std::clamp(fCenter * static_cast<float>(kFftSize) / sr, 1.0f, static_cast<float>(maxBin));
                const size_t ki = static_cast<size_t>(kf);
                const float frac = kf - static_cast<float>(ki);
                const float p0 = _fftMagSq[ki] * normScale;
                const float p1 = _fftMagSq[ki + 1] * normScale;
                bandPower = p0 * (1.0f - frac) + p1 * frac;
            } else {
                size_t k0 = static_cast<size_t>(std::floor(hz0 * static_cast<float>(kFftSize) / sr));
                size_t k1 = static_cast<size_t>(std::ceil(hz1 * static_cast<float>(kFftSize) / sr));
                k0 = std::clamp<size_t>(k0, 1, maxBin);
                k1 = std::clamp<size_t>(std::max(k1, k0 + 1), k0 + 1, maxBin + 1);
                float peakP = 0.0f;
                float sumP = 0.0f;
                for (size_t k = k0; k < k1; ++k) {
                    const float p = _fftMagSq[k] * normScale;
                    peakP = std::max(peakP, p);
                    sumP += p;
                }
                const float rmsBin = std::sqrt(peakP) * 0.65f + std::sqrt(sumP) * 0.35f;
                bandPower = rmsBin * rmsBin;
            }
        }

        const float rawDb = 10.0f * std::log10(std::max(bandPower, 1e-10f));
        const float normMag = std::clamp((rawDb + 90.0f) / 90.0f, 0.0f, 1.0f);

        const float prev = _spectrumBins[static_cast<size_t>(b)];
        const float alpha = (!_hasComputedFft) ? 1.0f : ((normMag >= prev) ? attackAlpha : releaseAlpha);
        const float smoothed = prev + alpha * (normMag - prev);
        _spectrumBins[static_cast<size_t>(b)] = smoothed;

        if (normMag >= _spectrumPeakHold[static_cast<size_t>(b)]) {
            _spectrumPeakHold[static_cast<size_t>(b)] = normMag;
            _spectrumHoldTimers[static_cast<size_t>(b)] = 0.65f;
        } else if (_spectrumHoldTimers[static_cast<size_t>(b)] > 0.0f) {
            _spectrumHoldTimers[static_cast<size_t>(b)] = std::max(0.0f, _spectrumHoldTimers[static_cast<size_t>(b)] - dt);
        } else {
            const float decay = (12.0f / 90.0f) * dt;
            _spectrumPeakHold[static_cast<size_t>(b)] = std::max(smoothed, _spectrumPeakHold[static_cast<size_t>(b)] - decay);
        }
    }

    // Commit spectrogram row every ~100ms of pushed audio (or immediately on first frame)
    const uint64_t specHopFrames = static_cast<uint64_t>(std::max<int32_t>(160, static_cast<int32_t>(std::llround(0.1 * sr))));
    auto pushSpectrogramRow = [&]() {
        float* dst = _spectrogramRing.data() + static_cast<size_t>(_spectrogramWriteIdx) * kSpecBins;
        std::memcpy(dst, _spectrumBins.data(), sizeof(float) * kSpecBins);
        _spectrogramWriteIdx = (_spectrogramWriteIdx + 1) % kSpecCols;
        _spectrogramCount = std::min(kSpecCols, _spectrogramCount + 1);
    };

    if (_spectrogramCount == 0 && framesSinceReset > 0) {
        pushSpectrogramRow();
        _lastSpecFramesPushed = framesSinceReset;
    } else if (framesSinceReset > _lastSpecFramesPushed) {
        const uint64_t diff = framesSinceReset - _lastSpecFramesPushed;
        if (diff >= specHopFrames) {
            const uint64_t steps = std::min<uint64_t>(8, diff / specHopFrames);
            for (uint64_t s = 0; s < steps; ++s) {
                pushSpectrogramRow();
            }
            _lastSpecFramesPushed = framesSinceReset - (diff % specHopFrames);
        }
    }

    _lastFftFramesPushed = framesSinceReset;
    _hasComputedFft = true;
}

void InsightAnalyzer::computeProFrame(FurinaInsightProFrame& outFrame) noexcept {
    std::memset(&outFrame, 0, sizeof(FurinaInsightProFrame));

    std::lock_guard<std::mutex> consumerLock(_consumerMutex);
    const uint64_t reqGen = _requestedResetGen.load(std::memory_order_acquire);
    if (reqGen != _consumerResetGen) {
        resetConsumerState();
        _consumerResetGen = reqGen;
    }

    PublishedMeters m{};
    {
        std::lock_guard<std::mutex> pubLock(_publishMutex);
        m = _published;
    }

    const int32_t fallbackSr = std::max(8000, _targetSampleRate.load(std::memory_order_relaxed));
    if (m.resetGen != reqGen || m.framesSinceReset == 0) {
        outFrame.shortTermLufs = -70.0f;
        outFrame.integratedLufs = -70.0f;
        outFrame.momentaryLufs = -70.0f;
        outFrame.lraLu = 0.0f;
        outFrame.truePeakDb = -90.0f;
        outFrame.peakLeftDb = -90.0f;
        outFrame.peakRightDb = -90.0f;
        outFrame.rmsLeftDb = -90.0f;
        outFrame.rmsRightDb = -90.0f;
        outFrame.peakHoldLeftDb = -90.0f;
        outFrame.peakHoldRightDb = -90.0f;
        outFrame.phaseCorrelation = 1.0f;
        outFrame.stereoBalance = 0.0f;
        outFrame.sampleRate = fallbackSr;
        outFrame.fftSize = static_cast<int32_t>(kFftSize);
        outFrame.specCols = kSpecCols;
        outFrame.specBins = kSpecBins;
        outFrame.historyCount = 0;
        return;
    }

    updateSpectrumAndVectorLocked(m.framesSinceReset, m.sampleRate);

    outFrame.shortTermLufs = m.shortTermLufs;
    outFrame.integratedLufs = m.integratedLufs;
    outFrame.momentaryLufs = m.momentaryLufs;
    outFrame.lraLu = m.lraLu;
    outFrame.truePeakDb = m.truePeakDb;
    outFrame.peakLeftDb = m.peakLeftDb;
    outFrame.peakRightDb = m.peakRightDb;
    outFrame.rmsLeftDb = m.rmsLeftDb;
    outFrame.rmsRightDb = m.rmsRightDb;
    outFrame.peakHoldLeftDb = m.peakHoldLeftDb;
    outFrame.peakHoldRightDb = m.peakHoldRightDb;
    outFrame.phaseCorrelation = m.phaseCorrelation;
    outFrame.stereoBalance = m.stereoBalance;
    outFrame.sampleRate = m.sampleRate;
    outFrame.fftSize = static_cast<int32_t>(kFftSize);
    outFrame.specCols = kSpecCols;
    outFrame.specBins = kSpecBins;
    outFrame.historyCount = std::clamp(m.historyCount, 0, kHistoryCapacity);

    std::memcpy(outFrame.spectrumBins, _spectrumBins.data(), sizeof(float) * kSpecBins);
    std::memcpy(outFrame.spectrumPeakHold, _spectrumPeakHold.data(), sizeof(float) * kSpecBins);
    std::memcpy(outFrame.vectorPoints, _proVectorPoints.data(), sizeof(float) * (kProVectorPairs * 2));
    std::memcpy(outFrame.polarLevel, m.polarLevel.data(), sizeof(float) * 64);

    if (outFrame.historyCount > 0) {
        const int32_t startIdx = (m.historyCount < kHistoryCapacity) ? 0 : m.historyWriteIdx;
        for (int32_t i = 0; i < outFrame.historyCount; ++i) {
            const int32_t src = (startIdx + i) % kHistoryCapacity;
            outFrame.historyInt[i] = m.historyInt[static_cast<size_t>(src)];
            outFrame.historyShort[i] = m.historyShort[static_cast<size_t>(src)];
            outFrame.historyMom[i] = m.historyMom[static_cast<size_t>(src)];
        }
    }

    // Right-align recorded spectrogram rows so row 0 = oldest and row specCols-1 = newest
    if (_spectrogramCount > 0) {
        const int32_t oldestRingIdx = (_spectrogramCount < kSpecCols) ? 0 : _spectrogramWriteIdx;
        const int32_t dstStartRow = kSpecCols - _spectrogramCount;
        for (int32_t r = 0; r < _spectrogramCount; ++r) {
            const int32_t srcRow = (oldestRingIdx + r) % kSpecCols;
            std::memcpy(
                outFrame.spectrogramRows + static_cast<size_t>(dstStartRow + r) * kSpecBins,
                _spectrogramRing.data() + static_cast<size_t>(srcRow) * kSpecBins,
                sizeof(float) * kSpecBins
            );
        }
    }
}

void InsightAnalyzer::computeSnapshot(FurinaInsightSnapshot& outSnapshot, int32_t sampleRate) noexcept {
    std::lock_guard<std::mutex> consumerLock(_consumerMutex);
    const uint64_t reqGen = _requestedResetGen.load(std::memory_order_acquire);
    if (reqGen != _consumerResetGen) {
        resetConsumerState();
        _consumerResetGen = reqGen;
    }

    PublishedMeters m{};
    {
        std::lock_guard<std::mutex> pubLock(_publishMutex);
        m = _published;
    }

    if (m.resetGen != reqGen || m.framesSinceReset == 0) {
        outSnapshot.peakLeftDb = -90.0f;
        outSnapshot.peakRightDb = -90.0f;
        outSnapshot.rmsLeftDb = -90.0f;
        outSnapshot.rmsRightDb = -90.0f;
        outSnapshot.truePeakDb = -90.0f;
        outSnapshot.stereoBalance = 0.0f;
        outSnapshot.momentaryLufs = -70.0f;
        outSnapshot.phaseCorrelation = 1.0f;
        return;
    }

    const int32_t effectiveSr = m.sampleRate > 0 ? m.sampleRate : std::max(8000, sampleRate);
    updateSpectrumAndVectorLocked(m.framesSinceReset, effectiveSr);

    // Copy 256-sample oscilloscope trace from latest frames
    const size_t scopeAvail = static_cast<size_t>(std::min<uint64_t>(256, m.framesSinceReset));
    if (scopeAvail < 256) {
        std::memset(outSnapshot.scopeLeft, 0, sizeof(float) * 256);
        std::memset(outSnapshot.scopeRight, 0, sizeof(float) * 256);
        _ring.readLatest(outSnapshot.scopeLeft + (256 - scopeAvail), outSnapshot.scopeRight + (256 - scopeAvail), scopeAvail);
    } else {
        _ring.readLatest(outSnapshot.scopeLeft, outSnapshot.scopeRight, 256);
    }

    outSnapshot.peakLeftDb = m.peakLeftDb;
    outSnapshot.peakRightDb = m.peakRightDb;
    outSnapshot.rmsLeftDb = m.rmsLeftDb;
    outSnapshot.rmsRightDb = m.rmsRightDb;
    outSnapshot.truePeakDb = m.truePeakDb;
    outSnapshot.stereoBalance = m.stereoBalance;
    outSnapshot.momentaryLufs = m.momentaryLufs;
    outSnapshot.phaseCorrelation = m.phaseCorrelation;

    std::memcpy(outSnapshot.vectorPoints, _vectorPoints.data(), sizeof(float) * 128);

    // Downsample 128 log bins -> 64 legacy spectrum bins
    for (int32_t i = 0; i < 64; ++i) {
        outSnapshot.spectrumBins[i] = std::max(
            _spectrumBins[static_cast<size_t>(i * 2)],
            _spectrumBins[static_cast<size_t>(i * 2 + 1)]
        );
    }
}

} // namespace furina
