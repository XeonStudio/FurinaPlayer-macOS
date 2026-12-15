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
#include <vector>

using namespace furina;

struct FurinaDspEngine {
    std::mutex configMutex;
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
    if (cfg.neoverb.enabled) {
        e->reverb.configure(sr, cfg.neoverb);
    } else {
        e->reverb.configure(sr, cfg.reverbRoomSize, cfg.reverbDamping, cfg.reverbMix);
    }
    e->soundEffects.configure(sr, cfg.soundEffectPreset, cfg.soundEffectMix);
    e->roomCorrection.configure(sr, cfg);
    e->virtualStage.configure(sr, cfg.virtualStageStrength, cfg.virtualStageAzimuth, cfg.virtualStageReflection, cfg.virtualStageHrtf);
    e->stereoField.configure(sr, cfg);
    e->sdmModulator.configure(cfg, sr);
    e->limiter.configure(sr, cfg.limiterCeilingDb);
    e->analyzer.setSampleRate(static_cast<int32_t>(sr));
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

    // Neoverb 3-Engine Pro defaults
    config->neoverb.enabled = false;
    config->neoverb.presetIndex = 0;
    config->neoverb.blendX = 0.5f;
    config->neoverb.blendY = 0.45f;

    config->neoverb.reflectionsSpace = 31.0f;
    config->neoverb.reflectionsTimeMs = 31.0f;
    config->neoverb.reflectionsSize = 5.0f;
    config->neoverb.reflectionsDiffusion = 100.0f;
    config->neoverb.reflectionsAngle = 40.0f;
    config->neoverb.reflectionsLowpassHz = 4150.0f;

    config->neoverb.plateSpace = 1.1f;
    config->neoverb.plateType = 0;
    config->neoverb.plateSize = 7.0f;
    config->neoverb.plateDiffusion = 40.0f;
    config->neoverb.plateAttackPct = 25.0f;
    config->neoverb.plateCrossoverHz = 400.0f;
    config->neoverb.plateHiLoBalance = 0.4f;
    config->neoverb.plateDampingHz = 4020.0f;
    config->neoverb.plateSyncEnabled = false;

    config->neoverb.hallSpace = 2.5f;
    config->neoverb.hallType = 0;
    config->neoverb.hallSize = 11.0f;
    config->neoverb.hallDiffusion = 30.0f;
    config->neoverb.hallAttackPct = 43.0f;
    config->neoverb.hallCrossoverHz = 600.0f;
    config->neoverb.hallHiLoBalance = 0.45f;
    config->neoverb.hallDampingHz = 4800.0f;
    config->neoverb.hallSyncEnabled = false;

    config->neoverb.modMode = 0;
    config->neoverb.modRateHz = 0.48f;
    config->neoverb.modDepthPct = 25.0f;
    config->neoverb.preDelayMs = 20.0f;
    config->neoverb.smoothPct = 80.0f;
    config->neoverb.dryWetPct = 30.0f;
    config->neoverb.levelDb = 0.0f;

    config->neoverb.preEqEnabled = false;
    config->neoverb.reverbEqEnabled = false;
    constexpr float kNeoverbEqFreqs[3] = {120.0f, 1000.0f, 6000.0f};
    constexpr int32_t kNeoverbEqTypes[3] = {1, 0, 2};
    constexpr float kNeoverbEqQs[3] = {0.707f, 1.0f, 0.707f};
    for (int i = 0; i < 3; ++i) {
        config->neoverb.preEqBands[i] = {true, kNeoverbEqTypes[i], kNeoverbEqFreqs[i], 0.0f, kNeoverbEqQs[i], 0};
        config->neoverb.reverbEqBands[i] = {true, kNeoverbEqTypes[i], kNeoverbEqFreqs[i], 0.0f, kNeoverbEqQs[i], 0};
    }

