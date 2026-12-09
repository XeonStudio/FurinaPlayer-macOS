#include "OpraCatalog.hpp"
#include <cstring>

namespace furina {

namespace {
FurinaOpraProfile makeProfile(const char* vendor, const char* model, const char* source, float preampDb, std::initializer_list<float> bands) {
    FurinaOpraProfile p{};
    std::strncpy(p.vendor, vendor, sizeof(p.vendor) - 1);
    std::strncpy(p.model, model, sizeof(p.model) - 1);
    std::strncpy(p.source, source, sizeof(p.source) - 1);
    p.preampDb = preampDb;
    size_t i = 0;
    for (float v : bands) {
        if (i < 10) p.bands[i++] = v;
    }
    return p;
}
} // namespace

const std::vector<FurinaOpraProfile>& getBuiltinOpraProfiles() {
    static const std::vector<FurinaOpraProfile> catalog = {
        makeProfile("Sennheiser", "HD 600", "Oratory1990 Harman", -4.5f, {4.2f, 3.1f, 0.8f, -1.2f, -0.5f, 0.4f, -0.6f, -1.8f, 1.5f, 0.8f}),
        makeProfile("Sennheiser", "HD 650 / HD 6XX", "Oratory1990 Harman", -5.2f, {4.8f, 3.6f, 0.6f, -1.8f, -0.4f, 0.8f, 1.1f, 1.9f, 1.2f, 2.1f}),
        makeProfile("Sennheiser", "HD 800S", "Oratory1990 Harman", -6.0f, {5.4f, 3.8f, 0.9f, -0.6f, 0.2f, 1.3f, 2.0f, -4.6f, -1.4f, 0.5f}),
        makeProfile("Apple", "AirPods Max (USB-C / Lightning)", "Crinacle IEF", -3.8f, {1.5f, 0.8f, -1.4f, -2.1f, 0.3f, 1.8f, 2.6f, 1.2f, -1.1f, 2.2f}),
        makeProfile("Apple", "AirPods Pro 2", "Oratory1990 Harman", -2.5f, {1.2f, 0.4f, -0.8f, -0.6f, 0.2f, 0.9f, 1.4f, -0.8f, 1.1f, 1.8f}),
        makeProfile("Sony", "MDR-7506", "Oratory1990 Harman", -4.8f, {2.8f, 1.9f, 0.5f, -1.5f, -0.8f, 0.6f, -1.4f, -3.5f, -2.2f, 1.5f}),
        makeProfile("Sony", "WH-1000XM5 (ANC On)", "Oratory1990 Harman", -5.0f, {-3.4f, -4.2f, -3.1f, -0.8f, 1.4f, 2.2f, 3.1f, 1.6f, 0.5f, 2.4f}),
        makeProfile("Beyerdynamic", "DT 770 Pro (80 Ohm)", "Oratory1990 Harman", -5.8f, {1.8f, 0.6f, -1.8f, 1.5f, 1.2f, 0.4f, 1.9f, -4.8f, -3.5f, 0.8f}),
        makeProfile("Beyerdynamic", "DT 990 Pro (250 Ohm)", "Oratory1990 Harman", -6.2f, {4.5f, 3.2f, -0.9f, -2.1f, 0.5f, 1.2f, 1.6f, -5.8f, -4.1f, 0.4f}),
        makeProfile("Audio-Technica", "ATH-M50x", "Oratory1990 Harman", -4.2f, {-1.8f, -2.4f, -1.2f, 0.9f, 1.6f, 0.8f, -1.1f, -2.6f, 1.2f, 1.9f}),
        makeProfile("HiFiMAN", "Sundara (2020)", "Oratory1990 Harman", -5.5f, {5.2f, 3.9f, 1.1f, -0.4f, 0.2f, 0.7f, 2.4f, -1.9f, -1.2f, 0.6f}),
        makeProfile("HiFiMAN", "Ananda Stealth", "Oratory1990 Harman", -4.8f, {4.1f, 3.0f, 0.7f, -0.6f, 0.4f, 1.2f, 2.8f, -1.4f, -0.9f, 1.1f}),
        makeProfile("Moondrop", "Blessing 3", "Crinacle Harman", -3.2f, {2.4f, 1.6f, 0.3f, -0.5f, 0.1f, -0.4f, -1.2f, -0.8f, 0.6f, 1.4f}),
        makeProfile("Moondrop", "Aria (2021)", "Crinacle IEF", -2.8f, {-0.8f, -1.2f, -0.4f, 0.6f, 0.4f, -0.8f, 0.9f, -1.6f, 0.8f, 1.5f}),
        makeProfile("AKG", "K701 / K702", "Oratory1990 Harman", -6.1f, {5.6f, 4.2f, 1.4f, -0.8f, -0.6f, 0.4f, -2.8f, -1.5f, -0.9f, 0.7f}),
        makeProfile("AKG", "K371", "Oratory1990 Harman", -1.9f, {-0.6f, -0.8f, 0.2f, 0.4f, -0.3f, 0.5f, 1.1f, -0.9f, 0.4f, 0.8f}),
        makeProfile("Focal", "Clear MG", "Oratory1990 Harman", -4.4f, {3.8f, 2.6f, 0.5f, -1.1f, -0.4f, 0.9f, 2.2f, 1.4f, -1.8f, 1.6f}),
        makeProfile("Focal", "Bathys", "Crinacle Harman", -3.5f, {-2.2f, -2.8f, -1.4f, 0.6f, 0.8f, 1.2f, 1.6f, -1.2f, 0.9f, 1.4f}),
        makeProfile("Bose", "QuietComfort Ultra", "SoundGuys Harman", -4.6f, {-3.1f, -3.8f, -2.0f, 0.5f, 1.1f, 1.8f, 2.4f, 0.7f, -1.4f, 1.9f}),
        makeProfile("Shure", "SE215", "Oratory1990 Harman", -5.1f, {1.2f, -1.4f, -2.6f, -0.8f, 0.6f, 1.9f, 3.8f, 4.2f, 2.5f, 3.6f}),
        makeProfile("Shure", "SRH840", "Oratory1990 Harman", -3.9f, {2.1f, 0.8f, -1.5f, -1.2f, 0.5f, 1.1f, 1.8f, -2.4f, -1.8f, 1.2f}),
        makeProfile("Grado", "SR80x", "Oratory1990 Harman", -6.4f, {5.8f, 4.2f, 1.2f, -1.4f, -0.8f, -2.6f, -4.8f, -3.2f, 1.1f, 2.0f}),
        makeProfile("Sennheiser", "HD 560S", "Oratory1990 Harman", -4.1f, {3.6f, 2.4f, 0.4f, -0.8f, -0.2f, -0.5f, -1.4f, -2.8f, -0.6f, 0.9f}),
        makeProfile("Sennheiser", "IE 600", "Crinacle Harman", -3.4f, {-0.8f, -1.2f, 0.4f, 0.8f, 0.2f, 0.6f, -1.8f, -3.2f, -1.5f, 0.4f}),
        makeProfile("Sennheiser", "IE 900", "Crinacle IEF", -4.6f, {0.4f, -0.9f, -1.4f, 0.8f, 1.9f, 2.4f, -0.8f, -4.1f, -2.0f, 0.6f}),
        makeProfile("Sony", "IER-Z1R", "Crinacle IEF", -4.2f, {-0.6f, -1.5f, -0.8f, 1.1f, 2.2f, 1.6f, 0.9f, -3.4f, -1.8f, 1.2f}),
        makeProfile("Sony", "IER-M9", "Crinacle Harman", -3.1f, {1.4f, 0.6f, -0.8f, -0.4f, 0.4f, 1.5f, 2.1f, 0.8f, 1.4f, 2.2f}),
        makeProfile("Sony", "WH-1000XM4 (ANC On)", "Oratory1990 Harman", -5.4f, {-4.2f, -4.8f, -3.6f, -1.2f, 1.1f, 2.4f, 3.2f, 1.8f, 0.9f, 2.1f}),
        makeProfile("Beyerdynamic", "DT 1990 Pro (Balanced Pads)", "Oratory1990 Harman", -6.5f, {3.8f, 1.6f, -1.2f, -0.9f, 0.4f, 1.1f, 1.8f, -6.2f, -2.4f, 0.5f}),
        makeProfile("Beyerdynamic", "DT 880 (250 Ohm)", "Oratory1990 Harman", -5.2f, {4.4f, 2.9f, 0.6f, -0.9f, -0.3f, 0.8f, 1.2f, -4.4f, -1.9f, 0.7f}),
        makeProfile("Audeze", "LCD-X (2021 Revision)", "Oratory1990 Harman", -5.8f, {3.9f, 2.5f, 0.8f, -0.4f, -1.1f, 2.8f, 4.6f, 2.1f, 0.6f, 1.5f}),
        makeProfile("Audeze", "MM-500", "Oratory1990 Harman", -3.9f, {3.2f, 2.1f, 0.4f, -0.6f, -0.5f, -0.9f, 1.8f, 0.4f, 1.1f, 1.6f}),
        makeProfile("HiFiMAN", "Arya Organic", "Oratory1990 Harman", -4.7f, {3.5f, 2.2f, 0.6f, -0.5f, 0.2f, 1.6f, 2.5f, -2.6f, -1.5f, 0.4f}),
        makeProfile("HiFiMAN", "Edition XS", "Oratory1990 Harman", -5.1f, {4.6f, 3.1f, 0.9f, -0.6f, 0.3f, 1.4f, 2.2f, -2.1f, -1.1f, 0.8f}),
        makeProfile("Focal", "Utopia (2022)", "Oratory1990 Harman", -4.3f, {3.4f, 2.1f, 0.4f, -0.9f, -0.5f, 1.1f, 1.6f, -2.2f, 0.4f, 1.2f}),
        makeProfile("Meze", "109 Pro", "Oratory1990 Harman", -4.9f, {2.8f, 1.4f, -1.2f, -1.4f, 0.2f, 1.2f, 1.9f, -3.6f, -1.8f, 0.5f}),
        makeProfile("Meze", "99 Classics", "Oratory1990 Harman", -5.5f, {-3.2f, -4.4f, -3.5f, -1.1f, 0.8f, 2.1f, 2.8f, 1.4f, 0.9f, 1.8f}),
        makeProfile("Moondrop", "Variations", "Crinacle IEF", -2.2f, {-1.2f, -0.4f, 1.8f, 1.4f, 0.2f, -0.6f, -1.1f, -0.5f, 0.8f, 1.4f}),
        makeProfile("Moondrop", "Kato", "Crinacle Harman", -2.6f, {0.8f, 0.4f, -0.5f, -0.4f, 0.3f, -0.5f, 0.6f, -1.2f, 0.5f, 1.1f}),
        makeProfile("Truthear", "HEXA", "Crinacle IEF", -2.9f, {2.1f, 1.2f, -0.4f, -0.6f, 0.2f, -0.4f, 0.5f, -1.1f, -0.8f, 1.3f}),
        makeProfile("Truthear", "ZERO:RED", "Crinacle Harman", -1.8f, {0.6f, 0.3f, -0.2f, 0.4f, 0.2f, -0.3f, -0.6f, 0.4f, 0.9f, 1.2f}),
        makeProfile("7Hz", "Timeless", "Crinacle IEF", -3.3f, {0.9f, -0.6f, -1.1f, 0.4f, 0.6f, 0.9f, -1.4f, -2.8f, -1.2f, 0.7f}),
        makeProfile("Etymotic", "ER2XR", "Oratory1990 Harman", -3.7f, {1.8f, 1.1f, -0.4f, -0.8f, -1.2f, -2.1f, -1.4f, 0.8f, 2.2f, 3.1f}),
        makeProfile("Audio-Technica", "ATH-R70x", "Oratory1990 Harman", -4.4f, {4.5f, 2.8f, -0.6f, -1.8f, -0.4f, 0.9f, 1.6f, -1.1f, 0.7f, 1.4f}),
        makeProfile("Koss", "Porta Pro", "Oratory1990 Harman", -5.6f, {3.8f, 0.9f, -2.4f, -2.8f, -0.4f, 1.8f, 3.2f, 2.1f, 1.4f, 2.6f}),
        makeProfile("Philips", "SHP9500", "Oratory1990 Harman", -5.9f, {5.5f, 3.8f, 0.8f, -0.9f, -0.4f, 0.6f, 1.1f, -3.4f, -1.2f, 0.9f}),
        makeProfile("Bowers & Wilkins", "Px7 S2e", "SoundGuys Harman", -4.8f, {-2.6f, -3.4f, -1.8f, 0.4f, 1.2f, 2.1f, 2.6f, 1.1f, -0.8f, 1.7f}),
        makeProfile("Apple", "AirPods (3rd Gen / 4)", "AutoEq", -4.2f, {3.4f, 1.8f, -0.6f, -1.9f, -1.2f, 0.4f, 1.9f, 1.4f, 0.8f, 2.2f}),
        makeProfile("Neumann", "NDH 30", "Oratory1990 Harman", -3.0f, {2.2f, 1.4f, 0.2f, -0.5f, 0.1f, 0.4f, -0.8f, -1.4f, 0.6f, 1.1f})
    };
    return catalog;
}

} // namespace furina
