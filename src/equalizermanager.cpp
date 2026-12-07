#include "equalizermanager.h"
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSettings>
#include <QTextStream>
#include <cmath>
#include <algorithm>

EqualizerManager::EqualizerManager(QObject *parent)
    : QObject(parent)
{
    // 10 стандартных октавных полос ISO (аналогично Poweramp / классическому графическому EQ)
    m_bandList = {
        { QStringLiteral("31"),    QStringLiteral("Саб"),     0.0 },
        { QStringLiteral("62"),    QStringLiteral("Бас"),     0.0 },
        { QStringLiteral("125"),   QStringLiteral("Мид-бас"), 0.0 },
        { QStringLiteral("250"),   QStringLiteral("Тепло"),   0.0 },
        { QStringLiteral("500"),   QStringLiteral("Тело"),    0.0 },
        { QStringLiteral("1k"),    QStringLiteral("Вокал"),   0.0 },
        { QStringLiteral("2k"),    QStringLiteral("Чётк."),   0.0 },
        { QStringLiteral("4k"),    QStringLiteral("Присут."), 0.0 },
        { QStringLiteral("8k"),    QStringLiteral("Ярк."),    0.0 },
        { QStringLiteral("16k"),   QStringLiteral("Воздух"),  0.0 }
    };

    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(250);
    connect(&m_saveTimer, &QTimer::timeout, this, &EqualizerManager::saveSettings);

    loadSettings();
}

EqualizerManager::~EqualizerManager()
{
    if (m_saveTimer.isActive()) {
        m_saveTimer.stop();
        saveSettings();
    }
}

QList<double> EqualizerManager::presetGainsForName(const QString &presetName)
{
    if (presetName == QStringLiteral("Рок (Rock)")) {
        return { 4.5, 3.5, 2.0, 0.5, -1.5, -1.0, 1.5, 3.0, 4.0, 4.5 };
    }
    if (presetName == QStringLiteral("Поп (Pop)")) {
        return { -1.5, 0.0, 2.5, 4.0, 3.5, 1.5, -0.5, -1.0, 1.0, 2.0 };
    }
    if (presetName == QStringLiteral("Джаз (Jazz)")) {
        return { 3.0, 2.5, 1.0, 1.5, -1.5, -1.0, 1.0, 2.0, 3.0, 2.5 };
    }
    if (presetName == QStringLiteral("Классика (Classical)")) {
        return { 3.5, 3.0, 2.0, 1.0, -1.0, -0.5, 1.5, 2.5, 3.5, 3.0 };
    }
    if (presetName == QStringLiteral("Усиление басов (Bass Boost)")) {
        return { 6.5, 5.5, 4.0, 2.0, 0.5, 0.0, 0.0, 0.0, 0.0, 0.0 };
    }
    if (presetName == QStringLiteral("Вокал (Vocal)")) {
        return { -2.5, -1.5, 0.0, 2.0, 4.5, 5.0, 3.5, 2.0, 0.0, -1.0 };
    }
    if (presetName == QStringLiteral("Электронная (Electronic)")) {
        return { 5.5, 4.5, 2.5, 0.0, -1.5, 0.0, 1.5, 3.5, 4.5, 5.0 };
    }
    // Профили под акустику Bowers & Wilkins Px7 S2e (компенсация мид-баса 62-250 Гц и раскрытие середины/воздуха)
    if (presetName == QStringLiteral("B&W Px7 S2e (Нейтральный / Harman)")) {
        return { 1.5, -2.0, -3.5, -2.5, 0.5, 1.5, 2.0, 2.5, -1.0, 1.5 };
    }
    if (presetName == QStringLiteral("B&W Px7 S2e (Чистый бас / Punch)")) {
        return { 3.5, 1.0, -2.5, -2.0, 0.0, 1.0, 1.5, 2.0, 0.0, 1.5 };
    }
    if (presetName == QStringLiteral("B&W Px7 S2e (Вокал и детали)")) {
        return { 0.5, -1.5, -3.0, -2.0, 1.0, 2.5, 3.0, 2.5, 0.0, 1.5 };
    }
    if (presetName == QStringLiteral("B&W Px7 S2e (Тёплый / Вечерний)")) {
        return { 2.0, 0.5, -1.5, 0.0, 0.5, 1.0, 0.5, -1.0, -2.5, -1.0 };
    }
    return {};
}

bool EqualizerManager::isEnabled() const
{
    return m_enabled;
}

void EqualizerManager::setEnabled(bool enabled)
{
    if (m_enabled != enabled) {
        m_enabled = enabled;
        scheduleSaveSettings();
        emit enabledChanged();
        emit preampFactorChanged(effectivePreampFactor());
        emitEqChanged();
    }
}

QString EqualizerManager::currentPreset() const
{
    return m_currentPreset;
}

