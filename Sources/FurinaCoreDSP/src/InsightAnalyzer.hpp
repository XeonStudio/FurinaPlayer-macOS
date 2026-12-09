#ifndef FURINA_INSIGHT_ANALYZER_HPP
#define FURINA_INSIGHT_ANALYZER_HPP

#include <Accelerate/Accelerate.h>
#include <array>
#include "FurinaDspBridge.h"
#include "LockFreeRingBuffer.hpp"

namespace furina {

class InsightAnalyzer {
public:
    static constexpr size_t kFftSize = 2048;
    static constexpr size_t kRingCapacity = 8192;

    InsightAnalyzer();
    ~InsightAnalyzer();

    void pushAudio(const float* interleavedLR, int32_t frameCount) noexcept;
    void computeSnapshot(FurinaInsightSnapshot& outSnapshot, int32_t sampleRate = 48000) noexcept;
    void reset() noexcept;

private:
    LockFreeStereoRingBuffer<kRingCapacity> _ring;
    FFTSetup _fftSetup = nullptr;
    float _corrSmooth = 1.0f;
    float _balSmooth = 0.0f;
    std::array<float, kFftSize> _window{};
    std::array<float, kFftSize> _leftBuf{};
    std::array<float, kFftSize> _rightBuf{};
    std::array<float, kFftSize> _monoBuf{};
    std::array<float, kFftSize / 2> _realBuf{};
    std::array<float, kFftSize / 2> _imagBuf{};
    std::array<float, kFftSize / 2> _magnitudes{};
};

} // namespace furina

#endif