    config->neoverb.autoCutEnabled = false;
    config->neoverb.unmaskEnabled = false;
    config->neoverb.unmaskAmountPct = 35.0f;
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
    {
        std::lock_guard<std::mutex> lock(engine->configMutex);
        engine->pendingConfig.sampleRate = sampleRate;
        engine->configVersion.fetch_add(1, std::memory_order_release);
    }
    engine->analyzer.setSampleRate(sampleRate);
}

void furina_dsp_update_config(FurinaDspEngine* engine, const FurinaDspConfig* config) {
    if (!engine || !config) return;
    {
        std::lock_guard<std::mutex> lock(engine->configMutex);
        engine->pendingConfig = *config;
        engine->configVersion.fetch_add(1, std::memory_order_release);
    }
    if (config->sampleRate > 0) {
        engine->analyzer.setSampleRate(config->sampleRate);
    }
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
        std::unique_lock<std::mutex> lock(engine->configMutex, std::try_to_lock);
        if (lock.owns_lock()) {
            engine->activeConfig = engine->pendingConfig;
            const uint64_t latestVer = engine->configVersion.load(std::memory_order_acquire);
            lock.unlock();
            applyConfigToProcessors(engine, engine->activeConfig);
            engine->appliedVersion = latestVer;
        }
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
                if (cfg.reverbEnabled || cfg.neoverb.enabled) engine->reverb.process(interleavedLR, frameCount);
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
                           cfg.multibandEnabled || cfg.compressorEnabled || cfg.reverbEnabled || cfg.neoverb.enabled ||
                           (cfg.soundEffectEnabled && cfg.soundEffectPreset > 0) ||
                           cfg.roomCorrectionEnabled || cfg.virtualStageEnabled ||
                           cfg.crossfeedEnabled || cfg.stereoWidthEnabled || cfg.stereoFieldEnabled ||
                           cfg.channelMatrixEnabled || (cfg.channelMonoMode != 0) || cfg.swapLeftRight ||
                           (cfg.channelBalance != 0.0f) || cfg.invertPhaseLeft || cfg.invertPhaseRight ||
                           cfg.srcEnabled || cfg.sdmEnabled;
    engine->dspActiveAtom.store(anyActive, std::memory_order_relaxed);

    engine->analyzer.pushAudio(interleavedLR, frameCount);
}

void furina_dsp_process_buffer(FurinaDspEngine* engine, float* interleavedLR, int32_t frameCount) {
    furina_dsp_process_interleaved(engine, interleavedLR, frameCount);
}

void furina_dsp_push_insight_samples(FurinaDspEngine* engine, const float* interleavedLR, int32_t frameCount) {
    if (!engine || !interleavedLR || frameCount <= 0) return;
    engine->analyzer.pushAudio(interleavedLR, frameCount);
}

void furina_dsp_get_insight_snapshot(FurinaDspEngine* engine, FurinaInsightSnapshot* outSnapshot) {
    if (!engine || !outSnapshot) return;
    std::memset(outSnapshot, 0, sizeof(FurinaInsightSnapshot));
    engine->analyzer.computeSnapshot(*outSnapshot);
    outSnapshot->dspActive = engine->dspActiveAtom.load(std::memory_order_relaxed);
    outSnapshot->limiterProtecting = engine->limiterProtectingAtom.load(std::memory_order_relaxed);
    outSnapshot->clippingRisk = (outSnapshot->peakLeftDb > -0.3f || outSnapshot->peakRightDb > -0.3f);
    outSnapshot->roomIrLoaded = engine->roomIrLoadedAtom.load(std::memory_order_relaxed);
    outSnapshot->roomIrTaps = engine->roomIrTapsAtom.load(std::memory_order_relaxed);
    outSnapshot->sdmStabilityRecoveries = engine->sdmRecoveriesAtom.load(std::memory_order_relaxed);
    outSnapshot->sdmPeakFeedbackState = engine->sdmPeakFeedbackAtom.load(std::memory_order_relaxed);
    outSnapshot->sdmRecommendedHeadroomDb = engine->sdmHeadroomAtom.load(std::memory_order_relaxed);
}

