#include "spatialaudiomanager.h"
#include <QSettings>
#include <QtMath>
#include <QtSpatialAudio/qaudioengine.h>
#include <QtSpatialAudio/qaudioroom.h>
#include <QtSpatialAudio/qaudiolistener.h>

SpatialAudioManager::SpatialAudioManager(QObject *parent)
    : QObject(parent)
{
    loadSettings();

    // Создаём и конфигурируем нативный 3D-аудиодвижок Qt Spatial Audio
    m_audioEngine = new QAudioEngine(this);
    m_audioRoom = new QAudioRoom(m_audioEngine);
    m_listener = new QAudioListener(m_audioEngine);

    updateAudioEngine();
}

SpatialAudioManager::~SpatialAudioManager()
{
}

void SpatialAudioManager::setEnabled(bool enabled)
{
    if (m_enabled == enabled)
        return;

    m_enabled = enabled;
    saveSettings();
    updateAudioEngine();
    emit enabledChanged();
}

void SpatialAudioManager::setMode(int mode)
{
    const int clamped = qBound(0, mode, 3);
    if (m_mode == clamped)
        return;

    m_mode = clamped;
    saveSettings();
    updateAudioEngine();
    emit modeChanged();
}

QString SpatialAudioManager::modeName() const
{
    if (!m_enabled)
        return QStringLiteral("Выключено");

    switch (m_mode) {
    case ModeOff:
        return QStringLiteral("Выключено");
    case ModeStereoWidener:
        return QStringLiteral("Широкая стерео-сцена");
    case ModeBinauralCrossfeed:
        return QStringLiteral("Наушники 3D (Crossfeed)");
    case ModeConcertHall:
        return QStringLiteral("Концертный зал (Ambience)");
    default:
        return QStringLiteral("Пользовательский");
    }
}

QString SpatialAudioManager::modeDescription() const
{
    if (!m_enabled)
        return QStringLiteral("Пространственный звук отключён. Воспроизводится стандартный стереосигнал.");

    switch (m_mode) {
    case ModeOff:
        return QStringLiteral("Стандартное стереозвучание без пространственной обработки.");
    case ModeStereoWidener:
        return QStringLiteral("Расширяет стереопанораму (Mid/Side), делая звучание объёмным и выходящим за пределы колонок.");
    case ModeBinauralCrossfeed:
        return QStringLiteral("Снижает утомляемость при прослушивании в наушниках, моделируя естественное восприятие студийных мониторов.");
    case ModeConcertHall:
        return QStringLiteral("Имитирует объём и ранние отражения большого зала с мягким воздушным эффектом погружения.");
    default:
        return QString();
    }
}

QStringList SpatialAudioManager::modes() const
{
    return {
        QStringLiteral("Выключено"),
        QStringLiteral("Широкое стерео"),
        QStringLiteral("Наушники 3D"),
        QStringLiteral("Концертный зал")
    };
}

void SpatialAudioManager::setIntensity(double val)
{
    const double clamped = qBound(0.0, val, 1.0);
    if (qFuzzyCompare(m_intensity, clamped))
        return;

    m_intensity = clamped;
    saveSettings();
    updateAudioEngine();
    emit intensityChanged();
}

void SpatialAudioManager::toggleEnabled()
{
    setEnabled(!m_enabled);
}

void SpatialAudioManager::cycleMode()
{
    if (!m_enabled) {
        setEnabled(true);
        if (m_mode == ModeOff)
            setMode(ModeStereoWidener);
    } else {
        int nextMode = m_mode + 1;
        if (nextMode > ModeConcertHall) {
            setEnabled(false);
            setMode(ModeStereoWidener);
        } else {
            setMode(nextMode);
        }
    }
}

void SpatialAudioManager::resetDefaults()
{
    m_enabled = false;
    m_mode = ModeStereoWidener;
    m_intensity = 0.75;
    saveSettings();
    updateAudioEngine();
    emit enabledChanged();
    emit modeChanged();
    emit intensityChanged();
}

void SpatialAudioManager::updateAudioEngine()
{
    if (!m_audioEngine || !m_audioRoom)
        return;

    if (!m_enabled || m_mode == ModeOff) {
        m_audioEngine->setRoomEffectsEnabled(false);
        m_audioEngine->setOutputMode(QAudioEngine::Stereo);
        m_audioEngine->setDistanceScale(QAudioEngine::DistanceScaleMeter);
        return;
    }

    const float inten = static_cast<float>(m_intensity);

    switch (m_mode) {
    case ModeStereoWidener:
        // Стерео-сцена: расширенная стереопанорама с небольшими ранними отражениями
        m_audioEngine->setOutputMode(QAudioEngine::Stereo);
        m_audioEngine->setDistanceScale(QAudioEngine::DistanceScaleMeter * (1.0f + 0.8f * inten));
        m_audioEngine->setRoomEffectsEnabled(true);
        m_audioRoom->setDimensions(QVector3D(12.0f, 6.0f, 16.0f));
        m_audioRoom->setReflectionGain(0.35f * inten);
        m_audioRoom->setReverbGain(0.18f * inten);
        m_audioRoom->setReverbTime(1.1f * inten);
        m_audioRoom->setReverbBrightness(0.7f);
        break;

    case ModeBinauralCrossfeed:
        // Наушники 3D (Binaural Crossfeed): бинауральный режим HRTF для естественного звучания в наушниках
        m_audioEngine->setOutputMode(QAudioEngine::Headphone);
        m_audioEngine->setDistanceScale(QAudioEngine::DistanceScaleMeter);
        m_audioEngine->setRoomEffectsEnabled(true);
        m_audioRoom->setDimensions(QVector3D(8.0f, 4.0f, 10.0f));
        m_audioRoom->setReflectionGain(0.20f * inten);
        m_audioRoom->setReverbGain(0.10f * inten);
        m_audioRoom->setReverbTime(0.7f * inten);
        m_audioRoom->setReverbBrightness(0.6f);
        break;

    case ModeConcertHall:
        // Концертный зал: большая виртуальная сцена, отражения и объёмная реверберация
        m_audioEngine->setOutputMode(QAudioEngine::Headphone);
        m_audioEngine->setDistanceScale(QAudioEngine::DistanceScaleMeter * 1.5f);
        m_audioEngine->setRoomEffectsEnabled(true);
        m_audioRoom->setDimensions(QVector3D(35.0f, 14.0f, 48.0f)); // Размеры концертного зала в метрах
        m_audioRoom->setReflectionGain(0.70f * inten);
        m_audioRoom->setReverbGain(0.60f * inten);
        m_audioRoom->setReverbTime(2.4f * (0.5f + 0.5f * inten));
        m_audioRoom->setReverbBrightness(0.85f);
        break;

    default:
        break;
    }
}

void SpatialAudioManager::loadSettings()
{
    QSettings settings;
    m_enabled = settings.value(QStringLiteral("audio/spatialAudioEnabled"), false).toBool();
    m_mode = settings.value(QStringLiteral("audio/spatialAudioMode"), static_cast<int>(ModeStereoWidener)).toInt();
    m_intensity = settings.value(QStringLiteral("audio/spatialAudioIntensity"), 0.75).toDouble();
}

void SpatialAudioManager::saveSettings()
{
    QSettings settings;
    settings.setValue(QStringLiteral("audio/spatialAudioEnabled"), m_enabled);
    settings.setValue(QStringLiteral("audio/spatialAudioMode"), m_mode);
    settings.setValue(QStringLiteral("audio/spatialAudioIntensity"), m_intensity);
}
