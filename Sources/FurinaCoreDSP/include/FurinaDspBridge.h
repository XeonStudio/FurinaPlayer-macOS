#ifndef FURINA_DSP_BRIDGE_H
#define FURINA_DSP_BRIDGE_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct FurinaDspEngine FurinaDspEngine;

typedef struct FurinaParametricBand {
    bool enabled;
    int32_t filterType; // 0=Peak, 1=LowShelf, 2=HighShelf, 3=LowPass, 4=HighPass, 5=Notch
    float freqHz;
    float gainDb;
    float q;
    int32_t scope;      // 0=Stereo, 1=Left, 2=Right, 3=Mid, 4=Side
} FurinaParametricBand;

typedef struct FurinaNeoverbConfig {
    bool enabled;
    int32_t presetIndex;
    float blendX;
    float blendY;

    float reflectionsSpace;
    float reflectionsTimeMs;
    float reflectionsSize;
    float reflectionsDiffusion;
    float reflectionsAngle;
    float reflectionsLowpassHz;

    float plateSpace;
    int32_t plateType;
    float plateSize;
    float plateDiffusion;
    float plateAttackPct;
    float plateCrossoverHz;
    float plateHiLoBalance;
    float plateDampingHz;
    bool plateSyncEnabled;

    float hallSpace;
    int32_t hallType;
    float hallSize;
    float hallDiffusion;
    float hallAttackPct;
    float hallCrossoverHz;
    float hallHiLoBalance;
    float hallDampingHz;
    bool hallSyncEnabled;

    int32_t modMode;
    float modRateHz;
    float modDepthPct;
    float preDelayMs;
    float smoothPct;
    float dryWetPct;
    float levelDb;

    bool preEqEnabled;
    FurinaParametricBand preEqBands[3];
    bool reverbEqEnabled;
    FurinaParametricBand reverbEqBands[3];

    bool autoCutEnabled;
    bool unmaskEnabled;
    float unmaskAmountPct;
} FurinaNeoverbConfig;