void furina_dsp_get_insight_pro_frame(FurinaDspEngine* engine, FurinaInsightProFrame* outFrame) {
    if (!engine || !outFrame) return;
    engine->analyzer.computeProFrame(*outFrame);
}

void furina_dsp_reset_insight_pro(FurinaDspEngine* engine) {
    if (!engine) return;
    engine->analyzer.reset();
}

void furina_dsp_eval_eq_curve(const FurinaDspConfig* config, float* outDb, int32_t pointCount) {
    if (!config || !outDb || pointCount <= 0) return;
    const float sr = static_cast<float>(std::max(config->sampleRate, 8000));
    constexpr float kPi = 3.14159265358979323846f;

    ArbitraryParametricEq advMain;
    if (config->parametricEqAdvanced) {
        advMain.configure(sr, config->preampDb, config->parametricBands, config->parametricBandCount, config->eqTiltDb, config->eqStrengthPercent, false);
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

void furina_dsp_eval_neoverb_eq_curve(const FurinaDspConfig* config, bool isReverbEq, int32_t sampleRate, float* outDb, int32_t pointCount) {
    if (!config || !outDb || pointCount <= 0) return;
    const float sr = static_cast<float>(std::max(sampleRate > 0 ? sampleRate : config->sampleRate, 8000));
    const FurinaParametricBand* bands = isReverbEq ? config->neoverb.reverbEqBands : config->neoverb.preEqBands;
    ArbitraryParametricEq eq;
    eq.configure(sr, 0.0f, bands, 3, 0.0f, 100.0f, false);
    for (int32_t p = 0; p < pointCount; ++p) {
        const float t = pointCount > 1 ? static_cast<float>(p) / static_cast<float>(pointCount - 1) : 0.0f;
        const float freq = 20.0f * std::pow(1000.0f, t);
        outDb[p] = eq.magnitudeDbAt(sr, freq);
    }
}

namespace {
inline float catmullRomSample(float y0, float y1, float y2, float y3, float t) noexcept {
    const float t2 = t * t;
    const float t3 = t2 * t;
    return 0.5f * (
        (2.0f * y1) +
        (-y0 + y2) * t +
        (2.0f * y0 - 5.0f * y1 + 4.0f * y2 - y3) * t2 +
        (-y0 + 3.0f * y1 - 3.0f * y2 + y3) * t3
    );
}
} // namespace

void furina_dsp_wsola_stretch_pitch(
    const float* inLR,
    int32_t inFrames,
    float* outLR,
    int32_t maxOutFrames,
    int32_t* outFrames,
    float speedRatio,
    float pitchSemitones,
    int32_t sampleRate
) {
    if (outFrames) *outFrames = 0;
    if (!inLR || inFrames <= 0 || !outLR || maxOutFrames <= 0) return;

    const float safeSpeed = std::clamp(speedRatio, 0.25f, 4.0f);
    const float safePitch = std::clamp(pitchSemitones, -24.0f, 24.0f);
    const double pitchFactor = std::pow(2.0, static_cast<double>(safePitch) / 12.0);
    const int32_t sr = std::max(sampleRate, 8000);

    if (std::fabs(safeSpeed - 1.0f) < 1e-4f && std::fabs(safePitch) < 1e-3f) {
        const int32_t copyFrames = std::min(inFrames, maxOutFrames);
        std::memcpy(outLR, inLR, static_cast<size_t>(copyFrames) * 2 * sizeof(float));
        if (outFrames) *outFrames = copyFrames;
        return;
    }

    const double stretchDurationFactor = pitchFactor / static_cast<double>(safeSpeed);
    std::vector<float> stretchedBuf;
    const float* resampleSrc = inLR;
    int32_t resampleSrcFrames = inFrames;

    if (std::fabs(stretchDurationFactor - 1.0) >= 1e-4 && inFrames >= 128) {
        const int32_t targetStretchFrames = std::max<int32_t>(
            1, static_cast<int32_t>(std::llround(static_cast<double>(inFrames) * stretchDurationFactor))
        );
        int32_t winFrames = std::clamp(static_cast<int32_t>(0.040 * sr), 256, 4096);
        winFrames = std::min(winFrames, inFrames);
        winFrames &= ~1;
        if (winFrames < 64) winFrames = std::min(inFrames & ~1, 64);

        const int32_t hopS = std::max<int32_t>(16, winFrames / 2);
        const double hopA = static_cast<double>(hopS) / stretchDurationFactor;
        const int32_t tolerance = std::max<int32_t>(16, winFrames / 4);

        constexpr double kTwoPi = 6.28318530717958647692;
        std::vector<float> hann(static_cast<size_t>(winFrames));
        for (int32_t n = 0; n < winFrames; ++n) {
            hann[static_cast<size_t>(n)] = static_cast<float>(0.5 * (1.0 - std::cos(kTwoPi * static_cast<double>(n) / static_cast<double>(winFrames))));
        }

        // Precompute mono signal for fast cross-correlation alignment
        std::vector<float> mono(static_cast<size_t>(inFrames));
        for (int32_t i = 0; i < inFrames; ++i) {
            mono[static_cast<size_t>(i)] = 0.5f * (inLR[i * 2] + inLR[i * 2 + 1]);
        }

        stretchedBuf.assign(static_cast<size_t>(targetStretchFrames + winFrames) * 2, 0.0f);
        std::vector<float> weightSum(static_cast<size_t>(targetStretchFrames + winFrames), 0.0f);

        // First grain at 0
        for (int32_t n = 0; n < winFrames && n < inFrames; ++n) {
            const float w = hann[static_cast<size_t>(n)];
            stretchedBuf[static_cast<size_t>(n) * 2] += inLR[static_cast<size_t>(n) * 2] * w;
            stretchedBuf[static_cast<size_t>(n) * 2 + 1] += inLR[static_cast<size_t>(n) * 2 + 1] * w;
            weightSum[static_cast<size_t>(n)] += w;
        }

        int32_t naturalNext = std::min(hopS, std::max<int32_t>(0, inFrames - winFrames));
        int32_t outPos = hopS;
        int32_t grainIdx = 1;

        while (outPos < targetStretchFrames) {
            const int32_t maxValidStart = std::max<int32_t>(0, inFrames - winFrames);
            const int32_t nomPos = std::clamp(static_cast<int32_t>(std::llround(static_cast<double>(grainIdx) * hopA)), 0, maxValidStart);
            const int32_t searchLo = std::max<int32_t>(0, nomPos - tolerance);
            const int32_t searchHi = std::min<int32_t>(maxValidStart, nomPos + tolerance);

            const int32_t corrLen = std::min<int32_t>(hopS, inFrames - naturalNext);
            int32_t bestPos = nomPos;

            if (corrLen >= 16 && searchHi > searchLo) {
                double refEnergy = 1e-12;
                for (int32_t n = 0; n < corrLen; n += 2) {
                    const float rv = mono[static_cast<size_t>(naturalNext + n)];
                    refEnergy += static_cast<double>(rv * rv);
                }

                auto scoreAt = [&](int32_t cand, int32_t step) -> double {
                    double dot = 0.0;
                    double candEnergy = 1e-12;
                    for (int32_t n = 0; n < corrLen; n += step) {
                        const float rv = mono[static_cast<size_t>(naturalNext + n)];
                        const float cv = mono[static_cast<size_t>(cand + n)];
                        dot += static_cast<double>(rv * cv);
                        candEnergy += static_cast<double>(cv * cv);
                    }
                    return dot / std::sqrt(refEnergy * candEnergy);
                };

                double bestScore = -1e9;
                for (int32_t cand = searchLo; cand <= searchHi; cand += 4) {
                    const double s = scoreAt(cand, 2);
                    if (s > bestScore) {
                        bestScore = s;
                        bestPos = cand;
                    }
                }
                const int32_t fineLo = std::max(searchLo, bestPos - 4);
                const int32_t fineHi = std::min(searchHi, bestPos + 4);
                for (int32_t cand = fineLo; cand <= fineHi; ++cand) {
                    const double s = scoreAt(cand, 1);
                    if (s > bestScore) {
                        bestScore = s;
                        bestPos = cand;
                    }
                }
            }

            const int32_t availGrain = std::min(winFrames, inFrames - bestPos);
            for (int32_t n = 0; n < availGrain; ++n) {
                const float w = hann[static_cast<size_t>(n)];
                const size_t dstIdx = static_cast<size_t>(outPos + n);
                const size_t srcIdx = static_cast<size_t>(bestPos + n);
                stretchedBuf[dstIdx * 2] += inLR[srcIdx * 2] * w;
                stretchedBuf[dstIdx * 2 + 1] += inLR[srcIdx * 2 + 1] * w;
                weightSum[dstIdx] += w;
            }

            naturalNext = std::min(bestPos + hopS, maxValidStart);
            outPos += hopS;
            ++grainIdx;
        }

        for (int32_t f = 0; f < targetStretchFrames; ++f) {
            const float w = weightSum[static_cast<size_t>(f)];
            if (w > 1e-4f) {
                const float invW = 1.0f / w;
                stretchedBuf[static_cast<size_t>(f) * 2] *= invW;
                stretchedBuf[static_cast<size_t>(f) * 2 + 1] *= invW;
            }
        }
        stretchedBuf.resize(static_cast<size_t>(targetStretchFrames) * 2);
        resampleSrc = stretchedBuf.data();
        resampleSrcFrames = targetStretchFrames;
    }

    if (std::fabs(pitchFactor - 1.0) < 1e-4) {
        const int32_t copyFrames = std::min(resampleSrcFrames, maxOutFrames);
        std::memcpy(outLR, resampleSrc, static_cast<size_t>(copyFrames) * 2 * sizeof(float));
        if (outFrames) *outFrames = copyFrames;
        return;
    }

    // Step 2: 4-point Catmull-Rom cubic interpolation for pitch shift
    const int32_t targetOutFrames = std::clamp<int32_t>(
        static_cast<int32_t>(std::llround(static_cast<double>(resampleSrcFrames) / pitchFactor)),
        0, maxOutFrames
    );
    for (int32_t i = 0; i < targetOutFrames; ++i) {
        const double srcPos = static_cast<double>(i) * pitchFactor;
        const int32_t idx1 = std::clamp<int32_t>(static_cast<int32_t>(std::floor(srcPos)), 0, resampleSrcFrames - 1);
        const float frac = static_cast<float>(srcPos - std::floor(srcPos));
        const int32_t idx0 = std::max<int32_t>(0, idx1 - 1);
        const int32_t idx2 = std::min<int32_t>(resampleSrcFrames - 1, idx1 + 1);
        const int32_t idx3 = std::min<int32_t>(resampleSrcFrames - 1, idx1 + 2);

        outLR[i * 2] = catmullRomSample(
            resampleSrc[idx0 * 2], resampleSrc[idx1 * 2],
            resampleSrc[idx2 * 2], resampleSrc[idx3 * 2], frac
        );
        outLR[i * 2 + 1] = catmullRomSample(
            resampleSrc[idx0 * 2 + 1], resampleSrc[idx1 * 2 + 1],
            resampleSrc[idx2 * 2 + 1], resampleSrc[idx3 * 2 + 1], frac
        );
    }
    if (outFrames) *outFrames = targetOutFrames;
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
