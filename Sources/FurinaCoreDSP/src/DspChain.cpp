#include "FurinaDspBridge.h"
#include "DspProcessors.hpp"
#include "ExtraDspProcessors.hpp"
#include "SrcSdmEngine.hpp"
#include "InsightAnalyzer.hpp"
#include "OpraCatalog.hpp"
#include <atomic>
#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstring>
#include <mutex>
#include <sstream>
#include <string>

using namespace furina;

struct FurinaDspEngine {
    std::atomic<uint64_t> configVersion{0};
    FurinaDspConfig pendingConfig{};
    FurinaDspConfig activeConfig{};
    uint64_t appliedVersion{0};

    ParametricEq10Band mainEq;
    ParametricEq10Band opraEq;
    ArbitraryParametricEq advMainEq;
    ArbitraryParametricEq advOpraEq;
    DeEsserProcessor deEsser;
    MultibandCompressor3Band multiband;
    DynamicsCompressor compressor;
    BauerCrossfeed crossfeed;
    NeoverbProcessor reverb;
    SoundEffectsProcessor soundEffects;
    RoomCorrectionProcessor roomCorrection;
    VirtualSoundstageProcessor virtualStage;
    StereoFieldProcessor stereoField;
    SdmModulatorProcessor sdmModulator;
    TruePeakLimiter limiter;
    InsightAnalyzer analyzer;

    std::mutex irMutex;
    std::atomic<bool> dspActiveAtom{false};
    std::atomic<bool> limiterProtectingAtom{false};
    std::atomic<bool> roomIrLoadedAtom{false};
    std::atomic<int32_t> roomIrTapsAtom{0};
    std::atomic<int32_t> sdmRecoveriesAtom{0};
    std::atomic<float> sdmPeakFeedbackAtom{0.0f};
    std::atomic<float> sdmHeadroomAtom{4.5f};
};

namespace {
std::string toLowerAscii(const char* s) {
    std::string out;
    if (!s) return out;
    for (const char* p = s; *p; ++p) {
        out.push_back(static_cast<char>(std::tolower(static_cast<unsigned char>(*p))));
    }
    return out;
}

void applyConfigToProcessors(FurinaDspEngine* e, const FurinaDspConfig& cfg) noexcept {
    const float sr = static_cast<float>(std::max(cfg.sampleRate, 8000));
    e->mainEq.configure(sr, cfg.preampDb, cfg.eqBands);
    e->opraEq.configure(sr, cfg.opraPreampDb, cfg.opraBands);
    e->advMainEq.configure(sr, cfg.preampDb, cfg.parametricBands, cfg.parametricBandCount, cfg.eqTiltDb, cfg.eqStrengthPercent, false);
    e->advOpraEq.configure(sr, cfg.opraPreampDb, cfg.opraParametricBands, cfg.opraBandCount, 0.0f, 100.0f, cfg.opraVoicingAdjusted);
    e->deEsser.configure(sr, cfg.deEsserFreqHz, cfg.deEsserThresholdDb, cfg.deEsserAmount);
    e->multiband.configure(sr, cfg.multibandThresholdDb, cfg.multibandRatio, cfg.multibandLowGainDb, cfg.multibandMidGainDb, cfg.multibandHighGainDb);
    e->compressor.configure(sr, cfg.compThresholdDb, cfg.compRatio, cfg.compAttackMs, cfg.compReleaseMs, cfg.compMakeupDb);
    e->crossfeed.configure(sr, cfg.crossfeedLevel, cfg.crossfeedCutoffHz);
    e->reverb.configure(sr, cfg.reverbRoomSize, cfg.reverbDamping, cfg.reverbMix);
    e->soundEffects.configure(sr, cfg.soundEffectPreset, cfg.soundEffectMix);
    e->roomCorrection.configure(sr, cfg);
    e->virtualStage.configure(sr, cfg.virtualStageStrength, cfg.virtualStageAzimuth, cfg.virtualStageReflection, cfg.virtualStageHrtf);
    e->stereoField.configure(sr, cfg);
    e->sdmModulator.configure(cfg, sr);
    e->limiter.configure(sr, cfg.limiterCeilingDb);
}
} // namespace

