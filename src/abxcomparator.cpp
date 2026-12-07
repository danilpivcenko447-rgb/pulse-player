#include "abxcomparator.h"
#include "audioplayer.h"

#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QRandomGenerator>
#include <QVariant>
#include <cmath>
#include <algorithm>

AbxComparator::AbxComparator(QObject *parent)
    : QObject(parent)
{
}

AbxComparator::~AbxComparator()
{
    if (m_active && m_compareMode == ModeDspBypassVsActive && m_savedEqCaptured) {
        setDspBypassed(!m_savedEqEnabled);
    }
}

void AbxComparator::setCompareMode(int mode)
{
    const int clamped = qBound(0, mode, 1);
    if (m_compareMode != clamped && !m_active) {
        m_compareMode = clamped;
        emit stateChanged();
    }
}

void AbxComparator::setFilePathA(const QString &path)
{
    if (m_filePathA != path) {
        m_filePathA = path;
        emit filesChanged();
    }
}

void AbxComparator::setFilePathB(const QString &path)
{
    if (m_filePathB != path) {
        m_filePathB = path;
        emit filesChanged();
    }
}

void AbxComparator::setFileUrlA(const QUrl &url)
{
    setFilePathA(url.isLocalFile() ? url.toLocalFile() : url.toString());
}

void AbxComparator::setFileUrlB(const QUrl &url)
{
    setFilePathB(url.isLocalFile() ? url.toLocalFile() : url.toString());
}

QString AbxComparator::fileNameA() const
{
    if (m_filePathA.isEmpty()) return tr("Файл A не выбран");
    return QFileInfo(m_filePathA).fileName();
}

QString AbxComparator::fileNameB() const
{
    if (m_filePathB.isEmpty()) return tr("Файл B не выбран");
    return QFileInfo(m_filePathB).fileName();
}

void AbxComparator::setTotalTrials(int trials)
{
    const int clamped = qBound(4, trials, 32);
    if (m_totalTrials != clamped && !m_active) {
        m_totalTrials = clamped;
        emit stateChanged();
    }
}

void AbxComparator::setEqualizerManager(QObject *eqManager)
{
    m_eqManager = eqManager;
}

double AbxComparator::computeBinomialPValue(int successes, int trials)
{
    if (trials <= 0 || successes <= 0) return 1.0;
    if (successes > trials) return 0.0;

    double sumProb = 0.0;
    const double base = std::pow(0.5, static_cast<double>(trials));
    for (int k = successes; k <= trials; ++k) {
        // log(C(n, k)) через lgamma для точного вычисления без переполнений
        const double logComb = std::lgamma(trials + 1.0)
                             - std::lgamma(k + 1.0)
                             - std::lgamma(trials - k + 1.0);
        sumProb += std::exp(logComb) * base;
    }
    return std::clamp(sumProb, 0.0, 1.0);
}

QString AbxComparator::verdictText() const
{
    if (m_currentTrial == 0 && !m_finished) {
        return tr("Прослушайте A, B и X, затем выберите, чему соответствует X");
    }
    if (!m_finished) {
        return tr("Попытка %1 из %2 • Верно: %3")
            .arg(m_currentTrial + 1)
            .arg(m_totalTrials)
            .arg(m_correctCount);
    }
    if (m_pValue < 0.01) {
        return tr("Уверенное различие! %1/%2 (вероятность случайности p = %3%)")
            .arg(m_correctCount).arg(m_totalTrials).arg(m_pValue * 100.0, 0, 'f', 2);
    }
    if (m_pValue < 0.05) {
        return tr("Статистически значимая разница: %1/%2 (p = %3%)")
            .arg(m_correctCount).arg(m_totalTrials).arg(m_pValue * 100.0, 0, 'f', 1);
    }
    return tr("Разница статистически не подтверждена: %1/%2 (p = %3% — на уровне угадывания)")
        .arg(m_correctCount).arg(m_totalTrials).arg(m_pValue * 100.0, 0, 'f', 1);
}

void AbxComparator::rollNextHiddenX()
{
    m_hiddenXIsB = (QRandomGenerator::global()->bounded(2) == 1);
}

