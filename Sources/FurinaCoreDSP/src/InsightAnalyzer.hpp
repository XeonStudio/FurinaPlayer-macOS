#ifndef FURINA_INSIGHT_ANALYZER_HPP
#define FURINA_INSIGHT_ANALYZER_HPP

#ifdef __APPLE__
#include <Accelerate/Accelerate.h>
#endif
#include <array>
#include <atomic>
#include <cstdint>
#include <mutex>
#include "FurinaDspBridge.h"
#include "LockFreeRingBuffer.hpp"

namespace furina {

class InsightAnalyzer {
public:
    static constexpr size_t kFftSize = 8192;
    static constexpr size_t kRingCapacity = 16384;
    static constexpr size_t kProVectorPairs = 512;
    static constexpr int32_t kSpecCols = 64;
    static constexpr int32_t kSpecBins = 128;
    static constexpr int32_t kHistoryCapacity = 240;
    static constexpr int32_t kSubBlockCapacity = 30;
    static constexpr int32_t kHistBins = 801;
    static constexpr int32_t kTruePeakPhases = 4;
    static constexpr int32_t kTruePeakTaps = 12;

    InsightAnalyzer();
    ~InsightAnalyzer();

    void setSampleRate(int32_t sampleRate) noexcept;
    void pushAudio(const float* interleavedLR, int32_t frameCount) noexcept;
    void computeSnapshot(FurinaInsightSnapshot& outSnapshot, int32_t sampleRate = 48000) noexcept;
    void computeProFrame(FurinaInsightProFrame& outFrame) noexcept;
    void reset() noexcept;

private:
    struct PublishedMeters {
        float shortTermLufs = -70.0f;
        float integratedLufs = -70.0f;
        float momentaryLufs = -70.0f;
        float lraLu = 0.0f;
        float truePeakDb = -90.0f;
        float peakLeftDb = -90.0f;
        float peakRightDb = -90.0f;
        float rmsLeftDb = -90.0f;
        float rmsRightDb = -90.0f;
        float peakHoldLeftDb = -90.0f;
        float peakHoldRightDb = -90.0f;
        float phaseCorrelation = 1.0f;
        float stereoBalance = 0.0f;
        int32_t sampleRate = 48000;
        int32_t historyCount = 0;
        int32_t historyWriteIdx = 0;
        std::array<float, 64> polarLevel{};
        std::array<float, kHistoryCapacity> historyInt{};
        std::array<float, kHistoryCapacity> historyShort{};
        std::array<float, kHistoryCapacity> historyMom{};
        uint64_t framesSinceReset = 0;
        uint64_t resetGen = 0;
    };

    void updateSampleRateCoefficients(int32_t sampleRate) noexcept;
    void resetProducerState() noexcept;
    void resetConsumerState() noexcept;
    void buildPolyphaseSyncTable() noexcept;
    void buildBlackmanHarrisWindow() noexcept;

    float evaluateTruePeak(const std::array<float, kTruePeakTaps>& hist, int32_t writeIdx) const noexcept;
    void commitSubBlock() noexcept;
    void updatePartialLoudnessEstimate() noexcept;
    void computeIntegratedLufs() noexcept;
    void computeLra() noexcept;
    void appendHistoryPoint() noexcept;
    void updateSpectrumAndVectorLocked(uint64_t framesSinceReset, int32_t sampleRate) noexcept;

    LockFreeStereoRingBuffer<kRingCapacity> _ring;
    std::atomic<int32_t> _targetSampleRate{48000};
    std::atomic<uint64_t> _requestedResetGen{0};

    // Shared publication state (producer tries lock; never blocks audio thread)
    std::mutex _publishMutex;
    PublishedMeters _published{};

    // Producer-owned metering & BS.1770-4 state
    int32_t _producerSampleRate = 0;
    int32_t _hopFrames = 4800;
    int32_t _historyHopFrames = 12000;
    uint64_t _producerResetGen = 0;
    uint64_t _framesSinceReset = 0;