QStringList EqualizerManager::presets() const
{
    QStringList list = {
        QStringLiteral("Обычный (Flat)"),
        QStringLiteral("Рок (Rock)"),
        QStringLiteral("Поп (Pop)"),
        QStringLiteral("Джаз (Jazz)"),
        QStringLiteral("Классика (Classical)"),
        QStringLiteral("Усиление басов (Bass Boost)"),
        QStringLiteral("Вокал (Vocal)"),
        QStringLiteral("Электронная (Electronic)"),
        QStringLiteral("B&W Px7 S2e (Нейтральный / Harman)"),
        QStringLiteral("B&W Px7 S2e (Чистый бас / Punch)"),
        QStringLiteral("B&W Px7 S2e (Вокал и детали)"),
        QStringLiteral("B&W Px7 S2e (Тёплый / Вечерний)")
    };
    for (auto it = m_customPresets.constBegin(); it != m_customPresets.constEnd(); ++it) {
        if (!list.contains(it.key())) {
            list.append(it.key());
        }
    }
    return list;
}

bool EqualizerManager::isCustomPreset(const QString &name) const
{
    return m_customPresets.contains(name.trimmed());
}

bool EqualizerManager::saveCustomPreset(const QString &name)
{
    const QString clean = name.trimmed();
    if (clean.isEmpty() || clean == QStringLiteral("Пользовательский")) {
        return false;
    }

    QList<double> gains;
    gains.reserve(m_bandList.size());
    for (const auto &b : m_bandList) {
        gains.append(b.gain);
    }

    m_customPresets.insert(clean, gains);
    m_currentPreset = clean;

    QSettings settings;
    settings.beginGroup(QStringLiteral("EqualizerCustomPresets"));
    QVariantList varList;
    for (double g : gains) {
        varList.append(g);
    }
    settings.setValue(clean, varList);
    settings.endGroup();

    scheduleSaveSettings();
    emit presetsChanged();
    emit presetChanged();
    return true;
}

bool EqualizerManager::deleteCustomPreset(const QString &name)
{
    const QString clean = name.trimmed();
    if (!m_customPresets.contains(clean)) {
        return false;
    }

    m_customPresets.remove(clean);
    QSettings settings;
    settings.beginGroup(QStringLiteral("EqualizerCustomPresets"));
    settings.remove(clean);
    settings.endGroup();

    if (m_currentPreset == clean) {
        m_currentPreset = QStringLiteral("Пользовательский");
        emit presetChanged();
    }
    scheduleSaveSettings();
    emit presetsChanged();
    return true;
}

void EqualizerManager::setPreset(const QString &presetName)
{
    m_currentPreset = presetName;

    if (presetName == QStringLiteral("Обычный (Flat)")) {
        for (auto &b : m_bandList) {
            b.gain = 0.0;
        }
        scheduleSaveSettings();
        emit presetChanged();
        emit bandGainsChanged();
        emitEqChanged();
        return;
    }

    const QList<double> gains = m_customPresets.contains(presetName)
        ? m_customPresets.value(presetName)
        : presetGainsForName(presetName);
    for (int i = 0; i < m_bandList.size() && i < gains.size(); ++i) {
        m_bandList[i].gain = gains[i];
    }

    scheduleSaveSettings();
    emit presetChanged();
    emit bandGainsChanged();
    emitEqChanged();
}

double EqualizerManager::preamp() const
{
    return m_preamp;
}

void EqualizerManager::setPreamp(double db)
{
    db = std::clamp(db, -6.0, 6.0);
    if (std::abs(m_preamp - db) > 0.01) {
        m_preamp = db;
        scheduleSaveSettings();
        emit preampChanged();
        emit preampFactorChanged(effectivePreampFactor());
        emitEqChanged();
    }
}

double EqualizerManager::bass() const
{
    return m_bass;
}

void EqualizerManager::setBass(double db)
{
    db = std::clamp(db, -12.0, 12.0);
    if (std::abs(m_bass - db) > 0.01) {
        m_bass = db;
        scheduleSaveSettings();
        emit bassChanged();
        emitEqChanged();
    }
}

double EqualizerManager::treble() const
{
    return m_treble;
}

void EqualizerManager::setTreble(double db)
{
    db = std::clamp(db, -12.0, 12.0);
    if (std::abs(m_treble - db) > 0.01) {
        m_treble = db;
        scheduleSaveSettings();
        emit trebleChanged();
        emitEqChanged();
    }
}

double EqualizerManager::balance() const
{
    return m_balance;
}

void EqualizerManager::setBalance(double balance)
{
    balance = std::clamp(balance, -1.0, 1.0);
    if (std::abs(m_balance - balance) > 0.005) {
        m_balance = balance;
        scheduleSaveSettings();
        emit balanceChanged();
        emitEqChanged();
    }
}

QVariantList EqualizerManager::bands() const
{
    QVariantList list;
    for (const auto &b : m_bandList) {
        QVariantMap map;
        map[QStringLiteral("freq")] = b.freq;
        map[QStringLiteral("label")] = b.label;
        list.append(map);
    }
    return list;
}

QVariantList EqualizerManager::gainsList() const
{
    QVariantList list;
    for (const auto &b : m_bandList) {
        list.append(b.gain);
    }
    return list;
}

void EqualizerManager::setBandGain(int index, double gainDb)
{
    if (index >= 0 && index < m_bandList.size()) {
        gainDb = std::clamp(gainDb, -12.0, 12.0);
        if (std::abs(m_bandList[index].gain - gainDb) > 0.01) {
            m_bandList[index].gain = gainDb;
            const bool presetWasCustom = (m_currentPreset == QStringLiteral("Пользовательский"));
            if (!presetWasCustom) {
                m_currentPreset = QStringLiteral("Пользовательский");
                emit presetChanged();
            }
            scheduleSaveSettings();
            emit bandGainsChanged();
            emitEqChanged();
        }
    }
}

