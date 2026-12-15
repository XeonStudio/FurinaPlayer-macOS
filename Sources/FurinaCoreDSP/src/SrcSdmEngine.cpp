#include "SrcSdmEngine.hpp"
#include <Accelerate/Accelerate.h>
#include <algorithm>
#include <cmath>
#include <cstring>

namespace furina {

namespace {
constexpr double kPiD = 3.14159265358979323846;

double besselI0(double x) {
    double sum = 1.0;
    double term = 1.0;
    const double sq = (x * x) * 0.25;
    for (int i = 1; i <= 28; ++i) {
        term *= sq / static_cast<double>(i * i);
        sum += term;
        if (term < 1e-15) break;
    }
    return sum;
}

double computeWindowVal(int index, int tapCount, const SrcProfileSpec& spec) {
    if (tapCount <= 1) return 1.0;
    const double pos = static_cast<double>(index) / static_cast<double>(tapCount - 1);
    const double centered = 2.0 * pos - 1.0;
    switch (spec.window) {
        case SrcWindowType::BlackmanHarris:
            return 0.35875 - 0.48829 * std::cos(2.0 * kPiD * pos)
                 + 0.14128 * std::cos(4.0 * kPiD * pos)
                 - 0.01168 * std::cos(6.0 * kPiD * pos);
        case SrcWindowType::Gaussian: {
            const double alpha = spec.windowParam > 0.0f ? static_cast<double>(spec.windowParam) : 3.2;
            return std::exp(-0.5 * std::pow(alpha * centered, 2.0));
        }
        case SrcWindowType::Kaiser: {
            const double beta = spec.windowParam > 0.0f ? static_cast<double>(spec.windowParam) : 12.0;
            return besselI0(beta * std::sqrt(std::max(0.0, 1.0 - centered * centered))) / besselI0(beta);
        }
        case SrcWindowType::Hann:
        default:
            return 0.5 - 0.5 * std::cos(2.0 * kPiD * pos);
    }
}

void fftInPlace(std::vector<double>& re, std::vector<double>& im, bool inverse) {
    const size_t n = re.size();
    size_t j = 0;
    for (size_t i = 0; i < n; ++i) {
        if (i < j) {
            std::swap(re[i], re[j]);
            std::swap(im[i], im[j]);
        }
        size_t bit = n >> 1;
        while ((j & bit) != 0) {
            j ^= bit;
            bit >>= 1;
        }
        j |= bit;
    }
    for (size_t len = 2; len <= n; len <<= 1) {
        const double ang = (inverse ? 2.0 : -2.0) * kPiD / static_cast<double>(len);
        const double wLenRe = std::cos(ang);
        const double wLenIm = std::sin(ang);
        const size_t half = len >> 1;
        for (size_t start = 0; start < n; start += len) {
            double curRe = 1.0, curIm = 0.0;
            for (size_t k = 0; k < half; ++k) {
                const size_t u = start + k;
                const size_t v = u + half;
                const double tRe = re[v] * curRe - im[v] * curIm;
                const double tIm = re[v] * curIm + im[v] * curRe;
                re[v] = re[u] - tRe;
                im[v] = im[u] - tIm;
                re[u] += tRe;
                im[u] += tIm;
                const double nextRe = curRe * wLenRe - curIm * wLenIm;
                curIm = curRe * wLenIm + curIm * wLenRe;
                curRe = nextRe;
            }
        }
    }
    if (inverse) {
        const double inv = 1.0 / static_cast<double>(n);
        for (size_t i = 0; i < n; ++i) {
            re[i] *= inv;
            im[i] *= inv;
        }
    }
}

void convertToMinimumPhase(std::vector<double>& taps) {
    const size_t n = taps.size();
    size_t fftSize = 64;
    while (fftSize < std::max<size_t>(64, n * 8)) fftSize <<= 1;

    std::vector<double> re(fftSize, 0.0), im(fftSize, 0.0);
    std::copy(taps.begin(), taps.end(), re.begin());
    fftInPlace(re, im, false);
    for (size_t i = 0; i < fftSize; ++i) {
        const double mag = std::hypot(re[i], im[i]);
        re[i] = std::log(std::max(1e-12, mag));
        im[i] = 0.0;
    }
    fftInPlace(re, im, true);
    for (size_t i = 1; i < fftSize / 2; ++i) re[i] *= 2.0;
    re[fftSize / 2] = 0.0;
    for (size_t i = fftSize / 2 + 1; i < fftSize; ++i) re[i] = 0.0;
    std::fill(im.begin(), im.end(), 0.0);

    fftInPlace(re, im, false);
    for (size_t i = 0; i < fftSize; ++i) {
        const double mag = std::exp(re[i]);
        const double ph = im[i];
        re[i] = mag * std::cos(ph);
        im[i] = mag * std::sin(ph);
    }
    fftInPlace(re, im, true);

    double sum = 0.0;
    for (size_t i = 0; i < n; ++i) {
        taps[i] = re[i];
        sum += taps[i];
    }
    if (std::fabs(sum) > 1e-12) {
        const double inv = 1.0 / sum;
        for (double& v : taps) v *= inv;
    }
}

float simdDot(const float* a, const float* b, int32_t len) noexcept {
    float out = 0.0f;
    vDSP_dotpr(a, 1, b, 1, &out, static_cast<vDSP_Length>(len));
    return out;
}

constexpr std::array<float, 5> kNs5Coeffs{2.033f, -2.165f, 1.959f, -1.590f, 0.614f};
constexpr std::array<float, 9> kNs9Coeffs{2.412f, -3.370f, 3.937f, -4.174f, 3.353f, -2.205f, 1.281f, -0.569f, 0.0847f};
constexpr std::array<double, 8> kPoleSpreadByOrder{1.0, 0.5, 0.8, 0.5, 0.5, 0.35, 0.35, 0.5};

int resolveRuntimeTaps(const SrcProfileSpec& spec, int32_t quality, int32_t stageIdx) {
    int32_t scale = 1;
    if (quality == 1) scale = 2; // Balanced -> smaller taps divisor
    if (quality == 2) scale = 4; // LowLatency
    int32_t base = std::max(31, spec.referenceTaps / (scale * (stageIdx > 0 ? 2 : 1)));
    base = std::min<int32_t>(base, 511); // Fast real-time macOS callback cap
    return base | 1;
}

std::vector<double> mulLinear(const std::vector<double>& p, double z) {
    std::vector<double> next(p.size() + 1, 0.0);
    for (size_t i = 0; i < p.size(); ++i) {
        next[i] += p[i];
        next[i + 1] += p[i] * -z;
    }
    return next;
}

std::vector<double> mulQuad(const std::vector<double>& p, double twoCos) {
    std::vector<double> next(p.size() + 2, 0.0);
    for (size_t i = 0; i < p.size(); ++i) {
        next[i] += p[i];
        next[i + 1] += p[i] * -twoCos;
        next[i + 2] += p[i];
    }
    return next;
}

std::vector<double> mulConjPair(const std::vector<double>& p, double sumRe, double magSq) {
    std::vector<double> next(p.size() + 2, 0.0);
    for (size_t i = 0; i < p.size(); ++i) {
        next[i] += p[i];
        next[i + 1] += p[i] * -sumRe;
        next[i + 2] += p[i] * magSq;
    }
    return next;
}

double evalAtNyquist(const std::vector<double>& p) {
    double v = 0.0;
    for (size_t i = 0; i < p.size(); ++i) v += (i % 2 == 0) ? p[i] : -p[i];
    return v;
}

void maximallyFlatPoles(int order, double me2Mag, double spread, std::vector<double>& outDenom, double& outMaxMag) {
    std::vector<double> denom{1.0};
    double maxMag = 0.0;
    if (order % 2 == 1) {
        const double mb2 = 1.0 + me2Mag;
        const double pole = mb2 - std::sqrt(std::max(0.0, mb2 * mb2 - 1.0));
        denom = mulLinear(denom, pole);
        maxMag = std::max(maxMag, std::fabs(pole));
    }
    for (int pair = 1; pair <= order / 2; ++pair) {
        const double angle = spread * ((2 * pair - 1) * kPiD / order - kPiD);
        const double mb2Re = 1.0 + me2Mag * std::cos(angle);
        const double mb2Im = me2Mag * std::sin(angle);
        const double cRe = mb2Re * mb2Re - mb2Im * mb2Im - 1.0;
        const double cIm = 2.0 * mb2Re * mb2Im;
        const double cMag = std::hypot(cRe, cIm);
        const double sRe = std::sqrt(std::max(0.0, (cMag + cRe) * 0.5));
        const double sIm = (cIm >= 0.0 ? 1.0 : -1.0) * std::sqrt(std::max(0.0, (cMag - cRe) * 0.5));
        double pRe = mb2Re - sRe;
        double pIm = mb2Im - sIm;
        double magSq = pRe * pRe + pIm * pIm;
        if (magSq > 1.0) {
            pRe /= magSq;
            pIm = -pIm / magSq;
            magSq = pRe * pRe + pIm * pIm;
        }
        denom = mulConjPair(denom, 2.0 * pRe, magSq);
        maxMag = std::max(maxMag, std::sqrt(magSq));
    }
    outDenom = std::move(denom);
    outMaxMag = maxMag;
}

void buildBoundedNtf(
    int order,
    double ntfPeakGain,
    double nativeSampleRate,
    std::array<double, 8>& outFb,
    std::array<double, 8>& outDen,
    double& outRadius
) {
    const int safeOrder = std::clamp(order, 1, 8);
    const double safeGain = std::max(1.0, ntfPeakGain);
    const double safeRate = std::max(88200.0, nativeSampleRate);
    const bool extBand = safeRate >= 22579200.0;
    const double signalBand = extBand ? 100000.0 : 20000.0;

    int dcCount = (safeOrder % 2 == 1) ? 1 : 2;
    std::vector<double> pairFrac;
    switch (safeOrder) {
        case 3: pairFrac = {std::sqrt(3.0 / 5.0)}; break;
        case 4: pairFrac = {std::sqrt(5.0 / 7.0)}; break;
        case 5: pairFrac = {
            std::sqrt(5.0 / 9.0 - std::sqrt(25.0 / 81.0 - 5.0 / 21.0)),
            std::sqrt(5.0 / 9.0 + std::sqrt(25.0 / 81.0 - 5.0 / 21.0))
        }; break;
        case 6: pairFrac = {
            std::sqrt(7.0 / 11.0 - std::sqrt(56.0) / 33.0),
            std::sqrt(7.0 / 11.0 + std::sqrt(56.0) / 33.0)
        }; break;
        case 7: pairFrac = {0.40584371, 0.74153078, 0.94910785}; break;
        case 8: pairFrac = {0.50563161, 0.79017286, 0.95914731}; break;
        default: break;
    }

    std::vector<double> num{1.0};
    double numNyq = 1.0;
    for (int dc = 0; dc < dcCount; ++dc) {
        num = mulLinear(num, 1.0);
        numNyq *= 2.0;
    }
    for (double f : pairFrac) {
        const double freqHz = std::clamp(f, 0.0, 0.999) * signalBand;
        const double c = std::cos(2.0 * kPiD * freqHz / safeRate);
        num = mulQuad(num, 2.0 * c);
        numNyq *= 2.0 + 2.0 * c;
    }

    const double spread = kPoleSpreadByOrder[static_cast<size_t>(safeOrder - 1)];
    auto nyqGainFor = [&](double r) {
        std::vector<double> cand;
        double mm = 0.0;
        maximallyFlatPoles(safeOrder, r, spread, cand, mm);
        return std::fabs(numNyq) / std::max(1e-12, std::fabs(evalAtNyquist(cand)));
    };

    double lowR = 0.0, highR = 0.5;
    for (int exp = 0; exp < 64 && nyqGainFor(highR) < safeGain; ++exp) {
        lowR = highR;
        highR *= 2.0;
    }
    for (int it = 0; it < 120; ++it) {
        const double midR = 0.5 * (lowR + highR);
        if (midR == lowR || midR == highR) break;
        if (nyqGainFor(midR) < safeGain) lowR = midR;
        else highR = midR;
    }

    std::vector<double> poles;
    double maxMag = 0.0;
    maximallyFlatPoles(safeOrder, 0.5 * (lowR + highR), spread, poles, maxMag);
    outRadius = std::clamp(maxMag, 0.0, 0.999999);

    outFb.fill(0.0);
    outDen.fill(0.0);
    for (int i = 0; i < safeOrder; ++i) {
        const double d = static_cast<size_t>(i + 1) < poles.size() ? poles[static_cast<size_t>(i + 1)] : 0.0;
        const double n = static_cast<size_t>(i + 1) < num.size() ? num[static_cast<size_t>(i + 1)] : 0.0;
        outDen[static_cast<size_t>(i)] = d;
        outFb[static_cast<size_t>(i)] = d - n;
    }
}

struct SdmQualitySpec {
    int32_t order;
    double peakGain;
    double inputLimit;
    double stabilityLimit;
    double baseHeadroomDb;
    double ditherAmp;
    const char* id;
    const char* name;
    bool adaptive;
    bool ec;
};

SdmQualitySpec qualitySpecFor(int32_t q) {
    switch (q) {
        case 0: return {3, 1.50, 0.96, 3.25, 3.0, 5e-4, "furinaplayer-sdm-ntf3-safe-v5", "FurinaPlayer SDM NTF3 Safe", false, false};
        case 1: return {6, 1.65, 0.94, 3.50, 4.5, 2e-4, "furinaplayer-sdm-ntf6-hifi-v5", "FurinaPlayer SDM NTF6 HiFi", false, false};
        case 2: return {7, 1.60, 0.92, 3.75, 4.5, 1.5e-4, "furinaplayer-sdm-ntf7-reference-v5", "FurinaPlayer SDM NTF7 Reference", false, false};
        case 3: return {8, 1.65, 0.90, 4.00, 6.0, 1e-4, "furinaplayer-sdm-ntf8-insane-v5", "FurinaPlayer SDM NTF8 Insane", false, false};
        case 4: return {7, 1.60, 0.92, 3.75, 3.5, 1.5e-4, "furinaplayer-sdm-ntf7-adaptive-v5", "FurinaPlayer SDM NTF7 Adaptive", true, true};
        case 5: return {7, 1.60, 0.92, 3.75, 3.5, 1.5e-4, "furinaplayer-sdm-ntf7-adaptive-light-v5", "FurinaPlayer SDM NTF7 Adaptive Light", true, false};
        case 6: return {7, 1.60, 0.92, 3.75, 3.5, 1.5e-4, "furinaplayer-sdm-ntf7-adaptive-super-v5", "FurinaPlayer SDM NTF7 Adaptive Super", true, true};
        default: return {7, 1.60, 0.92, 3.75, 4.5, 1.5e-4, "furinaplayer-sdm-ntf7-reference-ec-v5", "FurinaPlayer SDM NTF7 Reference EC", false, true};
    }
}
} // namespace

// ============================================================================
// SRC Catalog (16 Calibrated FurinaPlayer Profiles)
// ============================================================================

const std::vector<SrcProfileSpec>& getSrcProfileCatalog() {
    static const std::vector<SrcProfileSpec> kCatalog = {
        {"furinaplayer-gauss-long", "FurinaPlayer Gauss Long", "Gaussian", "高阶高斯窗线性相位，阻带深且无预振铃音染，默认推荐。", SrcWindowType::Gaussian, SrcPhaseType::Linear, 1023, 145.0f, 0.050f, 0.965f, 3.20f},
        {"furinaplayer-gauss-short", "FurinaPlayer Gauss Short", "Gaussian", "轻量高斯线性相位，低群延迟与温暖流畅听感。", SrcWindowType::Gaussian, SrcPhaseType::Linear, 767, 138.0f, 0.060f, 0.960f, 2.90f},
        {"furinaplayer-gauss-xla", "FurinaPlayer Gauss XLA", "Gaussian", "超长高阶高斯线性相位，平滑高频延伸。", SrcWindowType::Gaussian, SrcPhaseType::Linear, 2047, 165.0f, 0.035f, 0.955f, 3.60f},
        {"furinaplayer-hb", "FurinaPlayer Halfband", "Halfband", "高效多相半带线性相位，天然契合 2x/4x/8x 级联。", SrcWindowType::Kaiser, SrcPhaseType::Linear, 255, 120.0f, 0.080f, 1.000f, 12.0f},
        {"furinaplayer-sinc-m", "FurinaPlayer Sinc M", "PolySinc", "中阶凯撒窗多相 Sinc，低互调失真与全平直通带。", SrcWindowType::Kaiser, SrcPhaseType::Linear, 511, 125.0f, 0.062f, 0.985f, 10.5f},
        {"furinaplayer-sinc-long", "FurinaPlayer Sinc Long", "PolySinc", "长阶凯撒多相 Sinc，群延迟严格恒定。", SrcWindowType::Kaiser, SrcPhaseType::Linear, 1023, 145.0f, 0.048f, 0.995f, 13.0f},
        {"furinaplayer-sinc-xla", "FurinaPlayer Sinc XLA", "PolySinc", "母带级超长凯撒 Sinc，保留全带宽空间空气感。", SrcWindowType::Kaiser, SrcPhaseType::Linear, 2047, 165.0f, 0.034f, 1.000f, 15.5f},
        {"furinaplayer-steep-short", "FurinaPlayer Steep Short", "Steep", "短阶 Blackman-Harris 陡峭砖墙滤波，轻量低耗时。", SrcWindowType::BlackmanHarris, SrcPhaseType::Linear, 511, 135.0f, 0.065f, 0.990f, 0.0f},
        {"furinaplayer-steep-long", "FurinaPlayer Steep Long", "Steep", "150 dB 陡峭砖墙滤波，深度隔绝超声镜像混叠。", SrcWindowType::BlackmanHarris, SrcPhaseType::Linear, 1023, 150.0f, 0.045f, 1.000f, 0.0f},
        {"furinaplayer-steep-xla", "FurinaPlayer Steep XLA", "Steep", "旗舰超长陡峭砖墙滤波，过渡带极窄。", SrcWindowType::BlackmanHarris, SrcPhaseType::Linear, 2047, 170.0f, 0.032f, 1.000f, 0.0f},
        {"furinaplayer-minring-lp", "FurinaPlayer MinRing LP", "MinRing", "轻量最小相位抗振铃，打击与拨弦起音敏捷。", SrcWindowType::Kaiser, SrcPhaseType::Minimum, 767, 135.0f, 0.055f, 0.940f, 11.0f},
        {"furinaplayer-minring-mp", "FurinaPlayer MinRing MP", "MinRing", "经典最小相位抗振铃，零前振铃能量聚焦。", SrcWindowType::Kaiser, SrcPhaseType::Minimum, 1023, 145.0f, 0.048f, 0.930f, 12.5f},
        {"furinaplayer-minring-extreme", "FurinaPlayer MinRing Extreme", "MinRing", "终极抗振铃最小相位 (β=17)，极深阻带兼零前振铃。", SrcWindowType::Kaiser, SrcPhaseType::Minimum, 3071, 178.0f, 0.026f, 0.915f, 17.0f},
        {"furinaplayer-apod-fast", "FurinaPlayer Apodizing Fast", "Apodizing", "轻量切趾滤波，柔化前期数码录音硬刺边缘。", SrcWindowType::Kaiser, SrcPhaseType::Linear, 767, 132.0f, 0.070f, 0.900f, 11.5f},
        {"furinaplayer-apod-gauss", "FurinaPlayer Apodizing Gauss", "Apodizing", "高斯切趾线性相位，消除砖墙谐波刺激感。", SrcWindowType::Gaussian, SrcPhaseType::Linear, 1535, 152.0f, 0.058f, 0.860f, 3.70f},
        {"furinaplayer-apod-extreme", "FurinaPlayer Apodizing Extreme", "Apodizing", "终极最小相位切趾，彻底消除前置振铃污染。", SrcWindowType::Kaiser, SrcPhaseType::Minimum, 4095, 190.0f, 0.030f, 0.835f, 18.0f}
    };
    return kCatalog;
}

void synthesizeSrcLowpassTaps(
    const SrcProfileSpec& spec,
    int32_t tapCount,
    double normalizedCutoff,
    double gain,
    std::vector<float>& outTaps
) {
    const int32_t taps = std::max<int32_t>(3, tapCount | 1);
    const double cutoff = std::clamp(normalizedCutoff, 0.005, 0.495);
    const double center = static_cast<double>(taps - 1) * 0.5;
    std::vector<double> linear(static_cast<size_t>(taps), 0.0);
    double sum = 0.0;

    for (int32_t i = 0; i < taps; ++i) {
        const double offset = static_cast<double>(i) - center;
        const double sincVal = std::fabs(offset) < 1e-12
            ? 1.0
            : std::sin(2.0 * kPiD * cutoff * offset) / (2.0 * kPiD * cutoff * offset);
        const double v = 2.0 * cutoff * sincVal * computeWindowVal(i, taps, spec);
        linear[static_cast<size_t>(i)] = v;
        sum += v;
    }
    if (std::fabs(sum) > 1e-12) {
        const double inv = 1.0 / sum;
        for (double& v : linear) v *= inv;
    }
    if (spec.phase == SrcPhaseType::Minimum) {
        convertToMinimumPhase(linear);
    }

    outTaps.resize(static_cast<size_t>(taps));
    for (int32_t i = 0; i < taps; ++i) {
        outTaps[static_cast<size_t>(i)] = static_cast<float>(linear[static_cast<size_t>(i)] * gain);
    }
}

// ============================================================================
// PolyphaseSrcResampler
// ============================================================================

PolyphaseSrcResampler::PolyphaseSrcResampler(
    int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode
) : _sourceRate(std::max(8000, sourceRate)),
    _targetRate(std::clamp(targetRate, 8000, 384000)),
    _filter1xIdx(filter1xIdx),
    _filterNxIdx(filterNxIdx),
    _quality(quality),
    _ditherMode(ditherMode) {
    rebuildStages();
}

void PolyphaseSrcResampler::configure(
    int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode, bool abCompareBypass
) {
    std::lock_guard<std::mutex> lock(_mutex);
    const int32_t s = std::max(8000, sourceRate);
    const int32_t t = std::clamp(targetRate, 8000, 384000);
    const bool changed = (s != _sourceRate || t != _targetRate || filter1xIdx != _filter1xIdx ||
                          filterNxIdx != _filterNxIdx || quality != _quality);
    _sourceRate = s;
    _targetRate = t;
    _filter1xIdx = filter1xIdx;
    _filterNxIdx = filterNxIdx;
    _quality = quality;
    _ditherMode = ditherMode;
    _abCompareBypass = abCompareBypass;
    if (changed) {
        rebuildStages();
    }
}

void PolyphaseSrcResampler::reset() {
    std::lock_guard<std::mutex> lock(_mutex);
    _phase = 0.0;
    _firstBlock = true;
    for (auto& st : _stages) {
        st.primed.fill(false);
        for (auto& h : st.history) std::fill(h.begin(), h.end(), 0.0f);
    }
    for (auto& ah : _arbHistory) ah.fill(0.0f);
    for (auto& ne : _noiseErr) ne.fill(0.0f);
    _noisePos.fill(0);
}

void PolyphaseSrcResampler::rebuildStages() {
    _stages.clear();
    _arbTable.clear();
    _phase = 0.0;
    _firstBlock = true;

    if (_sourceRate <= 0 || _targetRate <= 0 || _sourceRate == _targetRate) return;

    const auto& cat = getSrcProfileCatalog();
    auto specAt = [&](int32_t idx) -> const SrcProfileSpec& {
        return cat[static_cast<size_t>(std::clamp<int32_t>(idx, 0, static_cast<int32_t>(cat.size()) - 1))];
    };

    const bool exactPow2 = (_targetRate > _sourceRate) &&
                           (_targetRate % _sourceRate == 0) &&
                           ((_targetRate / _sourceRate == 2) || (_targetRate / _sourceRate == 4) || (_targetRate / _sourceRate == 8));

    if (exactPow2) {
        const int32_t ratio = _targetRate / _sourceRate;
        const int32_t stageCount = (ratio == 2) ? 1 : (ratio == 4 ? 2 : 3);
        int32_t cur = _sourceRate;
        for (int32_t s = 0; s < stageCount; ++s) {
            const auto& spec = specAt(cur < 50000 ? _filter1xIdx : _filterNxIdx);
            const int32_t taps = resolveRuntimeTaps(spec, _quality, s);
            const double cutoff = std::clamp(0.25 * std::max(0.75, 1.0 - spec.transitionRatio) * spec.cutoffScale, 0.05, 0.495);
            std::vector<float> full;
            synthesizeSrcLowpassTaps(spec, taps, cutoff, 2.0, full);

            const int32_t halfLen = (static_cast<int32_t>(full.size()) + 1) / 2;
            std::vector<float> evenB(static_cast<size_t>(halfLen), 0.0f);
            std::vector<float> oddB(static_cast<size_t>(halfLen), 0.0f);
            double sumE = 0.0, sumO = 0.0;
            for (int32_t k = 0; k < halfLen; ++k) {
                const size_t eIdx = static_cast<size_t>(k * 2);
                const size_t oIdx = static_cast<size_t>(k * 2 + 1);
                evenB[static_cast<size_t>(k)] = eIdx < full.size() ? full[eIdx] : 0.0f;
                oddB[static_cast<size_t>(k)] = oIdx < full.size() ? full[oIdx] : 0.0f;
                sumE += evenB[static_cast<size_t>(k)];
                sumO += oddB[static_cast<size_t>(k)];
            }
            if (std::fabs(sumE) > 1e-9) for (float& v : evenB) v = static_cast<float>(v / sumE);
            if (std::fabs(sumO) > 1e-9) for (float& v : oddB) v = static_cast<float>(v / sumO);

            TwoXStage st;
            st.subTaps = halfLen;
            st.evenRevTaps.resize(static_cast<size_t>(halfLen));
            st.oddRevTaps.resize(static_cast<size_t>(halfLen));
            for (int32_t k = 0; k < halfLen; ++k) {
                st.evenRevTaps[static_cast<size_t>(k)] = evenB[static_cast<size_t>(halfLen - 1 - k)];
                st.oddRevTaps[static_cast<size_t>(k)] = oddB[static_cast<size_t>(halfLen - 1 - k)];
            }
            for (int c = 0; c < 2; ++c) {
                st.history[static_cast<size_t>(c)].assign(static_cast<size_t>(std::max(1, halfLen - 1)), 0.0f);
                st.work[static_cast<size_t>(c)].assign(4096, 0.0f);
            }
            _stages.push_back(std::move(st));
            cur *= 2;
        }
    } else {
        const auto& spec = specAt(_sourceRate < 50000 ? _filter1xIdx : _filterNxIdx);
        const double ratioF = std::min(1.0, static_cast<double>(_targetRate) / static_cast<double>(_sourceRate)) * 0.5;
        const double cutoffNorm = std::clamp(ratioF * std::max(0.78, 1.0 - spec.transitionRatio) * spec.cutoffScale, 0.05, 0.495);
        const double bw = std::clamp(cutoffNorm * 2.0, 0.15, 0.985);
        constexpr int32_t center = kArbTaps / 2 - 1;

        _arbTable.resize(kArbPhases);
        for (int32_t p = 0; p < kArbPhases; ++p) {
            const double mu = static_cast<double>(p) / static_cast<double>(kArbPhases);
            std::vector<double> kernel(kArbTaps, 0.0);
            double sum = 0.0;
            for (int32_t k = 0; k < kArbTaps; ++k) {
                const double t = static_cast<double>(k - center) - mu;
                const double s = std::fabs(t) < 1e-9 ? 1.0 : std::sin(kPiD * bw * t) / (kPiD * bw * t);
                kernel[static_cast<size_t>(k)] = s * computeWindowVal(k, kArbTaps, spec);
                sum += kernel[static_cast<size_t>(k)];
            }
            if (std::fabs(sum) > 1e-12) {
                const double inv = 1.0 / sum;
                for (double& v : kernel) v *= inv;
            }
            if (spec.phase == SrcPhaseType::Minimum) convertToMinimumPhase(kernel);
            _arbTable[static_cast<size_t>(p)].resize(kArbTaps);
            for (int32_t k = 0; k < kArbTaps; ++k) {
                _arbTable[static_cast<size_t>(p)][static_cast<size_t>(k)] = static_cast<float>(kernel[static_cast<size_t>(k)]);
            }
        }
    }
}

float PolyphaseSrcResampler::applyDither(float val, int32_t ch) {
    if (_ditherMode == 0 || _abCompareBypass) {
        return std::clamp(val, -1.0f, 1.0f);
    }
    auto nextUniform = [&]() -> float {
        uint32_t x = _rngState;
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        _rngState = x;
        return static_cast<float>(x & 0xFFFFFFu) / 16777216.0f;
    };
    constexpr float lsb24 = 1.0f / static_cast<float>(1 << 23);
    const float tpdf = (nextUniform() + nextUniform() - 1.0f) * lsb24;

    if (_ditherMode == 1) return std::clamp(val + tpdf, -1.0f, 1.0f);

    auto& err = _noiseErr[static_cast<size_t>(ch)];
    int32_t& pos = _noisePos[static_cast<size_t>(ch)];
    if (_ditherMode == 2) {
        const float shaped = tpdf - 0.5f * err[0];
        err[0] = std::clamp(tpdf, -4.0f * lsb24, 4.0f * lsb24);
        return std::clamp(val + shaped, -1.0f, 1.0f);
    }

    const float* coeffs = (_ditherMode == 3) ? kNs5Coeffs.data() : kNs9Coeffs.data();
    const int32_t len = (_ditherMode == 3) ? 5 : 9;
    float feedback = 0.0f;
    for (int32_t k = 0; k < len; ++k) {
        feedback += coeffs[k] * err[static_cast<size_t>((pos - k - 1) & 15)];
    }
    const float ideal = val + feedback;
    const float quant = std::round((ideal + tpdf) / lsb24) * lsb24;
    const float qErr = std::clamp(quant - ideal, -6.0f * lsb24, 6.0f * lsb24);
    err[static_cast<size_t>(pos & 15)] = qErr;
    pos = (pos + 1) & 15;
    return std::clamp(val + qErr * 0.5f + tpdf * 0.5f, -1.0f, 1.0f);
}

int32_t PolyphaseSrcResampler::processInterleaved(const float* inputLR, int32_t inputFrames, float* outputLR, int32_t maxOutputFrames) {
    std::lock_guard<std::mutex> lock(_mutex);
    if (!inputLR || !outputLR || inputFrames <= 0 || maxOutputFrames <= 0) return 0;

    if (_sourceRate == _targetRate) {
        const int32_t n = std::min(inputFrames, maxOutputFrames);
        std::memcpy(outputLR, inputLR, static_cast<size_t>(n * 2) * sizeof(float));
        return n;
    }

    if (!_stages.empty() && !_abCompareBypass) {
        const int32_t factor = 1 << static_cast<int32_t>(_stages.size());
        const int32_t produced = std::min(inputFrames * factor, maxOutputFrames);
        const int32_t inUsed = produced / factor;
        if (inUsed <= 0) return 0;

        for (int c = 0; c < 2; ++c) {
            if (_inDeint[static_cast<size_t>(c)].size() < static_cast<size_t>(inUsed))
                _inDeint[static_cast<size_t>(c)].resize(static_cast<size_t>(inUsed) + 256);
            if (_outDeint[static_cast<size_t>(c)].size() < static_cast<size_t>(inUsed * factor))
                _outDeint[static_cast<size_t>(c)].resize(static_cast<size_t>(inUsed * factor) + 512);
        }
        for (int32_t f = 0; f < inUsed; ++f) {
            _inDeint[0][static_cast<size_t>(f)] = inputLR[f * 2];
            _inDeint[1][static_cast<size_t>(f)] = inputLR[f * 2 + 1];
        }

        for (int c = 0; c < 2; ++c) {
            const float* curIn = _inDeint[static_cast<size_t>(c)].data();
            int32_t curFrames = inUsed;
            for (size_t s = 0; s < _stages.size(); ++s) {
                auto& st = _stages[s];
                const int32_t histLen = static_cast<int32_t>(st.history[static_cast<size_t>(c)].size());
                const size_t neededWork = static_cast<size_t>(histLen + curFrames + 32);
                if (st.work[static_cast<size_t>(c)].size() < neededWork)
                    st.work[static_cast<size_t>(c)].resize(neededWork);
                float* work = st.work[static_cast<size_t>(c)].data();

                if (histLen > 0) {
                    if (!st.primed[static_cast<size_t>(c)]) {
                        st.primed[static_cast<size_t>(c)] = true;
                        std::fill_n(work, histLen, curFrames > 0 ? curIn[0] : 0.0f);
                    } else {
                        std::copy_n(st.history[static_cast<size_t>(c)].data(), histLen, work);
                    }
                }
                std::copy_n(curIn, curFrames, work + histLen);
                if (histLen > 0) {
                    std::copy_n(work + curFrames, histLen, st.history[static_cast<size_t>(c)].data());
                }

                float* nextBuf = nullptr;
                if (s + 1 == _stages.size()) {
                    nextBuf = _outDeint[static_cast<size_t>(c)].data();
                } else {
                    auto& scratch = (s == 0) ? _stageScratch0[static_cast<size_t>(c)] : _stageScratch1[static_cast<size_t>(c)];
                    if (scratch.size() < static_cast<size_t>(curFrames * 2)) scratch.resize(static_cast<size_t>(curFrames * 2) + 256);
                    nextBuf = scratch.data();
                }

                for (int32_t f = 0; f < curFrames; ++f) {
                    nextBuf[f * 2] = simdDot(work + f, st.evenRevTaps.data(), st.subTaps);
                    nextBuf[f * 2 + 1] = simdDot(work + f, st.oddRevTaps.data(), st.subTaps);
                }
                curIn = nextBuf;
                curFrames *= 2;
            }
        }

        for (int32_t f = 0; f < produced; ++f) {
            outputLR[f * 2] = applyDither(_outDeint[0][static_cast<size_t>(f)], 0);
            outputLR[f * 2 + 1] = applyDither(_outDeint[1][static_cast<size_t>(f)], 1);
        }
        return produced;
    }

    // Arbitrary ratio or A/B linear baseline path
    const double ratio = static_cast<double>(_sourceRate) / static_cast<double>(_targetRate);
    if (_firstBlock) {
        _firstBlock = false;
        _arbHistory[0].fill(inputLR[0]);
        _arbHistory[1].fill(inputLR[1]);
    }
    auto getSample = [&](int32_t frameIdx, int32_t c) -> float {
        if (frameIdx >= 0 && frameIdx < inputFrames) return inputLR[frameIdx * 2 + c];
        if (frameIdx < 0) {
            const int32_t hIdx = kArbTaps + frameIdx;
            if (hIdx >= 0 && hIdx < kArbTaps) return _arbHistory[static_cast<size_t>(c)][static_cast<size_t>(hIdx)];
            return inputLR[c];
        }
        return inputLR[(inputFrames - 1) * 2 + c];
    };

    int32_t outFrame = 0;
    double curPos = _phase;
    const bool useLinear = _abCompareBypass || _arbTable.empty();

    while (curPos < static_cast<double>(inputFrames) && outFrame < maxOutputFrames) {
        const int32_t intPos = static_cast<int32_t>(std::floor(curPos));
        const float frac = static_cast<float>(curPos - static_cast<double>(intPos));

        for (int32_t c = 0; c < 2; ++c) {
            float sample = 0.0f;
            if (useLinear) {
                const float x0 = getSample(intPos, c);
                const float x1 = getSample(intPos + 1, c);
                sample = x0 + frac * (x1 - x0);
            } else {
                const int32_t pIdx = std::clamp<int32_t>(static_cast<int32_t>(frac * kArbPhases), 0, kArbPhases - 1);
                const float* kernel = _arbTable[static_cast<size_t>(pIdx)].data();
                const int32_t startF = intPos - (kArbTaps / 2 - 1);
                if (startF >= 0 && startF + kArbTaps <= inputFrames) {
                    for (int32_t k = 0; k < kArbTaps; ++k) _arbScratch[static_cast<size_t>(k)] = inputLR[(startF + k) * 2 + c];
                    sample = simdDot(_arbScratch.data(), kernel, kArbTaps);
                } else {
                    float acc = 0.0f;
                    for (int32_t k = 0; k < kArbTaps; ++k) acc += getSample(startF + k, c) * kernel[k];
                    sample = acc;
                }
            }
            outputLR[outFrame * 2 + c] = _abCompareBypass ? std::clamp(sample, -1.0f, 1.0f) : applyDither(sample, c);
        }
        curPos += ratio;
        ++outFrame;
    }

    for (int32_t c = 0; c < 2; ++c) {
        for (int32_t k = 0; k < kArbTaps; ++k) {
            const int32_t idx = inputFrames - kArbTaps + k;
            if (idx >= 0) _arbHistory[static_cast<size_t>(c)][static_cast<size_t>(k)] = inputLR[idx * 2 + c];
            else if (idx + kArbTaps >= 0) _arbHistory[static_cast<size_t>(c)][static_cast<size_t>(k)] = _arbHistory[static_cast<size_t>(c)][static_cast<size_t>(idx + kArbTaps)];
            else _arbHistory[static_cast<size_t>(c)][static_cast<size_t>(k)] = 0.0f;
        }
    }
    _phase = curPos - static_cast<double>(inputFrames);
    return outFrame;
}

// ============================================================================
// SdmModulatorProcessor (ECHO SDM v5 + Adaptive/EC/Extra/Horizon/DoP)
// ============================================================================

SdmModulatorProcessor::SdmModulatorProcessor() {
    rebuildCoefficients(4, 7, 128, 0, 44100.0);
    reset();
}

void SdmModulatorProcessor::rebuildCoefficients(
    int32_t qualityProfile, int32_t explicitOrder, int32_t targetDsdRate, int32_t extraLoopMode, double baseSampleRate
) noexcept {
    const auto spec = qualitySpecFor(qualityProfile);
    const int32_t order = explicitOrder >= 3 && explicitOrder <= 8 ? explicitOrder : spec.order;
    const int32_t safeRateMult = (targetDsdRate == 64 || targetDsdRate == 128 || targetDsdRate == 256 || targetDsdRate == 512)
        ? targetDsdRate : 128;

    if (_qualityProfile == qualityProfile && _order == order && _targetRate == safeRateMult &&
        std::fabs(_baseSampleRate - baseSampleRate) < 1.0 && _extraLoopMode == extraLoopMode) {
        return;
    }

    _qualityProfile = qualityProfile;
    _order = order;
    _targetRate = safeRateMult;
    _extraLoopMode = extraLoopMode;
    _baseSampleRate = std::clamp(baseSampleRate, 44100.0, 768000.0);

    _peakGain = spec.peakGain;
    _inputLimit = spec.inputLimit;
    _stabilityLimit = spec.stabilityLimit;
    _ditherAmp = spec.ditherAmp;
    _isAdaptive = spec.adaptive;
    _hasEc = spec.ec;

    const double nativeRate = _baseSampleRate * static_cast<double>(_targetRate);
    _is512FsBand = nativeRate >= 22579200.0;

    buildBoundedNtf(_order, _peakGain, nativeRate, _fbCoeffs, _denCoeffs, _poleRadius);
    if (_isAdaptive) {
        double dummyRad = 0.0;
        buildBoundedNtf(_order, 1.35, nativeRate, _relaxedFbCoeffs, _relaxedDenCoeffs, dummyRad);
    }

    const int transportRate = static_cast<int>(std::max<long long>(1LL, std::llround(nativeRate / 16.0)));
    const double lowRateDb = _order >= 6 && transportRate <= 400000 ? 1.5 : 0.0;
    const double decDb = (_extraLoopMode == 2) ? 3.0 : (_extraLoopMode == 1 ? 1.5 : 0.0);
    const double highRateOffBonus = (_order >= 6 && (nativeRate / 16.0) > 200000.0 && !_isAdaptive && _extraLoopMode == 0) ? 2.0 : 0.0;
    const double insaneLowBonus = (_qualityProfile == 3 && (nativeRate / 16.0) <= 200000.0 && _extraLoopMode == 0) ? 1.0 : 0.0;
    const double mergedDec = (lowRateDb > 0.0 && _extraLoopMode == 2 && _qualityProfile != 3)
        ? std::max(lowRateDb, decDb) : (lowRateDb + decDb);
    _recommendedHeadroomDb = spec.baseHeadroomDb + highRateOffBonus + insaneLowBonus + mergedDec;
}

void SdmModulatorProcessor::configure(const FurinaDspConfig& cfg, float activeSampleRate) noexcept {
    const int32_t prevProfile = _soundProfile;
    _soundProfile = cfg.sdmSoundProfile;
    _dsd512PreMod = cfg.sdmDsd512PreMod;
    const double baseSr = (static_cast<int>(activeSampleRate) % 48000 == 0) ? 48000.0 : 44100.0;
    rebuildCoefficients(cfg.sdmQualityProfile, cfg.sdmOrder, cfg.sdmTargetDsdRate, cfg.sdmExtraLoopMode, baseSr);

    const float clampedSr = std::max(activeSampleRate, 8000.0f);
    if (std::fabs(_liveSr - clampedSr) > 1.0f || prevProfile != _soundProfile) {
        if (std::fabs(_liveSr - clampedSr) > 1.0f) {
            _liveSr = clampedSr;
            if (_liveSr <= 50000.0f) _liveOsr = 128;
            else if (_liveSr <= 100000.0f) _liveOsr = 64;
            else if (_liveSr <= 200000.0f) _liveOsr = 32;
            else _liveOsr = 16;
            for (auto& e : _liveErr) e.fill(0.0);
            for (auto& c : _cicInt) c.fill(0);
            for (auto& c : _cicComb) c.fill(0);
            _liveCompZ1.fill(0.0f);
            _liveCompZ2.fill(0.0f);
            _liveWarmupFrames = 0;
        }
        // Reconstruction low-pass filters after CIC3:
        // Stage 1: gentle droop compensation resonance near 0.42*fs; Stage 2: analog rolloff
        const bool softFilter = (_soundProfile == 1 || _soundProfile == 2);
        const float lpCut = std::min(_liveSr * (softFilter ? 0.39f : 0.43f), softFilter ? 18500.0f : 20500.0f);
        _liveLp1.setLowPass(_liveSr, lpCut, 0.541196f);
        _liveLp2.setLowPass(_liveSr, lpCut, softFilter ? 0.90f : 1.306563f);
    }
}

void SdmModulatorProcessor::reset() noexcept {
    _stabilityRecoveries = 0;
    _peakFeedbackState = 0.0;
    for (auto& s : _states) s.fill(0.0);
    _envelope.fill(0.0);
    _prevL = _prevR = 0.0f;
    _liveWarmupFrames = 0;
    for (auto& e : _liveErr) e.fill(0.0);
    for (auto& c : _cicInt) c.fill(0);
    for (auto& c : _cicComb) c.fill(0);
    _liveCompZ1.fill(0.0f);
    _liveCompZ2.fill(0.0f);
    _liveLp1.reset();
    _liveLp2.reset();
}

double SdmModulatorProcessor::nextDither() noexcept {
    if (_extraLoopMode == 3) return 0.0; // Off
    _rng = _rng * 1664525u + 1013904223u;
    const double r1 = static_cast<double>(_rng >> 16) / 65536.0 - 0.5;
    _rng = _rng * 1664525u + 1013904223u;
    const double r2 = static_cast<double>(_rng >> 16) / 65536.0 - 0.5;
    return (r1 + r2) * _ditherAmp;
}

int SdmModulatorProcessor::modulateSample(double inputSample, int channel) noexcept {
    const int ch = std::clamp(channel, 0, 1);
    const int ord = std::clamp(_order, 1, 8);

    double x = inputSample;
    if (_soundProfile == 3) { // WarmVintage slight 2nd/3rd harmonic bloom
        x = x * 0.98 + 0.02 * (x * x * (x >= 0.0 ? 1.0 : -1.0));
    }
    const double clamped = std::clamp(x, -_inputLimit, _inputLimit);

    double blend = 0.0;
    if (_isAdaptive) {
        _envelope[static_cast<size_t>(ch)] = std::max(std::fabs(clamped), _envelope[static_cast<size_t>(ch)] * 0.9985);
        blend = std::clamp((_envelope[static_cast<size_t>(ch)] - 0.35) / 0.55, 0.0, 1.0);
    }

    auto* st = _states[static_cast<size_t>(ch)].data();
    double loopFilter = 0.0;
    for (int i = 0; i < ord; ++i) {
        const double c = blend > 0.0
            ? _fbCoeffs[static_cast<size_t>(i)] * (1.0 - blend) + _relaxedFbCoeffs[static_cast<size_t>(i)] * blend
            : _fbCoeffs[static_cast<size_t>(i)];
        loopFilter += c * st[i];
    }
    double ecTerm = 0.0;
    if (_hasEc && ord >= 2) {
        const double ecW = (_qualityProfile == 6) ? 0.028 : 0.016;
        ecTerm = ecW * (st[0] - st[1]);
    }

    const double absLoop = std::fabs(loopFilter);
    if (absLoop > _peakFeedbackState) _peakFeedbackState = absLoop;
    if (absLoop > _stabilityLimit) {
        ++_stabilityRecoveries;
        std::fill_n(st, ord, 0.0);
        loopFilter = 0.0;
        ecTerm = 0.0;
    }

    const double dither = nextDither();
    const double u0 = clamped + loopFilter + ecTerm;

    int chosenBit = (u0 + dither) >= 0.0 ? 1 : -1;
    if (_extraLoopMode == 1 || _extraLoopMode == 2) {
        auto evalCost = [&](int b0, int b1, bool twoStep) -> double {
            const double err0 = u0 - static_cast<double>(b0);
            double vNew0 = err0;
            for (int i = 0; i < ord; ++i) {
                const double d = blend > 0.0
                    ? _denCoeffs[static_cast<size_t>(i)] * (1.0 - blend) + _relaxedDenCoeffs[static_cast<size_t>(i)] * blend
                    : _denCoeffs[static_cast<size_t>(i)];
                vNew0 -= d * st[i];
            }
            const double cost = vNew0 * vNew0 + 0.15 * err0 * err0;
            if (!twoStep) return cost;

            double nextLoop = 0.0;
            for (int i = 0; i < ord; ++i) {
                const double s = (i == 0) ? vNew0 : st[i - 1];
                const double c = blend > 0.0
                    ? _fbCoeffs[static_cast<size_t>(i)] * (1.0 - blend) + _relaxedFbCoeffs[static_cast<size_t>(i)] * blend
                    : _fbCoeffs[static_cast<size_t>(i)];
                nextLoop += c * s;
            }
            const double err1 = (clamped + nextLoop) - static_cast<double>(b1);
            const double d0 = blend > 0.0 ? _denCoeffs[0] * (1.0 - blend) + _relaxedDenCoeffs[0] * blend : _denCoeffs[0];
            double vNew1 = err1 - d0 * vNew0;
            for (int i = 1; i < ord; ++i) {
                const double d = blend > 0.0
                    ? _denCoeffs[static_cast<size_t>(i)] * (1.0 - blend) + _relaxedDenCoeffs[static_cast<size_t>(i)] * blend
                    : _denCoeffs[static_cast<size_t>(i)];
                vNew1 -= d * st[i - 1];
            }
            return cost + 0.85 * (vNew1 * vNew1 + 0.1 * err1 * err1);
        };

        if (_extraLoopMode == 1) {
            chosenBit = (evalCost(1, 1, false) <= evalCost(-1, -1, false)) ? 1 : -1;
        } else {
            double bestCost = 1e30;
            for (int b0 : {-1, 1}) {
                for (int b1 : {-1, 1}) {
                    const double c = evalCost(b0, b1, true);
                    if (c < bestCost) {
                        bestCost = c;
                        chosenBit = b0;
                    }
                }
            }
        }
    }

    const double qErr = u0 - static_cast<double>(chosenBit);
    double vNew = qErr;
    for (int i = 0; i < ord; ++i) {
        const double d = blend > 0.0
            ? _denCoeffs[static_cast<size_t>(i)] * (1.0 - blend) + _relaxedDenCoeffs[static_cast<size_t>(i)] * blend
            : _denCoeffs[static_cast<size_t>(i)];
        vNew -= d * st[i];
    }
    for (int i = ord - 1; i > 0; --i) st[i] = st[i - 1];
    st[0] = vNew;
    return chosenBit;
}

void SdmModulatorProcessor::processLiveAudition(float* interleavedLR, int32_t frameCount) noexcept {
    if (!interleavedLR || frameCount <= 0) return;
    // Unconditionally-stable 3rd-order Lee NTF (fc=0.05*fs_osr, ||H||_inf=1.37) +
    // exact modular uint64 CIC3 decimator + inverse-sinc droop compensation + 4-pole LPF.
    // Input is safely scaled into the linear modulation window (-0.45..+0.45) and restored
    // back to unity loudness after CIC3 reconstruction so bypass switching never drops gain or pops.
    static constexpr double kNtfA[3] = { -2.374094743709352, 1.9293556690912153, -0.5320753683120918 };
    static constexpr double kNtfC[3] = { kNtfA[0] + 3.0, kNtfA[1] - 3.0, kNtfA[2] + 1.0 };

    const int osr = std::clamp(_liveOsr, 16, 128);
    const double invOsr = 1.0 / static_cast<double>(osr);
    const double modScale = 0.45;
    const double invCicGain = 1.0 / (static_cast<double>(osr) * static_cast<double>(osr) * static_cast<double>(osr) * modScale);
    const double ditherScale = (_extraLoopMode == 3) ? 0.0 : 2.0e-4;
    const bool warmVintage = (_soundProfile == 3);

    for (int32_t i = 0; i < frameCount; ++i) {
        const float dryL = interleavedLR[i * 2];
        const float dryR = interleavedLR[i * 2 + 1];

        // Softly compress extreme > 0 dBFS peaks only beyond 0.98 so modulator never saturates
        auto prepareInput = [&](float x) -> double {
            double xd = static_cast<double>(x);
            if (warmVintage) {
                xd += 0.005 * xd * xd * (xd >= 0.0 ? 1.0 : -1.0);
            }
            const double absX = std::fabs(xd);
            if (absX > 0.98) {
                xd = (xd >= 0.0 ? 1.0 : -1.0) * (0.98 + 0.06 * std::tanh((absX - 0.98) * 8.0));
            }
            return xd * modScale;
        };

        const double targetL = prepareInput(dryL);
        const double targetR = prepareInput(dryR);
        const double startL = static_cast<double>(_prevL);
        const double startR = static_cast<double>(_prevR);

        auto stepChannel = [&](int ch, double startVal, double endVal) -> float {
            double* err = _liveErr[static_cast<size_t>(ch)].data();
            uint64_t* integ = _cicInt[static_cast<size_t>(ch)].data();
            uint64_t* comb = _cicComb[static_cast<size_t>(ch)].data();

            for (int s = 1; s <= osr; ++s) {
                const double alpha = static_cast<double>(s) * invOsr;
                const double xin = startVal + (endVal - startVal) * alpha;
                const double fb = kNtfC[0] * err[0] + kNtfC[1] * err[1] + kNtfC[2] * err[2];
                const double u = xin - fb;
                double d = 0.0;
                if (ditherScale > 0.0) {
                    _rng = _rng * 1664525u + 1013904223u;
                    const double r1 = static_cast<double>(_rng >> 16) / 65536.0 - 0.5;
                    _rng = _rng * 1664525u + 1013904223u;
                    const double r2 = static_cast<double>(_rng >> 16) / 65536.0 - 0.5;
                    d = (r1 + r2) * ditherScale;
                }
                const int64_t bit = (u + d) >= 0.0 ? 1 : -1;
                const double qErr = static_cast<double>(bit) - u;
                double v0 = qErr - kNtfA[0] * err[0] - kNtfA[1] * err[1] - kNtfA[2] * err[2];
                // Soft numerical guardrail (natural max excursion is ~16; clamp at 64 without resetting state)
                v0 = std::clamp(v0, -64.0, 64.0);
                err[2] = err[1];
                err[1] = err[0];
                err[0] = v0;

                const uint64_t uBit = static_cast<uint64_t>(bit);
                integ[0] += uBit;
                integ[1] += integ[0];
                integ[2] += integ[1];
            }

            // Two's-complement unsigned modulo comb difference (guaranteed glitch-free indefinitely)
            const uint64_t x0 = integ[2];
            const uint64_t d1 = x0 - comb[0]; comb[0] = x0;
            const uint64_t d2 = d1 - comb[1]; comb[1] = d1;
            const uint64_t d3 = d2 - comb[2]; comb[2] = d2;
            const int64_t signedD3 = static_cast<int64_t>(d3);
            return static_cast<float>(static_cast<double>(signedD3) * invCicGain);
        };

        float recL = stepChannel(0, startL, targetL);
        float recR = stepChannel(1, startR, targetR);
        _prevL = static_cast<float>(targetL);
        _prevR = static_cast<float>(targetR);

        // Mild 3-tap inverse-sinc CIC droop compensator [-0.09, 1.18, -0.09] to keep 20Hz-18kHz flat
        auto comp = [](float x, float& z1, float& z2) -> float {
            const float y = -0.09f * z2 + 1.18f * z1 - 0.09f * x;
            z2 = z1;
            z1 = x;
            return y;
        };
        recL = comp(recL, _liveCompZ1[0], _liveCompZ2[0]);
        recR = comp(recR, _liveCompZ1[1], _liveCompZ2[1]);

        _liveLp1.processSample(recL, recR);
        _liveLp2.processSample(recL, recR);

        // Smooth 64-frame crossfade on start/rate-switch so CIC pipeline fill (3 frames) never clicks
        if (_liveWarmupFrames < 64) {
            const float wet = static_cast<float>(_liveWarmupFrames) / 64.0f;
            recL = dryL + (recL - dryL) * wet;
            recR = dryR + (recR - dryR) * wet;
            ++_liveWarmupFrames;
        }

        interleavedLR[i * 2] = std::clamp(recL, -1.0f, 1.0f);
        interleavedLR[i * 2 + 1] = std::clamp(recR, -1.0f, 1.0f);
    }
}

double SdmModulatorProcessor::computeNtfDb(double freqHz, double nativeRate) const noexcept {
    const double f = std::max(1.0, nativeRate);
    const double p = 2.0 * kPiD * std::max(0.0, freqHz) / f;
    double realDen = 1.0, imagDen = 0.0, realFb = 0.0, imagFb = 0.0;
    for (int i = 0; i < _order; ++i) {
        const double u = p * static_cast<double>(i + 1);
        const double cosU = std::cos(u);
        const double sinU = -std::sin(u);
        const double d = _denCoeffs[static_cast<size_t>(i)];
        const double c = _fbCoeffs[static_cast<size_t>(i)];
        realDen += d * cosU;
        imagDen += d * sinU;
        realFb += c * cosU;
        imagFb += c * sinU;
    }
    const double denMag = std::max(1e-15, std::hypot(realDen, imagDen));
    const double numMag = std::hypot(realDen - realFb, imagDen - imagFb);
    return 20.0 * std::log10(std::max(1e-12, numMag / denMag));
}

void SdmModulatorProcessor::evaluateTelemetry(const FurinaDspConfig& cfg, FurinaSdmTelemetry& outTelemetry) noexcept {
    std::memset(&outTelemetry, 0, sizeof(FurinaSdmTelemetry));
    SdmModulatorProcessor temp;
    const double baseSr = (cfg.sampleRate % 48000 == 0 && cfg.sampleRate > 0) ? 48000.0 : 44100.0;
    temp.rebuildCoefficients(cfg.sdmQualityProfile, cfg.sdmOrder, cfg.sdmTargetDsdRate, cfg.sdmExtraLoopMode, baseSr);

    const auto spec = qualitySpecFor(cfg.sdmQualityProfile);
    std::strncpy(outTelemetry.profileId, spec.id, sizeof(outTelemetry.profileId) - 1);
    std::strncpy(outTelemetry.profileName, spec.name, sizeof(outTelemetry.profileName) - 1);
    outTelemetry.order = temp._order;
    outTelemetry.targetRate = temp._targetRate;
    const double nativeRate = temp._baseSampleRate * static_cast<double>(temp._targetRate);
    outTelemetry.nativeSampleRateHz = static_cast<float>(nativeRate);
    outTelemetry.poleRadius = static_cast<float>(temp._poleRadius);
    outTelemetry.peakGain = static_cast<float>(temp._peakGain);
    outTelemetry.recommendedHeadroomDb = static_cast<float>(temp._recommendedHeadroomDb);
    outTelemetry.isExtended512FsBand = temp._is512FsBand;
    outTelemetry.isAdaptiveTier = temp._isAdaptive;
    outTelemetry.hasExtendedComp = temp._hasEc;

    for (int i = 0; i < 8; ++i) {
        outTelemetry.feedbackCoeffs[i] = static_cast<float>(temp._fbCoeffs[static_cast<size_t>(i)]);
        outTelemetry.denomCoeffs[i] = static_cast<float>(temp._denCoeffs[static_cast<size_t>(i)]);
    }

    const double baseLoad = static_cast<double>(temp._order) * 0.018;
    const double osrMult = (static_cast<double>(temp._targetRate) / 64.0) * 0.28 + 0.72;
    const double loopMult = (cfg.sdmExtraLoopMode == 2) ? 2.75 : (cfg.sdmExtraLoopMode == 1 ? 1.85 : 1.0);
    outTelemetry.realtimeBudgetRatio = static_cast<float>(std::clamp(baseLoad * osrMult * loopMult * 0.72, 0.04, 1.15));

    const double fMax = std::max(20000.0, nativeRate * 0.5);
    for (int p = 0; p < 96; ++p) {
        const double t = static_cast<double>(p) / 95.0;
        const double freq = 20.0 * std::pow(fMax / 20.0, t);
        outTelemetry.ntfCurveDb[p] = static_cast<float>(temp.computeNtfDb(freq, nativeRate));
    }
}

} // namespace furina

