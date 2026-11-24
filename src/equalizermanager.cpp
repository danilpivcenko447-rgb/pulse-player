#include "equalizermanager.h"
#include <QSettings>
#include <cmath>
#include <algorithm>

EqualizerManager::EqualizerManager(QObject *parent)
    : QObject(parent)
{
    m_bandList = {
        { QStringLiteral("60 Гц"), QStringLiteral("Бас"), 0.0 },
        { QStringLiteral("230 Гц"), QStringLiteral("Мид-бас"), 0.0 },
        { QStringLiteral("910 Гц"), QStringLiteral("Средние"), 0.0 },
        { QStringLiteral("3.6 кГц"), QStringLiteral("Выс. средние"), 0.0 },
        { QStringLiteral("14 кГц"), QStringLiteral("Высокие"), 0.0 }
    };

    loadSettings();
}

bool EqualizerManager::isEnabled() const
{
    return m_enabled;
}

void EqualizerManager::setEnabled(bool enabled)
{
    if (m_enabled != enabled) {
        m_enabled = enabled;
        saveSettings();
        emit enabledChanged();
        emit preampFactorChanged(effectivePreampFactor());
        emit eqChanged(m_enabled, m_preamp, gainsList());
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
        QStringLiteral("Электронная (Electronic)")
    };
}

void EqualizerManager::setPreset(const QString &presetName)
{
    m_currentPreset = presetName;

    if (presetName == QStringLiteral("Обычный (Flat)")) {
        resetToFlat();
        return;
    }

    QList<double> gains;
    if (presetName == QStringLiteral("Рок (Rock)")) {
        gains = { 4.5, 2.0, -1.0, 3.0, 4.0 };
    } else if (presetName == QStringLiteral("Поп (Pop)")) {
        gains = { -1.5, 2.0, 4.0, 2.0, -1.0 };
    } else if (presetName == QStringLiteral("Джаз (Jazz)")) {
        gains = { 3.0, 1.5, -1.5, 1.5, 3.0 };
    } else if (presetName == QStringLiteral("Классика (Classical)")) {
        gains = { 4.0, 2.5, -1.0, 2.5, 3.5 };
    } else if (presetName == QStringLiteral("Усиление басов (Bass Boost)")) {
        gains = { 6.0, 4.0, 1.0, 0.0, 0.0 };
    } else if (presetName == QStringLiteral("Вокал (Vocal)")) {
        gains = { -2.0, 1.0, 5.0, 3.0, -1.0 };
    } else if (presetName == QStringLiteral("Электронная (Electronic)")) {
        gains = { 5.0, 3.0, 0.0, 2.5, 4.5 };
    }

    for (int i = 0; i < m_bandList.size() && i < gains.size(); ++i) {
        m_bandList[i].gain = gains[i];
    }

    saveSettings();
    emit presetChanged();
    emit bandsChanged();
    emit eqChanged(m_enabled, m_preamp, gainsList());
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
        saveSettings();
        emit preampChanged();
        emit preampFactorChanged(effectivePreampFactor());
        emit eqChanged(m_enabled, m_preamp, gainsList());
    }
}

QVariantList EqualizerManager::bands() const
{
    QVariantList list;
    for (const auto &b : m_bandList) {
        QVariantMap map;
        map[QStringLiteral("freq")] = b.freq;
        map[QStringLiteral("label")] = b.label;
        map[QStringLiteral("gain")] = b.gain;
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
            m_currentPreset = QStringLiteral("Пользовательский");
            saveSettings();
            emit presetChanged();
            emit bandsChanged();
            emit eqChanged(m_enabled, m_preamp, gainsList());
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
    saveSettings();
    emit presetChanged();
    emit bandsChanged();
    emit preampChanged();
    emit preampFactorChanged(effectivePreampFactor());
    emit eqChanged(m_enabled, m_preamp, gainsList());
}

double EqualizerManager::effectivePreampFactor() const
{
    if (!m_enabled) {
        return 1.0;
    }
    // Конвертируем дБ в линейный множитель амплитуды
    return std::pow(10.0, m_preamp / 20.0);
}

void EqualizerManager::loadSettings()
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("Equalizer"));
    m_enabled = settings.value(QStringLiteral("enabled"), false).toBool();
    m_currentPreset = settings.value(QStringLiteral("preset"), QStringLiteral("Обычный (Flat)")).toString();
    m_preamp = settings.value(QStringLiteral("preamp"), 0.0).toDouble();

    const QVariantList savedGains = settings.value(QStringLiteral("gains")).toList();
    for (int i = 0; i < m_bandList.size() && i < savedGains.size(); ++i) {
        m_bandList[i].gain = savedGains[i].toDouble();
    }
    settings.endGroup();
}

void EqualizerManager::saveSettings()
{
    QSettings settings;
    settings.beginGroup(QStringLiteral("Equalizer"));
    settings.setValue(QStringLiteral("enabled"), m_enabled);
    settings.setValue(QStringLiteral("preset"), m_currentPreset);
    settings.setValue(QStringLiteral("preamp"), m_preamp);

    QVariantList gains;
    for (const auto &b : m_bandList) {
        gains.append(b.gain);
    }
    settings.setValue(QStringLiteral("gains"), gains);
    settings.endGroup();
}