void EqualizerManager::resetToFlat()
{
    m_currentPreset = QStringLiteral("Обычный (Flat)");
    for (auto &b : m_bandList) {
        b.gain = 0.0;
    }
    m_preamp = 0.0;
    m_bass = 0.0;
    m_treble = 0.0;
    m_balance = 0.0;
    m_mono = false;
    scheduleSaveSettings();
    emit presetChanged();
    emit bandGainsChanged();
    emit preampChanged();
    emit bassChanged();
    emit trebleChanged();
    emit balanceChanged();
    emit monoChanged();
    emit preampFactorChanged(effectivePreampFactor());
    emitEqChanged();
}

bool EqualizerManager::isMono() const
{
    return m_mono;
}

void EqualizerManager::setMono(bool mono)
{
    if (m_mono != mono) {
        m_mono = mono;
        scheduleSaveSettings();
        emit monoChanged();
        emitEqChanged();
    }
}

double EqualizerManager::effectivePreampFactor() const
{
    if (!m_enabled) {
        return 1.0;
    }
    return std::pow(10.0, m_preamp / 20.0);
}

void EqualizerManager::emitEqChanged()
{
    emit eqChanged(m_enabled, m_preamp, gainsList(), m_bass, m_treble, m_balance, m_mono);
}

void EqualizerManager::scheduleSaveSettings()
{
    m_saveTimer.start();
}

void EqualizerManager::loadSettings()
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("Equalizer"));
    m_enabled = settings.value(QStringLiteral("enabled"), false).toBool();
    m_mono = settings.value(QStringLiteral("mono"), false).toBool();
    m_limiterEnabled = settings.value(QStringLiteral("limiterEnabled"), true).toBool();
    m_crossfeedEnabled = settings.value(QStringLiteral("crossfeedEnabled"), false).toBool();
    m_crossfeedLevel = std::clamp(settings.value(QStringLiteral("crossfeedLevel"), 0.35).toDouble(), 0.0, 1.0);
    m_loudnessEnabled = settings.value(QStringLiteral("loudnessEnabled"), false).toBool();
    m_nightModeEnabled = settings.value(QStringLiteral("nightModeEnabled"), false).toBool();
    m_warmthEnabled = settings.value(QStringLiteral("warmthEnabled"), false).toBool();
    m_warmthLevel = std::clamp(settings.value(QStringLiteral("warmthLevel"), 0.35).toDouble(), 0.0, 1.0);
    m_subHarmonicEnabled = settings.value(QStringLiteral("subHarmonicEnabled"), false).toBool();
    m_subHarmonicLevel = std::clamp(settings.value(QStringLiteral("subHarmonicLevel"), 0.35).toDouble(), 0.0, 1.0);
    m_autoEqName = settings.value(QStringLiteral("autoEqName")).toString();
    m_autoEqRaw = settings.value(QStringLiteral("autoEqRaw")).toString();
    m_autoEqBandCount = settings.value(QStringLiteral("autoEqBandCount"), 0).toInt();
    m_autoEqPreamp = settings.value(QStringLiteral("autoEqPreamp"), 0.0).toDouble();
    m_eqViewMode = std::clamp(settings.value(QStringLiteral("eqViewMode"), 0).toInt(), 0, 1);
    m_deviceProfilesEnabled = settings.value(QStringLiteral("deviceProfilesEnabled"), true).toBool();
    m_currentPreset = settings.value(QStringLiteral("preset"), QStringLiteral("Обычный (Flat)")).toString();
    m_preamp = std::clamp(settings.value(QStringLiteral("preamp"), 0.0).toDouble(), -6.0, 6.0);
    m_bass = std::clamp(settings.value(QStringLiteral("bass"), 0.0).toDouble(), -12.0, 12.0);
    m_treble = std::clamp(settings.value(QStringLiteral("treble"), 0.0).toDouble(), -12.0, 12.0);
    m_balance = std::clamp(settings.value(QStringLiteral("balance"), 0.0).toDouble(), -1.0, 1.0);

    const QVariantList savedGains = settings.value(QStringLiteral("gains")).toList();
    if (savedGains.size() == m_bandList.size()) {
        for (int i = 0; i < m_bandList.size(); ++i) {
            m_bandList[i].gain = std::clamp(savedGains[i].toDouble(), -12.0, 12.0);
        }
    } else if (savedGains.size() == 5) {
        const QList<double> presetGains = presetGainsForName(m_currentPreset);
        if (presetGains.size() == m_bandList.size()) {
            for (int i = 0; i < m_bandList.size(); ++i) {
                m_bandList[i].gain = presetGains[i];
            }
        } else {
            for (int i = 0; i < 5; ++i) {
                const double g = std::clamp(savedGains[i].toDouble(), -12.0, 12.0);
                m_bandList[i * 2].gain = g;
                m_bandList[i * 2 + 1].gain = g;
            }
        }
    }
    settings.endGroup();

    // Загрузка пользовательских пресетов
    m_customPresets.clear();
    settings.beginGroup(QStringLiteral("EqualizerCustomPresets"));
    const QStringList customKeys = settings.childKeys();
    for (const QString &key : customKeys) {
        const QVariantList vals = settings.value(key).toList();
        if (vals.size() == m_bandList.size()) {
            QList<double> gains;
            gains.reserve(m_bandList.size());
            for (const QVariant &v : vals) {
                gains.append(std::clamp(v.toDouble(), -12.0, 12.0));
            }
            m_customPresets.insert(key, gains);
        }
    }
    settings.endGroup();
}