// ============================================================================
// C API Implementation for SRC & SDM
// ============================================================================

using namespace furina;

extern "C" {

int32_t furina_src_profile_count(void) {
    return static_cast<int32_t>(getSrcProfileCatalog().size());
}

bool furina_src_profile_get(int32_t index, FurinaSrcProfileInfo* outInfo) {
    const auto& cat = getSrcProfileCatalog();
    if (!outInfo || index < 0 || static_cast<size_t>(index) >= cat.size()) return false;
    std::memset(outInfo, 0, sizeof(FurinaSrcProfileInfo));
    const auto& s = cat[static_cast<size_t>(index)];
    std::strncpy(outInfo->id, s.id, sizeof(outInfo->id) - 1);
    std::strncpy(outInfo->name, s.name, sizeof(outInfo->name) - 1);
    std::strncpy(outInfo->family, s.family, sizeof(outInfo->family) - 1);
    std::strncpy(outInfo->description, s.description, sizeof(outInfo->description) - 1);
    outInfo->referenceTaps = s.referenceTaps;
    outInfo->attenuationDb = s.attenuationDb;
    outInfo->isMinimumPhase = (s.phase == SrcPhaseType::Minimum);
    return true;
}

void furina_src_eval_analysis(int32_t profileIndex, int32_t quality, int32_t sourceRate, FurinaSrcAnalysis* outAnalysis) {
    if (!outAnalysis) return;
    std::memset(outAnalysis, 0, sizeof(FurinaSrcAnalysis));
    const auto& cat = getSrcProfileCatalog();
    const auto& spec = cat[static_cast<size_t>(std::clamp<int32_t>(profileIndex, 0, static_cast<int32_t>(cat.size()) - 1))];
    const int32_t sr = std::max(8000, sourceRate);
    const int32_t taps = resolveRuntimeTaps(spec, quality, 0);
    const double cutoff = std::clamp(0.25 * std::max(0.75, 1.0 - spec.transitionRatio) * spec.cutoffScale, 0.05, 0.495);

    std::vector<float> kernel;
    synthesizeSrcLowpassTaps(spec, taps, cutoff, 1.0, kernel);

    constexpr size_t kFftSize = 1024;
    std::vector<double> re(kFftSize, 0.0), im(kFftSize, 0.0);
    for (size_t i = 0; i < std::min(kernel.size(), kFftSize); ++i) re[i] = kernel[i];
    fftInPlace(re, im, false);

    double maxPass = -200.0, minPass = 200.0, maxStop = -200.0;
    for (int p = 0; p < 128; ++p) {
        const size_t bin = static_cast<size_t>((p * (kFftSize / 2)) / 127);
        const double fNorm = static_cast<double>(bin) / static_cast<double>(kFftSize / 2);
        const double mag = std::hypot(re[bin], im[bin]);
        const double db = std::clamp(20.0 * std::log10(std::max(1e-10, mag)), -185.0, 6.0);
        outAnalysis->magDb[p] = static_cast<float>(db);
        if (fNorm <= cutoff * 1.65) {
            maxPass = std::max(maxPass, db);
            minPass = std::min(minPass, db);
        } else if (fNorm >= 0.55) {
            maxStop = std::max(maxStop, db);
        }
    }

    float maxAbs = 1e-6f;
    for (float v : kernel) maxAbs = std::max(maxAbs, std::fabs(v));
    const int32_t center = (spec.phase == SrcPhaseType::Minimum)
        ? 0
        : std::max<int32_t>(0, static_cast<int32_t>(kernel.size()) / 2 - 32);
    for (int i = 0; i < 64; ++i) {
        const int32_t idx = center + i;
        outAnalysis->impulse[i] = (idx >= 0 && idx < static_cast<int32_t>(kernel.size()))
            ? (kernel[static_cast<size_t>(idx)] / maxAbs)
            : 0.0f;
    }

    outAnalysis->passbandRippleDb = static_cast<float>(std::max(0.0, maxPass - minPass));
    outAnalysis->stopbandAttenuationDb = static_cast<float>(maxStop < -20.0 ? std::fabs(maxStop) : static_cast<double>(spec.attenuationDb));
    const double gSamples = (spec.phase == SrcPhaseType::Linear) ? (taps - 1) * 0.5 : taps * 0.08;
    outAnalysis->groupDelayMs = static_cast<float>(gSamples * 1000.0 / static_cast<double>(sr * 2));
    outAnalysis->analyzedTaps = taps;
    outAnalysis->isMinimumPhase = (spec.phase == SrcPhaseType::Minimum);
}

FurinaSrcResampler* furina_src_create(
    int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode
) {
    return reinterpret_cast<FurinaSrcResampler*>(
        new PolyphaseSrcResampler(sourceRate, targetRate, filter1xIdx, filterNxIdx, quality, ditherMode)
    );
}

void furina_src_destroy(FurinaSrcResampler* resampler) {
    delete reinterpret_cast<PolyphaseSrcResampler*>(resampler);
}

void furina_src_configure(
    FurinaSrcResampler* resampler, int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode, bool abCompareBypass
) {
    if (!resampler) return;
    reinterpret_cast<PolyphaseSrcResampler*>(resampler)->configure(
        sourceRate, targetRate, filter1xIdx, filterNxIdx, quality, ditherMode, abCompareBypass
    );
}

void furina_src_reset(FurinaSrcResampler* resampler) {
    if (!resampler) return;
    reinterpret_cast<PolyphaseSrcResampler*>(resampler)->reset();
}

int32_t furina_src_process_interleaved(
    FurinaSrcResampler* resampler, const float* inputLR, int32_t inputFrames, float* outputLR, int32_t maxOutputFrames
) {
    if (!resampler) return 0;
    return reinterpret_cast<PolyphaseSrcResampler*>(resampler)->processInterleaved(
        inputLR, inputFrames, outputLR, maxOutputFrames
    );
}

void furina_sdm_eval_telemetry(const FurinaDspConfig* config, FurinaSdmTelemetry* outTelemetry) {
    if (!config || !outTelemetry) return;
    SdmModulatorProcessor::evaluateTelemetry(*config, *outTelemetry);
}

int32_t furina_sdm_encode_pcm_to_dsd_bytes(
    const FurinaDspConfig* config,
    const float* inputLR,
    int32_t inputFrames,
    int32_t sourceSampleRate,
    uint8_t* outLeftDsdBytes,
    uint8_t* outRightDsdBytes,
    int32_t maxBytesPerChannel,
    int32_t* outTotalDsdBitsPerChannel
) {
    if (!config || !inputLR || inputFrames <= 0 || !outLeftDsdBytes || !outRightDsdBytes || maxBytesPerChannel <= 0) {
        return 0;
    }

    const int32_t osr = (config->sdmTargetDsdRate == 64 || config->sdmTargetDsdRate == 128 || config->sdmTargetDsdRate == 256 || config->sdmTargetDsdRate == 512)
        ? config->sdmTargetDsdRate : 64;
    const double baseRate = (sourceSampleRate % 48000 == 0 && sourceSampleRate > 0) ? 48000.0 : 44100.0;
    const double targetDsdHz = baseRate * static_cast<double>(osr);
    const double stepRatio = static_cast<double>(sourceSampleRate > 0 ? sourceSampleRate : 44100) / targetDsdHz;

    SdmModulatorProcessor mod;
    mod.configure(*config, static_cast<float>(sourceSampleRate > 0 ? sourceSampleRate : 44100));
    const float hrGain = dbToLinear(-mod.recommendedHeadroomDb());

    int32_t bytesWritten = 0;
    int32_t bitsWritten = 0;
    uint8_t byteL = 0, byteR = 0;
    int bitIdx = 0;
    double srcPos = 0.0;

    while (srcPos < static_cast<double>(inputFrames - 1) && bytesWritten < maxBytesPerChannel) {
        const int32_t i0 = static_cast<int32_t>(srcPos);
        const float frac = static_cast<float>(srcPos - static_cast<double>(i0));
        const float sL = (inputLR[i0 * 2] + frac * (inputLR[(i0 + 1) * 2] - inputLR[i0 * 2])) * hrGain;
        const float sR = (inputLR[i0 * 2 + 1] + frac * (inputLR[(i0 + 1) * 2 + 1] - inputLR[i0 * 2 + 1])) * hrGain;

        const int bitL = mod.modulateSample(static_cast<double>(sL), 0);
        const int bitR = mod.modulateSample(static_cast<double>(sR), 1);

        // DSF uses LSB-first byte ordering within each channel byte
        if (bitL > 0) byteL |= static_cast<uint8_t>(1u << bitIdx);
        if (bitR > 0) byteR |= static_cast<uint8_t>(1u << bitIdx);
        ++bitIdx;
        ++bitsWritten;

        if (bitIdx == 8) {
            outLeftDsdBytes[bytesWritten] = byteL;
            outRightDsdBytes[bytesWritten] = byteR;
            ++bytesWritten;
            byteL = 0;
            byteR = 0;
            bitIdx = 0;
        }
        srcPos += stepRatio;
    }

    if (outTotalDsdBitsPerChannel) *outTotalDsdBitsPerChannel = bitsWritten;
    return bytesWritten;
}

} // extern "C"