    // ITU-R BS.1770-4 K-weighting biquad coefficients (double precision)
    double _k1b0 = 1.0, _k1b1 = 0.0, _k1b2 = 0.0, _k1a1 = 0.0, _k1a2 = 0.0;
    double _k2b0 = 1.0, _k2b1 = 0.0, _k2b2 = 0.0, _k2a1 = 0.0, _k2a2 = 0.0;
    std::array<double, 2> _k1x1{}, _k1x2{}, _k1y1{}, _k1y2{};
    std::array<double, 2> _k2x1{}, _k2x2{}, _k2y1{}, _k2y2{};

    // 12-tap 4x polyphase True Peak filter
    std::array<std::array<float, kTruePeakTaps>, kTruePeakPhases> _tpTable{};
    std::array<float, kTruePeakTaps> _tpHistL{};
    std::array<float, kTruePeakTaps> _tpHistR{};
    int32_t _tpHistIdx = 0;
    float _truePeakLin = 0.0f;

    // 100ms sub-block loudness integration & gated histograms
    double _curSubEnergySum = 0.0;
    int32_t _curSubFrames = 0;
    std::array<double, kSubBlockCapacity> _subBlockRing{};
    int32_t _subBlockWriteIdx = 0;
    int32_t _subBlockFilled = 0;
    std::array<uint32_t, kHistBins> _intHistCounts{};
    std::array<double, kHistBins> _intHistPowerSum{};
    std::array<uint32_t, kHistBins> _lraHistCounts{};
    std::array<double, kHistBins> _lraHistPowerSum{};
    float _momentaryLufs = -70.0f;
    float _shortTermLufs = -70.0f;
    float _integratedLufs = -70.0f;
    float _lraLu = 0.0f;

    // Ballistic Peak / RMS / Peak Hold / Correlation / Balance / Polar
    float _peakLinL = 0.0f;
    float _peakLinR = 0.0f;
    float _rmsLinL = 0.0f;
    float _rmsLinR = 0.0f;
    float _peakHoldDbL = -90.0f;
    float _peakHoldDbR = -90.0f;
    double _peakHoldTimerL = 0.0;
    double _peakHoldTimerR = 0.0;
    float _corrSmooth = 1.0f;
    float _balSmooth = 0.0f;
    std::array<float, 64> _polarSmooth{};

    // 250ms Loudness History ring
    int32_t _framesSinceHistory = 0;
    int32_t _historyWriteIdx = 0;
    int32_t _historyCount = 0;
    std::array<float, kHistoryCapacity> _histInt{};
    std::array<float, kHistoryCapacity> _histShort{};
    std::array<float, kHistoryCapacity> _histMom{};

    // Consumer-owned FFT, spectrum, spectrogram & vector state
    std::mutex _consumerMutex;
#ifdef __APPLE__
    FFTSetup _fftSetup = nullptr;
#endif
    std::array<float, kFftSize> _bhWindow{};
    std::array<float, kFftSize> _leftBuf{};
    std::array<float, kFftSize> _rightBuf{};
    std::array<float, kFftSize> _monoBuf{};
    std::array<float, kFftSize / 2> _fftReal{};
    std::array<float, kFftSize / 2> _fftImag{};
    std::array<float, kFftSize / 2> _fftMagSq{};

    std::array<float, kSpecBins> _spectrumBins{};
    std::array<float, kSpecBins> _spectrumPeakHold{};
    std::array<float, kSpecBins> _spectrumHoldTimers{};
    std::array<float, 128> _vectorPoints{};
    std::array<float, kProVectorPairs * 2> _proVectorPoints{};
    std::array<float, kSpecCols * kSpecBins> _spectrogramRing{};
    int32_t _spectrogramWriteIdx = 0;
    int32_t _spectrogramCount = 0;
    uint64_t _lastSpecFramesPushed = 0;
    uint64_t _lastFftFramesPushed = 0;
    uint64_t _consumerResetGen = 0;
    bool _hasComputedFft = false;
};

} // namespace furina

#endif