void EqualizerManager::saveSettings()
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("Equalizer"));
    settings.setValue(QStringLiteral("enabled"), m_enabled);
    settings.setValue(QStringLiteral("mono"), m_mono);
    settings.setValue(QStringLiteral("limiterEnabled"), m_limiterEnabled);
    settings.setValue(QStringLiteral("crossfeedEnabled"), m_crossfeedEnabled);
    settings.setValue(QStringLiteral("crossfeedLevel"), m_crossfeedLevel);
    settings.setValue(QStringLiteral("loudnessEnabled"), m_loudnessEnabled);
    settings.setValue(QStringLiteral("nightModeEnabled"), m_nightModeEnabled);
    settings.setValue(QStringLiteral("warmthEnabled"), m_warmthEnabled);
    settings.setValue(QStringLiteral("warmthLevel"), m_warmthLevel);
    settings.setValue(QStringLiteral("subHarmonicEnabled"), m_subHarmonicEnabled);
    settings.setValue(QStringLiteral("subHarmonicLevel"), m_subHarmonicLevel);
    settings.setValue(QStringLiteral("autoEqName"), m_autoEqName);
    settings.setValue(QStringLiteral("autoEqRaw"), m_autoEqRaw);
    settings.setValue(QStringLiteral("autoEqBandCount"), m_autoEqBandCount);
    settings.setValue(QStringLiteral("autoEqPreamp"), m_autoEqPreamp);
    settings.setValue(QStringLiteral("eqViewMode"), m_eqViewMode);
    settings.setValue(QStringLiteral("deviceProfilesEnabled"), m_deviceProfilesEnabled);
    settings.setValue(QStringLiteral("preset"), m_currentPreset);
    settings.setValue(QStringLiteral("preamp"), m_preamp);
    settings.setValue(QStringLiteral("bass"), m_bass);
    settings.setValue(QStringLiteral("treble"), m_treble);
    settings.setValue(QStringLiteral("balance"), m_balance);

    QVariantList gains;
    for (const auto &b : m_bandList) {
        gains.append(b.gain);
    }
    settings.setValue(QStringLiteral("gains"), gains);
    settings.endGroup();

    if (m_deviceProfilesEnabled && !m_switchingDevice && !m_activeDeviceId.isEmpty()) {
        saveDeviceProfile(m_activeDeviceId);
    }
}

void EqualizerManager::setDeviceProfilesEnabled(bool enabled)
{
    if (m_deviceProfilesEnabled != enabled) {
        m_deviceProfilesEnabled = enabled;
        scheduleSaveSettings();
        emit deviceProfilesChanged();
        if (m_deviceProfilesEnabled && !m_activeDeviceId.isEmpty()) {
            saveDeviceProfile(m_activeDeviceId);
        }
    }
}

void EqualizerManager::saveDeviceProfile(const QString &deviceId)
{
    if (deviceId.isEmpty()) return;
    QSettings settings;
    settings.beginGroup(QStringLiteral("EqualizerDeviceProfiles/") + deviceId);
    settings.setValue(QStringLiteral("deviceName"), m_activeDeviceName);
    settings.setValue(QStringLiteral("enabled"), m_enabled);
    settings.setValue(QStringLiteral("preset"), m_currentPreset);
    settings.setValue(QStringLiteral("preamp"), m_preamp);
    settings.setValue(QStringLiteral("bass"), m_bass);
    settings.setValue(QStringLiteral("treble"), m_treble);
    settings.setValue(QStringLiteral("balance"), m_balance);
    settings.setValue(QStringLiteral("mono"), m_mono);
    settings.setValue(QStringLiteral("crossfeedEnabled"), m_crossfeedEnabled);
    settings.setValue(QStringLiteral("crossfeedLevel"), m_crossfeedLevel);
    settings.setValue(QStringLiteral("limiterEnabled"), m_limiterEnabled);
    settings.setValue(QStringLiteral("loudnessEnabled"), m_loudnessEnabled);
    settings.setValue(QStringLiteral("nightModeEnabled"), m_nightModeEnabled);
    settings.setValue(QStringLiteral("warmthEnabled"), m_warmthEnabled);
    settings.setValue(QStringLiteral("warmthLevel"), m_warmthLevel);
    settings.setValue(QStringLiteral("subHarmonicEnabled"), m_subHarmonicEnabled);
    settings.setValue(QStringLiteral("subHarmonicLevel"), m_subHarmonicLevel);
    settings.setValue(QStringLiteral("autoEqName"), m_autoEqName);
    settings.setValue(QStringLiteral("autoEqRaw"), m_autoEqRaw);
    settings.setValue(QStringLiteral("autoEqBandCount"), m_autoEqBandCount);
    settings.setValue(QStringLiteral("autoEqPreamp"), m_autoEqPreamp);
    settings.setValue(QStringLiteral("eqViewMode"), m_eqViewMode);
    QVariantList gains;
    for (const auto &b : m_bandList) gains.append(b.gain);
    settings.setValue(QStringLiteral("gains"), gains);
    settings.endGroup();
}