typedef struct FurinaDspConfig {
    int32_t sampleRate;
    float masterGain;

    bool eqEnabled;
    float preampDb;
    float eqBands[10]; // 31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 Hz
    bool parametricEqAdvanced;
    int32_t parametricBandCount;
    FurinaParametricBand parametricBands[16];
    float eqTiltDb;          // -6 .. +6 dB
    float eqStrengthPercent; // 0 .. 200 %, default 100

    bool opraEnabled;
    float opraPreampDb;
    float opraBands[10];
    bool opraAdvanced;
    int32_t opraBandCount;
    FurinaParametricBand opraParametricBands[16];
    bool opraVoicingAdjusted; // false=Original Author Curve, true=Perceptual Voicing Adjustment

    bool headroomEnabled;
    float headroomDb;

    bool compressorEnabled;
    float compThresholdDb;
    float compRatio;
    float compAttackMs;
    float compReleaseMs;
    float compMakeupDb;

    bool stereoWidthEnabled;
    float stereoWidth; // 0.0 = mono, 1.0 = normal, 2.0 = wide

    bool crossfeedEnabled;
    float crossfeedLevel; // 0.0 .. 1.0
    float crossfeedCutoffHz;

    bool limiterEnabled;
    float limiterCeilingDb;

    float channelBalance; // -1.0 (Left) .. 0.0 (Center) .. +1.0 (Right)
    bool invertPhaseLeft;
    bool invertPhaseRight;

    bool deEsserEnabled;
    float deEsserFreqHz;
    float deEsserThresholdDb;
    float deEsserAmount; // 0.0 .. 1.0

    bool multibandEnabled;
    float multibandThresholdDb;
    float multibandRatio;
    float multibandLowGainDb;
    float multibandMidGainDb;
    float multibandHighGainDb;

    bool reverbEnabled;
    float reverbRoomSize; // 0.0 .. 1.0
    float reverbDamping;  // 0.0 .. 1.0
    float reverbMix;      // 0.0 .. 1.0

    // Dynamic chain order: 0=OPRA, 1=EQ, 2=DeEsser, 3=Multiband, 4=Compressor, 5=Reverb
    int32_t moduleOrder[6];

    // --- 1. SRC Oversampling (Real-time Polyphase Resampler) ---
    bool srcEnabled;
    int32_t srcTargetSampleRate;   // e.g. 0=auto, 44100, 48000, 88200, 96000, 176400, 192000, 352800, 384000
    int32_t srcMultiplier;         // 1, 2, 4, 8 (0 = use explicit srcTargetSampleRate)
    int32_t srcFilter1xIndex;      // Index into furina_src_profile_*
    int32_t srcFilterNxIndex;
    int32_t srcQuality;            // 0=Transparent, 1=Balanced, 2=LowLatency
    int32_t srcDitherMode;         // 0=Off, 1=TPDF, 2=HighPass, 3=NS5, 4=NS9
    bool srcAbCompareBypass;

    // --- 2. SDM 1-bit Modulation (ECHO SDM v5 / DSD / DoP) ---
    bool sdmEnabled;
    int32_t sdmTargetDsdRate;      // 64, 128, 256, 512
    int32_t sdmQualityProfile;     // 0=Safe(3), 1=HiFi(6), 2=Ref(7), 3=Insane(8), 4=Adaptive, 5=AdaptiveLight, 6=AdaptiveSuper, 7=RefEC
    int32_t sdmOrder;              // 3, 5, 6, 7, 8
    int32_t sdmExtraLoopMode;      // 0=Dither, 1=Extra(1-step), 2=Horizon(2-step), 3=Off
    int32_t sdmSoundProfile;       // 0=Linear, 1=Transient, 2=Smooth, 3=WarmVintage, 4=AnalogDirect, 5=HQBalanced...
    bool sdmDopPassthrough;
    bool sdmDsd512PreMod;
    bool sdmLiveAudition;          // Quantize live PCM through SDM 1-bit + analog LPF for audible preview

    // --- 3. Sound Effects (22 ECHO Presets) ---
    bool soundEffectEnabled;
    int32_t soundEffectPreset;     // 0=off, 1..22 ECHO presets
    float soundEffectMix;          // 0.0 .. 1.5

    // --- 4. Room Correction (8-Band Modes + Tilt + IR Convolution) ---
    bool roomCorrectionEnabled;
    float roomTrimDb;              // -24 .. +12 dB
    float roomLowTiltDb;           // -12 .. +12 dB
    float roomHighTiltDb;          // -12 .. +12 dB
    float roomModeFreqs[6];        // 30 .. 500 Hz
    float roomModeGainsDb[6];      // -18 .. +12 dB
    float roomModeQs[6];           // 0.5 .. 12.0
    bool roomIrEnabled;            // Use loaded WAV IR convolution if loaded

    // --- 5. Virtual Soundstage (ITD + Early Reflections + HRTF) ---
    bool virtualStageEnabled;
    float virtualStageStrength;    // 0.0 .. 1.0
    float virtualStageAzimuth;     // 15.0 .. 75.0 deg
    float virtualStageReflection;  // 0.0 .. 1.0
    bool virtualStageHrtf;

    // --- 6. Stereo Field & Channel Matrix ---
    bool stereoFieldEnabled;       // Extended M/S (replaces basic stereoWidth when enabled)
    float stereoCenterGainDb;      // -18 .. +12 dB
    float stereoSideGainDb;        // -18 .. +12 dB
    float stereoMonoBassHz;        // 0 .. 250 Hz (0 = off)
    bool channelMatrixEnabled;
    float matrixLL;
    float matrixRL;
    float matrixLR;
    float matrixRR;
    int32_t channelMonoMode;       // 0=Off, 1=MonoSum, 2=LeftOnly, 3=RightOnly
    bool swapLeftRight;

    int32_t upsampleFactor; // legacy kept in sync with srcMultiplier (1, 2, 4, 8)

    FurinaNeoverbConfig neoverb;
} FurinaDspConfig;

