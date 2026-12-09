#ifndef FURINA_LOCK_FREE_RING_BUFFER_HPP
#define FURINA_LOCK_FREE_RING_BUFFER_HPP

#include <atomic>
#include <array>
#include <algorithm>
#include <cstring>

namespace furina {

/// Single-producer single-consumer lock-free stereo ring buffer for real-time visualization.
template <size_t CapacityFrames>
class LockFreeStereoRingBuffer {
    static_assert((CapacityFrames & (CapacityFrames - 1)) == 0, "CapacityFrames must be power of two");

public:
    void pushInterleaved(const float* interleavedLR, size_t frames) noexcept {
        if (!interleavedLR || frames == 0) return;
        size_t writeIdx = _writePos.load(std::memory_order_relaxed);
        for (size_t i = 0; i < frames; ++i) {
            const size_t slot = (writeIdx + i) & (CapacityFrames - 1);
            _left[slot] = interleavedLR[i * 2];
            _right[slot] = interleavedLR[i * 2 + 1];
        }
        _writePos.store(writeIdx + frames, std::memory_order_release);
    }

    /// Reads the most recent `count` frames into `outLeft` and `outRight`. Safe from UI thread.
    void readLatest(float* outLeft, float* outRight, size_t count) const noexcept {
        const size_t n = std::min(count, CapacityFrames);
        const size_t writeIdx = _writePos.load(std::memory_order_acquire);
        const size_t start = (writeIdx >= n) ? (writeIdx - n) : 0;
        for (size_t i = 0; i < n; ++i) {
            const size_t slot = (start + i) & (CapacityFrames - 1);
            outLeft[i] = _left[slot];
            outRight[i] = _right[slot];
        }
    }

    void clear() noexcept {
        _left.fill(0.0f);
        _right.fill(0.0f);
        _writePos.store(0, std::memory_order_release);
    }

private:
    std::array<float, CapacityFrames> _left{};
    std::array<float, CapacityFrames> _right{};
    std::atomic<size_t> _writePos{0};
};

} // namespace furina

#endif