bool EqualizerManager::loadDeviceProfile(const QString &deviceId)
{
    if (deviceId.isEmpty()) return false;
    QSettings settings;
    const QString group = QStringLiteral("EqualizerDeviceProfiles/") + deviceId;
    if (!settings.childGroups().contains(QStringLiteral("EqualizerDeviceProfiles"))) {
        return false;
    }
    settings.beginGroup(group);
    if (!settings.contains(QStringLiteral("preset"))) {
        settings.endGroup();
        return false;
    }

    m_switchingDevice = true;
    m_enabled = settings.value(QStringLiteral("enabled"), false).toBool();
    m_currentPreset = settings.value(QStringLiteral("preset"), QStringLiteral("Обычный (Flat)")).toString();
    m_preamp = std::clamp(settings.value(QStringLiteral("preamp"), 0.0).toDouble(), -6.0, 6.0);
    m_bass = std::clamp(settings.value(QStringLiteral("bass"), 0.0).toDouble(), -12.0, 12.0);
    m_treble = std::clamp(settings.value(QStringLiteral("treble"), 0.0).toDouble(), -12.0, 12.0);
    m_balance = std::clamp(settings.value(QStringLiteral("balance"), 0.0).toDouble(), -1.0, 1.0);
    m_mono = settings.value(QStringLiteral("mono"), false).toBool();
    m_crossfeedEnabled = settings.value(QStringLiteral("crossfeedEnabled"), false).toBool();
    m_crossfeedLevel = std::clamp(settings.value(QStringLiteral("crossfeedLevel"), 0.35).toDouble(), 0.0, 1.0);
    m_limiterEnabled = settings.value(QStringLiteral("limiterEnabled"), true).toBool();
    m_loudnessEnabled = settings.value(QStringLiteral("loudnessEnabled"), false).toBool();
    m_nightModeEnabled = settings.value(QStringLiteral("nightModeEnabled"), false).toBool();
    m_warmthEnabled = settings.value(QStringLiteral("warmthEnabled"), false).toBool();
    m_warmthLevel = std::clamp(settings.value(QStringLiteral("warmthLevel"), 0.35).toDouble(), 0.0, 1.0);
    m_subHarmonicEnabled = settings.value(QStringLiteral("subHarmonicEnabled"), false).toBool();
    m_subHarmonicLevel = std::clamp(settings.value(QStringLiteral("subHarmonicLevel"), 0.35).toDouble(), 0.0, 1.0);
    m_autoEqName = settings.value(QStringLiteral("autoEqName")).toString();
    m_autoEqRaw = settings.value(QStringLiteral("autoEqRaw")).toString();
    m_autoEqBandCount = settings.value(QStringLiteral("autoEqBandCount"), 0).toInt();
    m_autoEqPreamp = settings.value(QStringLiteral("autoEqPreamp"), 0.0).toDouble();
    m_eqViewMode = std::clamp(settings.value(QStringLiteral("eqViewMode"), 0).toInt(), 0, 1);
    const QVariantList savedGains = settings.value(QStringLiteral("gains")).toList();
    if (savedGains.size() == m_bandList.size()) {
        for (int i = 0; i < m_bandList.size(); ++i) {
            m_bandList[i].gain = std::clamp(savedGains[i].toDouble(), -12.0, 12.0);
        }
    }
    settings.endGroup();
    m_switchingDevice = false;

    emit enabledChanged();
    emit presetChanged();
    emit preampChanged();
    emit bassChanged();
    emit trebleChanged();
    emit balanceChanged();
    emit monoChanged();
    emit bandGainsChanged();
    emit preampFactorChanged(effectivePreampFactor());
    emitEqChanged();
    emit eqViewModeChanged();
    emit advancedDspChanged();
    emit peqStructureChanged();
    emit deviceProfilesChanged();
    return true;
}

bool EqualizerManager::hasSavedDeviceProfile() const
{
    if (!m_deviceProfilesEnabled || m_activeDeviceId.isEmpty()) {
        return false;
    }
    QSettings settings;
    settings.beginGroup(QStringLiteral("EqualizerDeviceProfiles/") + m_activeDeviceId);
    const bool exists = settings.contains(QStringLiteral("preset"));
    settings.endGroup();
    return exists;
}