typedef struct FurinaInsightSnapshot {
    float peakLeftDb;
    float peakRightDb;
    float rmsLeftDb;
    float rmsRightDb;
    float truePeakDb;
    float stereoBalance;
    float momentaryLufs;
    float phaseCorrelation;
    bool dspActive;
    bool clippingRisk;
    bool limiterProtecting;
    bool roomIrLoaded;
    int32_t roomIrTaps;
    int32_t sdmStabilityRecoveries;
    float sdmPeakFeedbackState;
    float sdmRecommendedHeadroomDb;
    float spectrumBins[64];
    float scopeLeft[256];
    float scopeRight[256];
    float vectorPoints[128];       // 64 [L, R] pre-emphasized stereo vector pairs
} FurinaInsightSnapshot;

typedef struct FurinaInsightProFrame {
    float shortTermLufs;
    float integratedLufs;
    float momentaryLufs;
    float lraLu;
    float truePeakDb;
    float peakLeftDb;
    float peakRightDb;
    float rmsLeftDb;
    float rmsRightDb;
    float peakHoldLeftDb;
    float peakHoldRightDb;
    float phaseCorrelation;
    float stereoBalance;
    int32_t sampleRate;
    int32_t fftSize;       // 8192 (4096 or 8192 based on InsightProAnalyzer)
    int32_t specCols;      // 64
    int32_t specBins;      // 128
    int32_t historyCount;  // <= 240
    float spectrumBins[128];
    float spectrumPeakHold[128];
    float vectorPoints[1024];  // 512 [L, R] sample pairs
    float polarLevel[64];      // 64 angular radial RMS magnitudes for Polar Level mode
    float historyInt[240];
    float historyShort[240];
    float historyMom[240];
    float spectrogramRows[64 * 128]; // row 0 = oldest, row specCols-1 = newest, normalized 0..1 (-90..0 dB)
} FurinaInsightProFrame;

typedef struct FurinaSrcProfileInfo {
    char id[48];
    char name[64];
    char family[32];
    char description[160];
    int32_t referenceTaps;
    float attenuationDb;
    bool isMinimumPhase;
} FurinaSrcProfileInfo;

typedef struct FurinaSrcAnalysis {
    float magDb[128];              // 0 .. Nyquist normalized response (dB)
    float impulse[64];             // Normalized center/causal impulse preview
    float passbandRippleDb;
    float stopbandAttenuationDb;
    float groupDelayMs;
    int32_t analyzedTaps;
    bool isMinimumPhase;
} FurinaSrcAnalysis;

typedef struct FurinaSdmTelemetry {
    char profileId[64];
    char profileName[80];
    int32_t order;
    int32_t targetRate;            // 64/128/256/512
    float nativeSampleRateHz;
    float poleRadius;
    float peakGain;
    float recommendedHeadroomDb;
    float realtimeBudgetRatio;     // compared vs 0.80 threshold
    float feedbackCoeffs[8];
    float denomCoeffs[8];
    bool isExtended512FsBand;
    bool isAdaptiveTier;
    bool hasExtendedComp;
    float ntfCurveDb[96];          // 20 Hz .. fs/2 log-spaced NTF magnitude (dB)
} FurinaSdmTelemetry;

typedef struct FurinaOpraProfile {
    char vendor[64];
    char model[96];
    char source[48];
    float preampDb;
    float bands[10];
} FurinaOpraProfile;

