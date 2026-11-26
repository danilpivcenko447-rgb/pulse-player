#include "equalizermanager.h"
#include <QSettings>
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
    return {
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

    const QList<double> gains = presetGainsForName(presetName);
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
}

void EqualizerManager::saveSettings()
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("Equalizer"));
    settings.setValue(QStringLiteral("enabled"), m_enabled);
    settings.setValue(QStringLiteral("mono"), m_mono);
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
}