QString EqualizerManager::deviceEqSummary(const QString &deviceId) const
{
    if (!m_deviceProfilesEnabled || deviceId.isEmpty()) {
        return QString();
    }
    if (deviceId == m_activeDeviceId) {
        if (!m_enabled && !hasAutoEq() && !m_crossfeedEnabled) {
            return QString();
        }
        QStringList parts;
        if (m_enabled) {
            parts.append(tr("EQ: %1").arg(m_currentPreset));
        }
        if (hasAutoEq()) {
            parts.append(tr("AutoEQ"));
        }
        if (m_crossfeedEnabled) {
            parts.append(tr("Crossfeed"));
        }
        return parts.join(QStringLiteral(" · "));
    }

    QSettings settings;
    settings.beginGroup(QStringLiteral("EqualizerDeviceProfiles/") + deviceId);
    if (!settings.contains(QStringLiteral("preset"))) {
        settings.endGroup();
        return QString();
    }
    const bool en = settings.value(QStringLiteral("enabled"), false).toBool();
    const QString preset = settings.value(QStringLiteral("preset"), QStringLiteral("Обычный (Flat)")).toString();
    const QString autoName = settings.value(QStringLiteral("autoEqName")).toString();
    const int autoBands = settings.value(QStringLiteral("autoEqBandCount"), 0).toInt();
    const bool cf = settings.value(QStringLiteral("crossfeedEnabled"), false).toBool();
    settings.endGroup();

    if (!en && (autoName.isEmpty() || autoBands <= 0) && !cf) {
        return QString();
    }
    QStringList parts;
    if (en) {
        parts.append(tr("EQ: %1").arg(preset));
    }
    if (!autoName.isEmpty() && autoBands > 0) {
        parts.append(tr("AutoEQ"));
    }
    if (cf) {
        parts.append(tr("Crossfeed"));
    }
    return parts.join(QStringLiteral(" · "));
}

void EqualizerManager::resetCurrentDeviceProfile()
{
    m_switchingDevice = true;
    m_enabled = false;
    m_currentPreset = QStringLiteral("Обычный (Flat)");
    m_preamp = 0.0;
    m_bass = 0.0;
    m_treble = 0.0;
    m_balance = 0.0;
    m_mono = false;
    m_crossfeedEnabled = false;
    m_crossfeedLevel = 0.35;
    m_limiterEnabled = true;
    m_loudnessEnabled = false;
    m_nightModeEnabled = false;
    m_warmthEnabled = false;
    m_warmthLevel = 0.35;
    m_subHarmonicEnabled = false;
    m_subHarmonicLevel = 0.35;
    m_autoEqName.clear();
    m_autoEqRaw.clear();
    m_autoEqBandCount = 0;
    m_autoEqPreamp = 0.0;
    for (auto &b : m_bandList) {
        b.gain = 0.0;
    }
    m_switchingDevice = false;

    emit enabledChanged();
    emit presetChanged();
    emit preampChanged();
    emit bassChanged();
    emit trebleChanged();
    emit balanceChanged();
    emit monoChanged();
    emit bandGainsChanged();
    emit preampFactorChanged(effectivePreampFactor());
    emitEqChanged();
    emit advancedDspChanged();
    emit peqStructureChanged();
    saveSettings();
    emit deviceProfilesChanged();
}

void EqualizerManager::onAudioDeviceChanged(const QString &deviceId, const QString &deviceName)
{
    if (m_activeDeviceId == deviceId && m_activeDeviceName == deviceName) {
        return;
    }

    const bool hadPreviousDevice = !m_activeDeviceId.isEmpty();
    if (m_deviceProfilesEnabled && hadPreviousDevice) {
        saveDeviceProfile(m_activeDeviceId);
    }

    m_activeDeviceId = deviceId;
    m_activeDeviceName = deviceName;
    emit deviceProfilesChanged();

    if (!m_deviceProfilesEnabled || deviceId.isEmpty()) {
        return;
    }

    if (loadDeviceProfile(deviceId)) {
        return;
    }

    // Автоматический подбор профиля при первом подключении Bowers & Wilkins Px7 S2e
    if (deviceName.contains(QStringLiteral("Px7"), Qt::CaseInsensitive)
        || deviceName.contains(QStringLiteral("Bowers"), Qt::CaseInsensitive)) {
        m_switchingDevice = true;
        m_autoEqName.clear();
        m_autoEqRaw.clear();
        m_autoEqBandCount = 0;
        m_autoEqPreamp = 0.0;
        m_crossfeedEnabled = false;
        m_bass = 0.0;
        m_treble = 0.0;
        m_balance = 0.0;
        m_mono = false;
        setEnabled(true);
        setPreset(QStringLiteral("B&W Px7 S2e (Нейтральный / Harman)"));
        m_switchingDevice = false;
        saveDeviceProfile(deviceId);
        emit advancedDspChanged();
        emit deviceProfilesChanged();
        return;
    }

    // Если переключились с уже настроенного устройства на новое незнакомое —
    // не переносим на него чужие AutoEQ/Crossfeed/EQ, а начинаем с чистого профиля
    if (hadPreviousDevice) {
        resetCurrentDeviceProfile();
    } else {
        saveDeviceProfile(deviceId);
        emit deviceProfilesChanged();
    }
}