void AbxComparator::setDspBypassed(bool bypass)
{
    if (!m_eqManager) return;
    m_eqManager->setProperty("enabled", !bypass);
}

void AbxComparator::applyAudioForSlot(const QString &slot)
{
    const bool useB = (slot == QLatin1String("B")) || (slot == QLatin1String("X") && m_hiddenXIsB);

    if (m_compareMode == ModeDspBypassVsActive) {
        setDspBypassed(!useB);
        AudioPlayer *player = AudioPlayer::activeInstance();
        if (player && player->hasTrack() && !player->isPlaying()) {
            player->play();
        }
        return;
    }

    // Режим сравнения двух локальных файлов A vs B с сохранением позиции трека
    AudioPlayer *player = AudioPlayer::activeInstance();
    if (!player) return;

    const QString targetFile = useB ? m_filePathB : m_filePathA;
    if (targetFile.isEmpty() || !QFile::exists(targetFile)) {
        return;
    }

    const qint64 curPos = player->hasTrack() ? player->position() : 0;
    const QString normCur = player->currentFilePath();
    if (normCur.compare(targetFile, Qt::CaseInsensitive) != 0) {
        player->playTrack(targetFile);
        if (curPos > 1000) {
            QMetaObject::invokeMethod(player, [player, curPos]() {
                player->setPosition(curPos);
            }, Qt::QueuedConnection);
        }
    } else if (!player->isPlaying()) {
        player->play();
    }
}

bool AbxComparator::startSession()
{
    if (m_compareMode == ModeTwoFiles) {
        if (m_filePathA.isEmpty() || !QFile::exists(m_filePathA)
            || m_filePathB.isEmpty() || !QFile::exists(m_filePathB)) {
            return false;
        }
    } else {
        if (m_eqManager) {
            m_savedEqEnabled = m_eqManager->property("enabled").toBool();
            m_savedEqCaptured = true;
        }
    }

    m_active = true;
    m_finished = false;
    m_currentTrial = 0;
    m_correctCount = 0;
    m_pValue = 1.0;
    m_trialHistory.clear();
    rollNextHiddenX();
    m_activeSlot = QStringLiteral("A");
    applyAudioForSlot(m_activeSlot);

    emit activeSlotChanged();
    emit stateChanged();
    return true;
}

void AbxComparator::stopSession()
{
    if (m_compareMode == ModeDspBypassVsActive && m_savedEqCaptured) {
        setDspBypassed(!m_savedEqEnabled);
        m_savedEqCaptured = false;
    }
    m_active = false;
    emit stateChanged();
}

void AbxComparator::selectSlot(const QString &slot)
{
    if (slot != QLatin1String("A") && slot != QLatin1String("B") && slot != QLatin1String("X")) {
        return;
    }
    m_activeSlot = slot;
    emit activeSlotChanged();
    if (m_active) {
        applyAudioForSlot(slot);
    }
}

void AbxComparator::submitGuess(const QString &guessSlot)
{
    if (!m_active || m_finished) return;
    if (guessSlot != QLatin1String("A") && guessSlot != QLatin1String("B")) return;

    const QString actualX = m_hiddenXIsB ? QStringLiteral("B") : QStringLiteral("A");
    const bool hit = (guessSlot == actualX);
    if (hit) {
        ++m_correctCount;
    }
    ++m_currentTrial;

    QVariantMap entry;
    entry[QStringLiteral("trial")] = m_currentTrial;
    entry[QStringLiteral("actual")] = actualX;
    entry[QStringLiteral("guess")] = guessSlot;
    entry[QStringLiteral("correct")] = hit;
    m_trialHistory.append(entry);

    m_pValue = computeBinomialPValue(m_correctCount, m_currentTrial);

    if (m_currentTrial >= m_totalTrials) {
        m_finished = true;
        m_active = false;
        if (m_compareMode == ModeDspBypassVsActive && m_savedEqCaptured) {
            setDspBypassed(!m_savedEqEnabled);
            m_savedEqCaptured = false;
        }
    } else {
        rollNextHiddenX();
        m_activeSlot = QStringLiteral("X");
        applyAudioForSlot(QStringLiteral("X"));
        emit activeSlotChanged();
    }

    emit stateChanged();
}