extern "C" {

void furina_dsp_default_config(FurinaDspConfig* config, int32_t sampleRate) {
    if (!config) return;
    std::memset(config, 0, sizeof(FurinaDspConfig));
    config->sampleRate = sampleRate > 0 ? sampleRate : 48000;
    config->masterGain = 1.0f;

    config->eqEnabled = false;
    config->preampDb = 0.0f;
    config->parametricEqAdvanced = false;
    config->parametricBandCount = 5;
    config->eqTiltDb = 0.0f;
    config->eqStrengthPercent = 100.0f;
    constexpr float kInitFreqs[5] = {60.0f, 250.0f, 1000.0f, 4000.0f, 12000.0f};
    for (int i = 0; i < 5; ++i) {
        config->parametricBands[i].enabled = true;
        config->parametricBands[i].filterType = (i == 0 ? 1 : (i == 4 ? 2 : 0));
        config->parametricBands[i].freqHz = kInitFreqs[i];
        config->parametricBands[i].gainDb = 0.0f;
        config->parametricBands[i].q = (i == 0 || i == 4) ? 0.71f : 1.41f;
        config->parametricBands[i].scope = 0;
    }

    config->opraEnabled = false;
    config->opraPreampDb = 0.0f;
    config->opraAdvanced = false;
    config->opraBandCount = 0;
    config->opraVoicingAdjusted = false;

    config->headroomEnabled = true;
    config->headroomDb = -1.5f;

    config->compressorEnabled = false;
    config->compThresholdDb = -18.0f;
    config->compRatio = 3.0f;
    config->compAttackMs = 10.0f;
    config->compReleaseMs = 120.0f;
    config->compMakeupDb = 0.0f;

    config->stereoWidthEnabled = false;
    config->stereoWidth = 1.0f;

    config->crossfeedEnabled = false;
    config->crossfeedLevel = 0.25f;
    config->crossfeedCutoffHz = 700.0f;

    config->limiterEnabled = true;
    config->limiterCeilingDb = -0.1f;

    config->deEsserEnabled = false;
    config->deEsserFreqHz = 6500.0f;
    config->deEsserThresholdDb = -20.0f;
    config->deEsserAmount = 0.5f;

    config->multibandEnabled = false;
    config->multibandThresholdDb = -20.0f;
    config->multibandRatio = 2.5f;
    config->multibandLowGainDb = 0.0f;
    config->multibandMidGainDb = 0.0f;
    config->multibandHighGainDb = 0.0f;

    config->reverbEnabled = false;
    config->reverbRoomSize = 0.45f;
    config->reverbDamping = 0.35f;
    config->reverbMix = 0.18f;

    for (int i = 0; i < 6; ++i) {
        config->moduleOrder[i] = i;
    }

    // SRC defaults
    config->srcEnabled = false;
    config->srcTargetSampleRate = 0;
    config->srcMultiplier = 1;
    config->srcFilter1xIndex = 0; // ECHO Gauss Long
    config->srcFilterNxIndex = 3; // ECHO Halfband
    config->srcQuality = 0;       // Transparent
    config->srcDitherMode = 3;    // NS-5
    config->srcAbCompareBypass = false;

    // SDM defaults
    config->sdmEnabled = false;
    config->sdmTargetDsdRate = 128;
    config->sdmQualityProfile = 4; // Adaptive
    config->sdmOrder = 7;
    config->sdmExtraLoopMode = 0;  // Dither
    config->sdmSoundProfile = 0;   // Linear
    config->sdmDopPassthrough = true;
    config->sdmDsd512PreMod = false;
    config->sdmLiveAudition = false;

    // Sound effects defaults
    config->soundEffectEnabled = false;
    config->soundEffectPreset = 0;
    config->soundEffectMix = 0.85f;

    // Room correction defaults
    config->roomCorrectionEnabled = false;
    config->roomTrimDb = 0.0f;
    config->roomLowTiltDb = 0.0f;
    config->roomHighTiltDb = 0.0f;
    constexpr float kDefaultRoomFreqs[6] = {55.0f, 92.0f, 145.0f, 220.0f, 340.0f, 520.0f};
    for (int i = 0; i < 6; ++i) {
        config->roomModeFreqs[i] = kDefaultRoomFreqs[i];
        config->roomModeGainsDb[i] = 0.0f;
        config->roomModeQs[i] = 4.0f;
    }
    config->roomIrEnabled = false;

    // Virtual Soundstage defaults
    config->virtualStageEnabled = false;
    config->virtualStageStrength = 0.45f;
    config->virtualStageAzimuth = 30.0f;
    config->virtualStageReflection = 0.75f;
    config->virtualStageHrtf = true;

    // Stereo Field & Channel Matrix defaults
    config->stereoFieldEnabled = false;
    config->stereoCenterGainDb = 0.0f;
    config->stereoSideGainDb = 0.0f;
    config->stereoMonoBassHz = 80.0f;
    config->channelMatrixEnabled = false;
    config->matrixLL = 1.0f;
    config->matrixRL = 0.0f;
    config->matrixLR = 0.0f;
    config->matrixRR = 1.0f;
    config->channelMonoMode = 0;
    config->swapLeftRight = false;

    config->upsampleFactor = 1;
}

FurinaDspEngine* furina_dsp_create(int32_t sampleRate) {
    auto* engine = new FurinaDspEngine();
    furina_dsp_default_config(&engine->pendingConfig, sampleRate);
    engine->activeConfig = engine->pendingConfig;
    applyConfigToProcessors(engine, engine->activeConfig);
    return engine;
}

void furina_dsp_destroy(FurinaDspEngine* engine) {
    delete engine;
}

void furina_dsp_set_sample_rate(FurinaDspEngine* engine, int32_t sampleRate) {
    if (!engine || sampleRate <= 0) return;
    engine->pendingConfig.sampleRate = sampleRate;
    engine->configVersion.fetch_add(1, std::memory_order_release);
}

void furina_dsp_update_config(FurinaDspEngine* engine, const FurinaDspConfig* config) {
    if (!engine || !config) return;
    engine->pendingConfig = *config;
    engine->configVersion.fetch_add(1, std::memory_order_release);
}

void furina_dsp_reset(FurinaDspEngine* engine) {
    if (!engine) return;
    engine->mainEq.reset();
    engine->opraEq.reset();
    engine->advMainEq.reset();
    engine->advOpraEq.reset();
    engine->deEsser.reset();
    engine->multiband.reset();
    engine->compressor.reset();
    engine->crossfeed.reset();
    engine->reverb.reset();
    engine->soundEffects.reset();
    engine->roomCorrection.reset();
    engine->virtualStage.reset();
    engine->stereoField.reset();
    engine->sdmModulator.reset();
    engine->limiter.reset();
    engine->analyzer.reset();
}

void furina_dsp_process_interleaved(FurinaDspEngine* engine, float* interleavedLR, int32_t frameCount) {
    if (!engine || !interleavedLR || frameCount <= 0) return;

    const uint64_t ver = engine->configVersion.load(std::memory_order_acquire);
    if (ver != engine->appliedVersion) {
        engine->activeConfig = engine->pendingConfig;
        applyConfigToProcessors(engine, engine->activeConfig);
        engine->appliedVersion = ver;
    }

    const auto& cfg = engine->activeConfig;

    if (cfg.headroomEnabled) {
        const float hg = dbToLinear(std::clamp(cfg.headroomDb, -24.0f, 0.0f));
        for (int32_t i = 0; i < frameCount * 2; ++i) {
            interleavedLR[i] *= hg;
        }
    }

    if (cfg.soundEffectEnabled && cfg.soundEffectPreset > 0) {
        engine->soundEffects.process(interleavedLR, frameCount);
    }

    for (int slot = 0; slot < 6; ++slot) {
        switch (cfg.moduleOrder[slot]) {
            case 0:
                if (cfg.opraEnabled) {
                    if (cfg.opraAdvanced) engine->advOpraEq.process(interleavedLR, frameCount);
                    else engine->opraEq.process(interleavedLR, frameCount);
                }
                break;
            case 1:
                if (cfg.eqEnabled) {
                    if (cfg.parametricEqAdvanced) engine->advMainEq.process(interleavedLR, frameCount);
                    else engine->mainEq.process(interleavedLR, frameCount);
                }
                break;
            case 2:
                if (cfg.deEsserEnabled) engine->deEsser.process(interleavedLR, frameCount);
                break;
            case 3:
                if (cfg.multibandEnabled) engine->multiband.process(interleavedLR, frameCount);
                break;
            case 4:
                if (cfg.compressorEnabled) engine->compressor.process(interleavedLR, frameCount);
                break;
            case 5:
                if (cfg.reverbEnabled) engine->reverb.process(interleavedLR, frameCount);
                break;
            default:
                break;
        }
    }

    if (cfg.roomCorrectionEnabled) {
        std::unique_lock<std::mutex> lock(engine->irMutex, std::try_to_lock);
        if (lock.owns_lock()) {
            engine->roomCorrection.process(interleavedLR, frameCount);
        }
    }

    // Virtual Stage & Crossfeed are mutually exclusive in ECHO spatial design (Virtual Stage takes priority if enabled)
    if (cfg.virtualStageEnabled) {
        engine->virtualStage.process(interleavedLR, frameCount);
    } else if (cfg.crossfeedEnabled) {
        engine->crossfeed.process(interleavedLR, frameCount);
    }

    engine->stereoField.process(interleavedLR, frameCount, cfg);

    if (cfg.sdmEnabled && cfg.sdmLiveAudition) {
        engine->sdmModulator.processLiveAudition(interleavedLR, frameCount);
        engine->sdmRecoveriesAtom.store(engine->sdmModulator.stabilityRecoveries(), std::memory_order_relaxed);
        engine->sdmPeakFeedbackAtom.store(engine->sdmModulator.peakFeedbackState(), std::memory_order_relaxed);
    }
    engine->sdmHeadroomAtom.store(engine->sdmModulator.recommendedHeadroomDb(), std::memory_order_relaxed);

    if (cfg.masterGain != 1.0f) {
        const float g = std::clamp(cfg.masterGain, 0.0f, 2.0f);
        for (int32_t i = 0; i < frameCount * 2; ++i) {
            interleavedLR[i] *= g;
        }
    }

    if (cfg.limiterEnabled) {
        engine->limiter.process(interleavedLR, frameCount);
        engine->limiterProtectingAtom.store(engine->limiter.wasProtecting(), std::memory_order_relaxed);
    } else {
        engine->limiterProtectingAtom.store(false, std::memory_order_relaxed);
    }

    const bool anyActive = cfg.eqEnabled || cfg.opraEnabled || cfg.deEsserEnabled ||
                           cfg.multibandEnabled || cfg.compressorEnabled || cfg.reverbEnabled ||
                           (cfg.soundEffectEnabled && cfg.soundEffectPreset > 0) ||
                           cfg.roomCorrectionEnabled || cfg.virtualStageEnabled ||
                           cfg.crossfeedEnabled || cfg.stereoWidthEnabled || cfg.stereoFieldEnabled ||
                           cfg.channelMatrixEnabled || (cfg.channelMonoMode != 0) || cfg.swapLeftRight ||
                           (cfg.channelBalance != 0.0f) || cfg.invertPhaseLeft || cfg.invertPhaseRight ||
                           cfg.srcEnabled || cfg.sdmEnabled;
    engine->dspActiveAtom.store(anyActive, std::memory_order_relaxed);

    engine->analyzer.pushAudio(interleavedLR, frameCount);
}

void furina_dsp_get_insight_snapshot(FurinaDspEngine* engine, FurinaInsightSnapshot* outSnapshot) {
    if (!engine || !outSnapshot) return;
    std::memset(outSnapshot, 0, sizeof(FurinaInsightSnapshot));
    engine->analyzer.computeSnapshot(*outSnapshot, engine->activeConfig.sampleRate);
    outSnapshot->dspActive = engine->dspActiveAtom.load(std::memory_order_relaxed);
    outSnapshot->limiterProtecting = engine->limiterProtectingAtom.load(std::memory_order_relaxed);
    outSnapshot->clippingRisk = (outSnapshot->peakLeftDb > -0.3f || outSnapshot->peakRightDb > -0.3f);
    outSnapshot->roomIrLoaded = engine->roomIrLoadedAtom.load(std::memory_order_relaxed);
    outSnapshot->roomIrTaps = engine->roomIrTapsAtom.load(std::memory_order_relaxed);
    outSnapshot->sdmStabilityRecoveries = engine->sdmRecoveriesAtom.load(std::memory_order_relaxed);
    outSnapshot->sdmPeakFeedbackState = engine->sdmPeakFeedbackAtom.load(std::memory_order_relaxed);
    outSnapshot->sdmRecommendedHeadroomDb = engine->sdmHeadroomAtom.load(std::memory_order_relaxed);
}

void furina_dsp_eval_eq_curve(const FurinaDspConfig* config, float* outDb, int32_t pointCount) {
    if (!config || !outDb || pointCount <= 0) return;
    const float sr = static_cast<float>(std::max(config->sampleRate, 8000));
    constexpr float kPi = 3.14159265358979323846f;

    ArbitraryParametricEq advMain, advOpra;
    if (config->parametricEqAdvanced) {
        advMain.configure(sr, config->preampDb, config->parametricBands, config->parametricBandCount, config->eqTiltDb, config->eqStrengthPercent, false);
    }
    if (config->opraAdvanced) {
        advOpra.configure(sr, config->opraPreampDb, config->opraParametricBands, config->opraBandCount, 0.0f, 100.0f, config->opraVoicingAdjusted);
    }

    for (int32_t p = 0; p < pointCount; ++p) {
        const float t = pointCount > 1 ? static_cast<float>(p) / static_cast<float>(pointCount - 1) : 0.0f;
        const float freq = 20.0f * std::pow(1000.0f, t); // 20 Hz .. 20 kHz
        float totalDb = 0.0f;

        if (config->eqEnabled && config->parametricEqAdvanced) {
            totalDb += advMain.magnitudeDbAt(sr, freq);
        } else if (config->eqEnabled) {
            totalDb += config->preampDb;
        }

        if (config->opraEnabled && config->opraAdvanced) {
            totalDb += advOpra.magnitudeDbAt(sr, freq);
        } else if (config->opraEnabled) {
            totalDb += config->opraPreampDb;
        }

        const float w = 2.0f * kPi * freq / sr;
        const float cosW = std::cos(w);
        const float sinW = std::sin(w);

        auto evalBands = [&](const float bands[10]) {
            for (int b = 0; b < 10; ++b) {
                const float gainDb = std::clamp(bands[b], -18.0f, 18.0f);
                if (std::fabs(gainDb) < 0.01f) continue;
                const float f0 = ParametricEq10Band::kBandFreqs[static_cast<size_t>(b)];
                if (f0 >= sr * 0.49f) continue;
                const float A = std::pow(10.0f, gainDb / 40.0f);
                const float w0 = 2.0f * kPi * f0 / sr;
                const float alpha = std::sin(w0) / (2.0f * 1.414f);
                const float cw0 = std::cos(w0);
                const float b0 = 1.0f + alpha * A, b1 = -2.0f * cw0, b2 = 1.0f - alpha * A;
                const float a0 = 1.0f + alpha / A, a1 = -2.0f * cw0, a2 = 1.0f - alpha / A;
                const float cos2W = cosW * cosW - sinW * sinW;
                const float sin2W = 2.0f * sinW * cosW;
                const float numRe = b0 + b1 * cosW + b2 * cos2W;
                const float numIm = -b1 * sinW - b2 * sin2W;
                const float denRe = a0 + a1 * cosW + a2 * cos2W;
                const float denIm = -a1 * sinW - a2 * sin2W;
                const float mag2 = (numRe * numRe + numIm * numIm) / std::max(denRe * denRe + denIm * denIm, 1e-12f);
                totalDb += 10.0f * std::log10(std::max(mag2, 1e-9f));
            }
        };

        if (config->eqEnabled && !config->parametricEqAdvanced) evalBands(config->eqBands);
        if (config->opraEnabled && !config->opraAdvanced) evalBands(config->opraBands);
        outDb[p] = totalDb;
    }
}

void furina_dsp_eval_opra_curve(const FurinaDspConfig* config, float* outAdjustedDb, float* outOriginalDb, int32_t pointCount) {
    if (!config || pointCount <= 0) return;
    const float sr = static_cast<float>(std::max(config->sampleRate, 8000));
    ArbitraryParametricEq origEq, adjEq;
    if (config->opraAdvanced) {
        origEq.configure(sr, config->opraPreampDb, config->opraParametricBands, config->opraBandCount, 0.0f, 100.0f, false);
        adjEq.configure(sr, config->opraPreampDb, config->opraParametricBands, config->opraBandCount, 0.0f, 100.0f, config->opraVoicingAdjusted);
    } else {
        std::array<FurinaParametricBand, 10> tmp{};
        for (int i = 0; i < 10; ++i) {
            tmp[static_cast<size_t>(i)] = {true, 0, ParametricEq10Band::kBandFreqs[static_cast<size_t>(i)], config->opraBands[i], 1.414f, 0};
        }
        origEq.configure(sr, config->opraPreampDb, tmp.data(), 10, 0.0f, 100.0f, false);
        adjEq.configure(sr, config->opraPreampDb, tmp.data(), 10, 0.0f, 100.0f, config->opraVoicingAdjusted);
    }
    for (int32_t p = 0; p < pointCount; ++p) {
        const float t = pointCount > 1 ? static_cast<float>(p) / static_cast<float>(pointCount - 1) : 0.0f;
        const float freq = 20.0f * std::pow(1000.0f, t);
        if (outOriginalDb) outOriginalDb[p] = origEq.magnitudeDbAt(sr, freq);
        if (outAdjustedDb) outAdjustedDb[p] = adjEq.magnitudeDbAt(sr, freq);
    }
}

void furina_dsp_eval_room_curve(const FurinaDspConfig* config, float* outDb, int32_t pointCount) {
    if (!config || !outDb || pointCount <= 0) return;
    RoomCorrectionProcessor temp;
    temp.configure(static_cast<float>(std::max(config->sampleRate, 8000)), *config);
    temp.evalCurve(*config, outDb, pointCount);
}

bool furina_dsp_load_room_ir(FurinaDspEngine* engine, const float* leftTaps, const float* rightTaps, int32_t tapCount, int32_t irSampleRate) {
    if (!engine) return false;
    std::lock_guard<std::mutex> lock(engine->irMutex);
    const int32_t targetSr = std::max(engine->activeConfig.sampleRate, 8000);
    const bool ok = engine->roomCorrection.loadImpulseResponse(leftTaps, rightTaps, tapCount, irSampleRate, targetSr);
    engine->roomIrLoadedAtom.store(ok, std::memory_order_relaxed);
    engine->roomIrTapsAtom.store(ok ? engine->roomCorrection.irTapCount() : 0, std::memory_order_relaxed);
    return ok;
}

void furina_dsp_clear_room_ir(FurinaDspEngine* engine) {
    if (!engine) return;
    std::lock_guard<std::mutex> lock(engine->irMutex);
    engine->roomCorrection.clearImpulseResponse();
    engine->roomIrLoadedAtom.store(false, std::memory_order_relaxed);
    engine->roomIrTapsAtom.store(0, std::memory_order_relaxed);
}

bool furina_dsp_parse_apo_eq(const char* apoText, float* outPreampDb, float outBands10[10]) {
    if (!apoText || !outPreampDb || !outBands10) return false;
    *outPreampDb = 0.0f;
    for (int i = 0; i < 10; ++i) outBands10[i] = 0.0f;

    std::istringstream iss(apoText);
    std::string line;
    bool foundAny = false;

    auto mapFreqToNearestBand = [](float fc) -> int {
        int bestIdx = 0;
        float bestDist = 1e9f;
        for (int b = 0; b < 10; ++b) {
            const float f0 = ParametricEq10Band::kBandFreqs[static_cast<size_t>(b)];
            const float dist = std::fabs(std::log2(std::max(fc, 1.0f) / f0));
            if (dist < bestDist) {
                bestDist = dist;
                bestIdx = b;
            }
        }
        return bestIdx;
    };

    while (std::getline(iss, line)) {
        std::string lower = toLowerAscii(line.c_str());
        if (lower.find("preamp:") != std::string::npos) {
            const size_t pos = lower.find(':');
            if (pos != std::string::npos) {
                try {
                    *outPreampDb = std::clamp(std::stof(lower.substr(pos + 1)), -24.0f, 12.0f);
                    foundAny = true;
                } catch (...) {}
            }
        } else if (lower.find("filter") != std::string::npos && lower.find("fc") != std::string::npos) {
            if (lower.find("off") != std::string::npos && lower.find("on ") == std::string::npos) continue;
            const size_t fcPos = lower.find("fc");
            const size_t gainPos = lower.find("gain");
            if (fcPos != std::string::npos && gainPos != std::string::npos) {
                try {
                    const float fc = std::stof(lower.substr(fcPos + 2));
                    const float gain = std::clamp(std::stof(lower.substr(gainPos + 4)), -18.0f, 18.0f);
                    const int idx = mapFreqToNearestBand(fc);
                    outBands10[idx] = std::clamp(outBands10[idx] + gain, -18.0f, 18.0f);
                    foundAny = true;
                } catch (...) {}
            }
        }
    }
    return foundAny;
}

int32_t furina_opra_count(void) {
    return static_cast<int32_t>(getBuiltinOpraProfiles().size());
}

bool furina_opra_get(int32_t index, FurinaOpraProfile* outProfile) {
    const auto& list = getBuiltinOpraProfiles();
    if (!outProfile || index < 0 || static_cast<size_t>(index) >= list.size()) return false;
    *outProfile = list[static_cast<size_t>(index)];
    return true;
}

int32_t furina_opra_search(const char* query, int32_t* outIndices, int32_t maxResults) {
    const auto& list = getBuiltinOpraProfiles();
    if (!outIndices || maxResults <= 0) return 0;
    const std::string q = toLowerAscii(query);
    int32_t found = 0;
    for (size_t i = 0; i < list.size() && found < maxResults; ++i) {
        if (q.empty()) {
            outIndices[found++] = static_cast<int32_t>(i);
            continue;
        }
        const std::string combined = toLowerAscii(list[i].vendor) + " " + toLowerAscii(list[i].model);
        if (combined.find(q) != std::string::npos) {
            outIndices[found++] = static_cast<int32_t>(i);
        }
    }
    return found;
}

} // extern "C"