void EqualizerManager::setLimiterEnabled(bool enabled)
{
    if (m_limiterEnabled != enabled) {
        m_limiterEnabled = enabled;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setCrossfeedEnabled(bool enabled)
{
    if (m_crossfeedEnabled != enabled) {
        m_crossfeedEnabled = enabled;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setCrossfeedLevel(double level)
{
    level = std::clamp(level, 0.0, 1.0);
    if (std::abs(m_crossfeedLevel - level) > 0.01) {
        m_crossfeedLevel = level;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setLoudnessEnabled(bool enabled)
{
    if (m_loudnessEnabled != enabled) {
        m_loudnessEnabled = enabled;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setNightModeEnabled(bool enabled)
{
    if (m_nightModeEnabled != enabled) {
        m_nightModeEnabled = enabled;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setWarmthEnabled(bool enabled)
{
    if (m_warmthEnabled != enabled) {
        m_warmthEnabled = enabled;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setWarmthLevel(double level)
{
    level = std::clamp(level, 0.0, 1.0);
    if (std::abs(m_warmthLevel - level) > 0.01) {
        m_warmthLevel = level;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setSubHarmonicEnabled(bool enabled)
{
    if (m_subHarmonicEnabled != enabled) {
        m_subHarmonicEnabled = enabled;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

void EqualizerManager::setSubHarmonicLevel(double level)
{
    level = std::clamp(level, 0.0, 1.0);
    if (std::abs(m_subHarmonicLevel - level) > 0.01) {
        m_subHarmonicLevel = level;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

bool EqualizerManager::importAutoEqFile(const QUrl &fileUrl)
{
    const QString localPath = fileUrl.isLocalFile() ? fileUrl.toLocalFile() : fileUrl.toString();
    QFile file(localPath);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return false;
    }

    QTextStream in(&file);
    double preampDb = 0.0;
    QStringList serializedLines;
    int bandCount = 0;

    // Парсер стандартного формата AutoEQ / Oratory1990 / EqualizerAPO
    static const QRegularExpression rePreamp(QStringLiteral("^\\s*Preamp:\\s*([+-]?[0-9]+(?:\\.[0-9]+)?)\\s*dB"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression reFilter(QStringLiteral("^\\s*Filter\\s*\\d*:\\s*ON\\s+(PK|PEQ|LS|LSC|HS|HSC)\\s+Fc\\s+([0-9]+(?:\\.[0-9]+)?)\\s*Hz\\s+Gain\\s+([+-]?[0-9]+(?:\\.[0-9]+)?)\\s*dB\\s+Q\\s+([0-9]+(?:\\.[0-9]+)?)"), QRegularExpression::CaseInsensitiveOption);

    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#'))) {
            continue;
        }
        const auto mPre = rePreamp.match(line);
        if (mPre.hasMatch()) {
            preampDb = std::clamp(mPre.captured(1).toDouble(), -15.0, 6.0);
            continue;
        }
        const auto mFlt = reFilter.match(line);
        if (mFlt.hasMatch() && bandCount < 16) {
            const QString typeStr = mFlt.captured(1).toUpper();
            int typeCode = 0;
            if (typeStr.startsWith(QLatin1String("LS"))) typeCode = 1;
            else if (typeStr.startsWith(QLatin1String("HS"))) typeCode = 2;
            const double freq = mFlt.captured(2).toDouble();
            const double gain = std::clamp(mFlt.captured(3).toDouble(), -15.0, 15.0);
            const double q = std::clamp(mFlt.captured(4).toDouble(), 0.1, 15.0);
            serializedLines.append(QStringLiteral("%1,%2,%3,%4").arg(typeCode).arg(freq, 0, 'f', 2).arg(gain, 0, 'f', 2).arg(q, 0, 'f', 3));
            ++bandCount;
        }
    }

    if (bandCount <= 0) {
        return false;
    }

    m_autoEqName = QFileInfo(localPath).completeBaseName();
    m_autoEqRaw = serializedLines.join(QLatin1Char(';'));
    m_autoEqBandCount = bandCount;
    m_autoEqPreamp = preampDb;

    if (!m_enabled) {
        setEnabled(true);
    }
    scheduleSaveSettings();
    emit advancedDspChanged();
    emit peqStructureChanged();
    return true;
}

void EqualizerManager::clearAutoEq()
{
    if (m_autoEqName.isEmpty() && m_autoEqBandCount == 0 && m_autoEqRaw.isEmpty()) {
        return;
    }
    m_autoEqName.clear();
    m_autoEqRaw.clear();
    m_autoEqBandCount = 0;
    m_autoEqPreamp = 0.0;
    scheduleSaveSettings();
    emit advancedDspChanged();
    emit peqStructureChanged();
}

void EqualizerManager::setEqViewMode(int mode)
{
    const int clamped = std::clamp(mode, 0, 1);
    if (m_eqViewMode != clamped) {
        m_eqViewMode = clamped;
        scheduleSaveSettings();
        emit eqViewModeChanged();
    }
}

QVariantList EqualizerManager::peqBandsList() const
{
    QVariantList out;
    if (m_autoEqRaw.isEmpty()) {
        return out;
    }
    const QStringList items = m_autoEqRaw.split(QLatin1Char(';'), Qt::SkipEmptyParts);
    for (const QString &item : items) {
        const QStringList parts = item.split(QLatin1Char(','));
        if (parts.size() != 4) {
            continue;
        }
        QVariantMap m;
        m[QStringLiteral("type")] = std::clamp(parts[0].toInt(), 0, 2);
        m[QStringLiteral("freq")] = std::clamp(parts[1].toDouble(), 20.0, 20000.0);
        m[QStringLiteral("gain")] = std::clamp(parts[2].toDouble(), -15.0, 15.0);
        m[QStringLiteral("q")] = std::clamp(parts[3].toDouble(), 0.2, 15.0);
        out.append(m);
    }
    return out;
}

void EqualizerManager::setAutoEqPreamp(double db)
{
    db = std::clamp(db, -15.0, 6.0);
    if (std::abs(m_autoEqPreamp - db) > 0.01) {
        m_autoEqPreamp = db;
        scheduleSaveSettings();
        emit advancedDspChanged();
    }
}

static QString serializePeqBands(const QVariantList &list)
{
    QStringList lines;
    lines.reserve(list.size());
    for (const QVariant &v : list) {
        const QVariantMap m = v.toMap();
        const int type = std::clamp(m.value(QStringLiteral("type")).toInt(), 0, 2);
        const double freq = std::clamp(m.value(QStringLiteral("freq"), 1000.0).toDouble(), 20.0, 20000.0);
        const double gain = std::clamp(m.value(QStringLiteral("gain"), 0.0).toDouble(), -15.0, 15.0);
        const double q = std::clamp(m.value(QStringLiteral("q"), 1.4).toDouble(), 0.2, 15.0);
        lines.append(QStringLiteral("%1,%2,%3,%4").arg(type).arg(freq, 0, 'f', 2).arg(gain, 0, 'f', 2).arg(q, 0, 'f', 3));
    }
    return lines.join(QLatin1Char(';'));
}

void EqualizerManager::addPeqBand(int type, double freq, double gainDb, double q)
{
    QVariantList list = peqBandsList();
    if (list.size() >= 16) {
        return;
    }
    QVariantMap m;
    m[QStringLiteral("type")] = std::clamp(type, 0, 2);
    m[QStringLiteral("freq")] = std::clamp(freq, 20.0, 20000.0);
    m[QStringLiteral("gain")] = std::clamp(gainDb, -15.0, 15.0);
    m[QStringLiteral("q")] = std::clamp(q, 0.2, 15.0);
    list.append(m);

    if (m_autoEqName.isEmpty()) {
        m_autoEqName = tr("Пользовательский PEQ");
    }
    m_autoEqRaw = serializePeqBands(list);
    m_autoEqBandCount = list.size();
    if (!m_enabled) {
        setEnabled(true);
    }
    scheduleSaveSettings();
    emit advancedDspChanged();
    emit peqStructureChanged();
}

void EqualizerManager::updatePeqBand(int index, int type, double freq, double gainDb, double q)
{
    QVariantList list = peqBandsList();
    if (index < 0 || index >= list.size()) {
        return;
    }
    QVariantMap m;
    m[QStringLiteral("type")] = std::clamp(type, 0, 2);
    m[QStringLiteral("freq")] = std::clamp(freq, 20.0, 20000.0);
    m[QStringLiteral("gain")] = std::clamp(gainDb, -15.0, 15.0);
    m[QStringLiteral("q")] = std::clamp(q, 0.2, 15.0);
    list[index] = m;

    if (m_autoEqName.isEmpty()) {
        m_autoEqName = tr("Пользовательский PEQ");
    }
    m_autoEqRaw = serializePeqBands(list);
    m_autoEqBandCount = list.size();
    scheduleSaveSettings();
    emit advancedDspChanged();
}

void EqualizerManager::removePeqBand(int index)
{
    QVariantList list = peqBandsList();
    if (index < 0 || index >= list.size()) {
        return;
    }
    list.removeAt(index);
    m_autoEqRaw = serializePeqBands(list);
    m_autoEqBandCount = list.size();
    if (m_autoEqBandCount == 0) {
        m_autoEqName.clear();
        m_autoEqPreamp = 0.0;
    }
    scheduleSaveSettings();
    emit advancedDspChanged();
    emit peqStructureChanged();
}

void EqualizerManager::loadDefaultPeqTemplate()
{
    QVariantList list;
    auto addEntry = [&list](int type, double f, double g, double q) {
        QVariantMap m;
        m[QStringLiteral("type")] = type;
        m[QStringLiteral("freq")] = f;
        m[QStringLiteral("gain")] = g;
        m[QStringLiteral("q")] = q;
        list.append(m);
    };
    addEntry(1, 75.0, 1.5, 0.71);   // Low Shelf: мягкий фундамент
    addEntry(0, 280.0, -1.0, 1.2); // Peaking: расчистка мути мид-баса
    addEntry(0, 2800.0, 1.5, 1.4); // Peaking: присутствие вокала
    addEntry(2, 10000.0, 1.0, 0.71); // High Shelf: воздух

    m_autoEqName = tr("Пользовательский PEQ");
    m_autoEqRaw = serializePeqBands(list);
    m_autoEqBandCount = list.size();
    m_autoEqPreamp = -1.5;
    if (!m_enabled) {
        setEnabled(true);
    }
    scheduleSaveSettings();
    emit advancedDspChanged();
    emit peqStructureChanged();
}

void EqualizerManager::autoAdjustPreamp()
{
    double maxBoost = 0.0;
    for (const auto &b : m_bandList) {
        maxBoost = std::max(maxBoost, b.gain);
    }
    maxBoost += std::max(0.0, m_bass) * 0.5 + std::max(0.0, m_treble) * 0.5;
    setPreamp(-std::clamp(maxBoost, 0.0, 6.0));
}