FurinaDspEngine* furina_dsp_create(int32_t sampleRate);
void furina_dsp_destroy(FurinaDspEngine* engine);
void furina_dsp_set_sample_rate(FurinaDspEngine* engine, int32_t sampleRate);
void furina_dsp_default_config(FurinaDspConfig* config, int32_t sampleRate);
void furina_dsp_update_config(FurinaDspEngine* engine, const FurinaDspConfig* config);
void furina_dsp_process_interleaved(FurinaDspEngine* engine, float* interleavedLR, int32_t frameCount);
void furina_dsp_process_buffer(FurinaDspEngine* engine, float* interleavedLR, int32_t frameCount);
void furina_dsp_reset(FurinaDspEngine* engine);
void furina_dsp_get_insight_snapshot(FurinaDspEngine* engine, FurinaInsightSnapshot* outSnapshot);
void furina_dsp_get_insight_pro_frame(FurinaDspEngine* engine, FurinaInsightProFrame* outFrame);
void furina_dsp_reset_insight_pro(FurinaDspEngine* engine);
void furina_dsp_push_insight_samples(FurinaDspEngine* engine, const float* interleavedLR, int32_t frameCount);
void furina_dsp_eval_eq_curve(const FurinaDspConfig* config, float* outDb, int32_t pointCount);
void furina_dsp_eval_opra_curve(const FurinaDspConfig* config, float* outAdjustedDb, float* outOriginalDb, int32_t pointCount);
void furina_dsp_eval_room_curve(const FurinaDspConfig* config, float* outDb, int32_t pointCount);
void furina_dsp_eval_neoverb_eq_curve(const FurinaDspConfig* config, bool isReverbEq, int32_t sampleRate, float* outDb, int32_t pointCount);
void furina_dsp_wsola_stretch_pitch(
    const float* inLR,
    int32_t inFrames,
    float* outLR,
    int32_t maxOutFrames,
    int32_t* outFrames,
    float speedRatio,
    float pitchSemitones,
    int32_t sampleRate
);

bool furina_dsp_load_room_ir(FurinaDspEngine* engine, const float* leftTaps, const float* rightTaps, int32_t tapCount, int32_t irSampleRate);
void furina_dsp_clear_room_ir(FurinaDspEngine* engine);
bool furina_dsp_parse_apo_eq(const char* apoText, float* outPreampDb, float outBands10[10]);

// --- SRC Resampler Catalog, Analysis & Stateful Resampler ---
int32_t furina_src_profile_count(void);
bool furina_src_profile_get(int32_t index, FurinaSrcProfileInfo* outInfo);
void furina_src_eval_analysis(int32_t profileIndex, int32_t quality, int32_t sourceRate, FurinaSrcAnalysis* outAnalysis);

typedef struct FurinaSrcResampler FurinaSrcResampler;
FurinaSrcResampler* furina_src_create(int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode);
void furina_src_destroy(FurinaSrcResampler* resampler);
void furina_src_configure(FurinaSrcResampler* resampler, int32_t sourceRate, int32_t targetRate, int32_t filter1xIdx, int32_t filterNxIdx, int32_t quality, int32_t ditherMode, bool abCompareBypass);
void furina_src_reset(FurinaSrcResampler* resampler);
// Processes inputFrames from interleaved input; returns outputFrames produced (up to maxOutputFrames).
int32_t furina_src_process_interleaved(FurinaSrcResampler* resampler, const float* inputLR, int32_t inputFrames, float* outputLR, int32_t maxOutputFrames);

// --- SDM Modulator Telemetry & Offline DSF/DoP Modulation ---
void furina_sdm_eval_telemetry(const FurinaDspConfig* config, FurinaSdmTelemetry* outTelemetry);
// Modulates stereo float PCM (sampled at baseSampleRate) with internal oversampling up to targetDsdRate into packed DSF block bytes (LSB-first 8-bit blocks? Or MSB-first packed DSD stream).
// Writes interleaved 32-bit DoP frames (2 words per stereo frame; count = outFrameCount).
int32_t furina_sdm_encode_pcm_to_dsd_bytes(
    const FurinaDspConfig* config,
    const float* inputLR,
    int32_t inputFrames,
    int32_t sourceSampleRate,
    uint8_t* outLeftDsdBytes,
    uint8_t* outRightDsdBytes,
    int32_t maxBytesPerChannel,
    int32_t* outTotalDsdBitsPerChannel
);

int32_t furina_opra_count(void);
bool furina_opra_get(int32_t index, FurinaOpraProfile* outProfile);
int32_t furina_opra_search(const char* query, int32_t* outIndices, int32_t maxResults);

#ifdef __cplusplus
}
#endif

#endif // FURINA_DSP_BRIDGE_H
