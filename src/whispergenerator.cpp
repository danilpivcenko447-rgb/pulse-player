#include "whispergenerator.h"

#include <QFileInfo>
#include <QDir>
#include <QUrl>
#include <QProcessEnvironment>
#include <QJsonDocument>
#include <QJsonArray>
#include <QJsonObject>
#include <QStandardPaths>
#include <QCoreApplication>
#include <QDebug>

// Поиск надёжного исполняемого файла Python (предпочтительно Python 3.13 с установленным faster-whisper)
static QString resolvePythonPath()
{
    const QString userHome = QDir::homePath();
    const QStringList specificCandidates = {
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python313/python.exe"),
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python312/python.exe"),
        userHome + QStringLiteral("/AppData/Local/Programs/Python/Python311/python.exe"),
        QStringLiteral("C:/Python313/python.exe"),
        QStringLiteral("C:/Python312/python.exe"),
        QStringLiteral("C:/Python311/python.exe"),
    };
    for (const QString &candidate : specificCandidates) {
        if (QFileInfo::exists(candidate)) {
            return candidate;
        }
    }

    // Проверяем в системном PATH (игнорируя 0-байтовую заглушку WindowsApps)
    const QString fromPath = QStandardPaths::findExecutable(QStringLiteral("python"));
    if (!fromPath.isEmpty() && !fromPath.contains(QStringLiteral("WindowsApps"), Qt::CaseInsensitive)) {
        return fromPath;
    }

    const QString pyLauncher = QStandardPaths::findExecutable(QStringLiteral("py"));
    if (!pyLauncher.isEmpty()) {
        return pyLauncher;
    }

    return QStringLiteral("python");
}

WhisperGenerator::WhisperGenerator(QObject *parent)
    : QObject(parent)
{
    // По умолчанию ищем скрипт рядом с exe, в корне проекта или в Downloads
    const QString appDir = QCoreApplication::applicationDirPath();
    const QString downloadDir = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    const QStringList candidates = {
        appDir + QStringLiteral("/faster_whisper_words.py"),
        appDir + QStringLiteral("/../faster_whisper_words.py"),
        QDir::currentPath() + QStringLiteral("/faster_whisper_words.py"),
        QStringLiteral("C:/dev/player/faster_whisper_words.py"),
        downloadDir + QStringLiteral("/faster_whisper_words.py"),
        QStringLiteral("C:/dev/whisper/faster_whisper_words.py"),
    };
    for (const QString &path : candidates) {
        if (QFileInfo::exists(path)) {
            m_scriptPath = QDir::fromNativeSeparators(path);
            break;
        }
    }
}

WhisperGenerator::~WhisperGenerator()
{
    if (m_process) {
        m_process->kill();
        m_process->waitForFinished(3000);
    }
}

bool WhisperGenerator::isGenerating() const { return m_isGenerating; }
qreal WhisperGenerator::progress() const { return m_progress; }
QString WhisperGenerator::statusText() const { return m_statusText; }
QString WhisperGenerator::scriptPath() const { return m_scriptPath; }
QString WhisperGenerator::currentAudioPath() const { return m_currentAudioPath; }

void WhisperGenerator::setScriptPath(const QString &path)
{
    if (m_scriptPath != path) {
        m_scriptPath = QDir::fromNativeSeparators(path);
        emit scriptPathChanged();
    }
}

void WhisperGenerator::clearStatus()
{
    if (!m_isGenerating) {
        m_statusText.clear();
        m_progress = 0.0;
        // Сбрасываем путь к аудиофайлу, чтобы баннер не всплывал повторно при смене трека
        if (!m_currentAudioPath.isEmpty()) {
            m_currentAudioPath.clear();
            emit currentAudioPathChanged();
        }
        emit statusTextChanged();
        emit progressChanged();
    }
}

void WhisperGenerator::generateLyrics(const QString &audioFilePath, const QString &language, const QString &prompt)
{
    if (m_isGenerating) {
        return;
    }

    // Нормализуем путь к аудиофайлу (убираем префикс file:///)
    QString cleanAudio = audioFilePath.trimmed();
    if (cleanAudio.startsWith(QStringLiteral("file:///"))) {
        cleanAudio = QUrl(cleanAudio).toLocalFile();
    }
    cleanAudio = QDir::cleanPath(QDir::fromNativeSeparators(cleanAudio));

    m_currentAudioPath = cleanAudio;
    emit currentAudioPathChanged();

    // Если путь к скрипту пуст или файл перемещён — пробуем найти его в стандартных путях
    if (m_scriptPath.isEmpty() || !QFileInfo::exists(m_scriptPath)) {
        const QString appDir = QCoreApplication::applicationDirPath();
        const QString downloadDir = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
        const QStringList candidates = {
            appDir + QStringLiteral("/faster_whisper_words.py"),
            appDir + QStringLiteral("/../faster_whisper_words.py"),
            QDir::currentPath() + QStringLiteral("/faster_whisper_words.py"),
            QStringLiteral("C:/dev/player/faster_whisper_words.py"),
            downloadDir + QStringLiteral("/faster_whisper_words.py"),
            QStringLiteral("C:/dev/whisper/faster_whisper_words.py"),
        };
        for (const QString &path : candidates) {
            if (QFileInfo::exists(path)) {
                m_scriptPath = QDir::fromNativeSeparators(path);
                break;
            }
        }
    }

    if (m_scriptPath.isEmpty() || !QFileInfo::exists(m_scriptPath)) {
        m_statusText = tr("Скрипт faster_whisper_words.py не найден. Проверьте путь к файлу.");
        emit statusTextChanged();
        emit generationFinished(QString(), false);
        return;
    }

    if (cleanAudio.isEmpty() || !QFileInfo::exists(cleanAudio)) {
        m_statusText = tr("Аудиофайл не найден: %1").arg(cleanAudio);
        emit statusTextChanged();
        emit generationFinished(QString(), false);
        return;
    }

    m_currentLrcPath = QFileInfo(m_currentAudioPath).path() + QStringLiteral("/")
        + QFileInfo(m_currentAudioPath).completeBaseName() + QStringLiteral(".lrc");

    m_isGenerating = true;
    m_progress = 0.0;
    m_statusText = tr("Запуск Whisper и загрузка модели...");
    emit isGeneratingChanged();
    emit progressChanged();
    emit statusTextChanged();

    m_process = new QProcess(this);
    m_process->setProcessChannelMode(QProcess::SeparateChannels);

    // Настраиваем окружение для надежной работы Python и вывода в UTF-8
    const QString pythonBin = resolvePythonPath();
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    QFileInfo pyInfo(pythonBin);
    if (pyInfo.exists()) {
        const QString pyDir = pyInfo.absolutePath();
        const QString pyScripts = pyDir + QStringLiteral("/Scripts");
        QString pathVal = env.value(QStringLiteral("PATH"));
        pathVal = pyDir + QDir::listSeparator() + pyScripts + QDir::listSeparator() + pathVal;
        env.insert(QStringLiteral("PATH"), pathVal);
        env.insert(QStringLiteral("PYTHONIOENCODING"), QStringLiteral("utf-8"));
    }
    m_process->setProcessEnvironment(env);

    connect(m_process, &QProcess::finished, this, &WhisperGenerator::onProcessFinished);
    connect(m_process, &QProcess::errorOccurred, this, &WhisperGenerator::onProcessErrorOccurred);
    connect(m_process, &QProcess::readyReadStandardError, this, [this]() {
        // Скрипт пишет прогресс и информацию в stderr
        const QString err = QString::fromUtf8(m_process->readAllStandardError());
        const QStringList lines = err.split(QStringLiteral("\n"), Qt::SkipEmptyParts);
        for (const QString &line : lines) {
            const QString trimmed = line.trimmed();
            if (trimmed.startsWith(QStringLiteral("PROGRESS:"))) {
                bool ok = false;
                const double val = trimmed.mid(9).toDouble(&ok);
                if (ok && val >= 0.0 && val <= 1.0) {
                    m_progress = val;
                    emit progressChanged();
                }
            } else if (!trimmed.isEmpty()) {
                m_lastErrorDetails = trimmed;
                m_statusText = trimmed.left(140);
                emit statusTextChanged();
            }
        }
    });

    const QString jsonPath = QFileInfo(m_currentAudioPath).path() + QStringLiteral("/")
        + QFileInfo(m_currentAudioPath).completeBaseName() + QStringLiteral(".json");

    QStringList args;
    args << m_scriptPath
         << m_currentAudioPath
         << QStringLiteral("-o") << jsonPath
         << QStringLiteral("--lrc") << m_currentLrcPath;

    if (!language.trimmed().isEmpty()) {
        args << QStringLiteral("-l") << language.trimmed().toLower();
    }

    if (!prompt.trimmed().isEmpty()) {
        args << QStringLiteral("--prompt") << prompt.trimmed();
    }

    qDebug() << "WhisperGenerator: starting" << pythonBin << "with script" << m_scriptPath;
    m_process->start(pythonBin, args);
}

void WhisperGenerator::cancel()
{
    if (m_process && m_process->state() != QProcess::NotRunning) {
        m_isGenerating = false;
        m_process->kill();
    }
    m_isGenerating = false;
    m_statusText = tr("Генерация отменена.");
    emit isGeneratingChanged();
    emit statusTextChanged();
}

void WhisperGenerator::onProcessFinished(int exitCode, QProcess::ExitStatus exitStatus)
{
    Q_UNUSED(exitStatus);

    m_isGenerating = false;
    emit isGeneratingChanged();

    if (exitCode != 0) {
        QString stderrText = QString::fromUtf8(m_process->readAllStandardError()).trimmed();
        if (stderrText.isEmpty()) {
            stderrText = m_lastErrorDetails;
        }
        if (stderrText.isEmpty()) {
            stderrText = tr("Код завершения %1").arg(exitCode);
        }
        m_statusText = tr("Ошибка генерации: %1").arg(stderrText.left(160));
        emit statusTextChanged();
        emit generationFinished(QString(), false);
    } else {
        bool lrcReady = false;

        // 1. Проверяем, создал ли Python-скрипт .lrc файл напрямую
        QFileInfo lrcInfo(m_currentLrcPath);
        if (lrcInfo.exists() && lrcInfo.size() > 10) {
            lrcReady = true;
        }

        // 2. Если файл ещё не создан или пуст, конвертируем из JSON
        if (!lrcReady) {
            const QString jsonPath = QFileInfo(m_currentAudioPath).path() + QStringLiteral("/")
                + QFileInfo(m_currentAudioPath).completeBaseName() + QStringLiteral(".json");

            QFile jsonFile(jsonPath);
            if (jsonFile.open(QIODevice::ReadOnly)) {
                const QString jsonContent = QString::fromUtf8(jsonFile.readAll());
                jsonFile.close();

                const QString lrcContent = wordsJsonToEnhancedLrc(jsonContent);
                if (!lrcContent.isEmpty()) {
                    QFile lrcFile(m_currentLrcPath);
                    if (lrcFile.open(QIODevice::WriteOnly)) {
                        lrcFile.write(lrcContent.toUtf8());
                        lrcFile.close();
                        lrcReady = true;
                    }
                }
            }
        }

        if (lrcReady) {
            m_progress = 1.0;
            m_statusText = tr("Текст сгенерирован: %1").arg(QFileInfo(m_currentLrcPath).fileName());
            emit progressChanged();
            emit statusTextChanged();
            emit generationFinished(m_currentLrcPath, true);
        } else {
            m_statusText = tr("Слова не распознаны.");
            emit statusTextChanged();
            emit generationFinished(QString(), false);
        }
    }

    m_process->deleteLater();
    m_process = nullptr;
}

void WhisperGenerator::onProcessErrorOccurred(QProcess::ProcessError error)
{
    if (!m_isGenerating) {
        return;
    }

    m_isGenerating = false;
    emit isGeneratingChanged();

    switch (error) {
    case QProcess::FailedToStart:
        m_statusText = tr("Python не найден. Установите Python и faster-whisper.");
        break;
    case QProcess::Crashed:
        m_statusText = tr("Процесс распознавания аварийно завершён.");
        break;
    default:
        m_statusText = tr("Ошибка процесса распознавания.");
        break;
    }
    emit statusTextChanged();
    emit generationFinished(QString(), false);
}

void WhisperGenerator::onReadyReadStandardOutput()
{
    const QString output = QString::fromUtf8(m_process->readAllStandardOutput());
    if (!output.trimmed().isEmpty()) {
        m_statusText = output.trimmed().split(QStringLiteral("\n")).last();
        emit statusTextChanged();
    }
}

QList<WhisperGenerator::WordEntry> WhisperGenerator::parseWordsJson(const QString &jsonContent)
{
    QList<WordEntry> words;
    const QJsonDocument doc = QJsonDocument::fromJson(jsonContent.toUtf8());
    if (!doc.isArray()) {
        return words;
    }

    const QJsonArray array = doc.array();
    for (const QJsonValue &val : array) {
        const QJsonObject obj = val.toObject();
        WordEntry entry;
        entry.word = obj.value(QStringLiteral("word")).toString().trimmed();
        entry.start = obj.value(QStringLiteral("start")).toDouble();
        entry.end = obj.value(QStringLiteral("end")).toDouble();
        entry.segment = obj.value(QStringLiteral("segment")).toInt(-1);
        if (!entry.word.isEmpty()) {
            words.append(entry);
        }
    }
    return words;
}

QString WhisperGenerator::formatLrcTime(double seconds)
{
    const int totalCs = qMax(0, static_cast<int>(qRound(seconds * 100.0)));
    const int minutes = totalCs / 6000;
    const int rest = totalCs % 6000;
    const int secs = rest / 100;
    const int cs = rest % 100;
    return QStringLiteral("%1:%2.%3")
        .arg(minutes, 2, 10, QChar('0'))
        .arg(secs, 2, 10, QChar('0'))
        .arg(cs, 2, 10, QChar('0'));
}

QString WhisperGenerator::wordsJsonToEnhancedLrc(const QString &jsonContent)
{
    const QList<WordEntry> words = parseWordsJson(jsonContent);
    if (words.isEmpty()) {
        return QString();
    }

    QList<QList<WordEntry>> lines;

    // Проверяем, есть ли информация о сегментах Whisper (присутствует в обновлённом скрипте)
    bool hasSegments = false;
    for (const WordEntry &w : words) {
        if (w.segment >= 0) {
            hasSegments = true;
            break;
        }
    }

    if (hasSegments) {
        // Группируем по сегментам Whisper, которые соответствуют естественным фразам песни
        int currentSeg = -1;
        QList<WordEntry> segWords;

        auto flushSeg = [&lines](const QList<WordEntry> &sw) {
            if (sw.isEmpty()) return;
            // Если сегмент очень длинный (> 68 символов), делим его по паузе или пунктуации
            QList<WordEntry> curLine;
            int curLen = 0;
            for (int i = 0; i < sw.size(); ++i) {
                const WordEntry &w = sw.at(i);
                const int remaining = sw.size() - i;
                if (!curLine.isEmpty()) {
                    const double pause = qMax(0.0, w.start - curLine.last().end);
                    const QChar lastChar = curLine.last().word.isEmpty()
                        ? QChar() : curLine.last().word.at(curLine.last().word.length() - 1);
                    const bool hasStrong = (lastChar == QLatin1Char('.') || lastChar == QLatin1Char('!')
                                            || lastChar == QLatin1Char('?') || lastChar == QChar(0x2026));
                    const bool hasWeak = (lastChar == QLatin1Char(',') || lastChar == QLatin1Char(';'));
                    const bool canSplit = curLine.size() >= 3 && remaining >= 3;

                    if (canSplit && ((hasStrong && pause > 0.15) || (hasWeak && curLen > 30 && pause > 0.18)
                        || pause > 0.50 || (curLen + w.word.length() + 1 > 68 && pause > 0.15))) {
                        lines.append(curLine);
                        curLine.clear();
                        curLen = 0;
                    }
                }
                curLine.append(w);
                curLen += w.word.length() + 1;
            }
            if (!curLine.isEmpty()) {
                lines.append(curLine);
            }
        };

        for (const WordEntry &w : words) {
            if (currentSeg != -1 && w.segment != currentSeg) {
                flushSeg(segWords);
                segWords.clear();
            }
            currentSeg = w.segment;
            segWords.append(w);
        }
        if (!segWords.isEmpty()) {
            flushSeg(segWords);
        }
    } else {
        // Резервный режим для старых JSON без поля "segment"
        const double gapThreshold = 0.55;
        const int maxChars = 48;

        QList<WordEntry> current;
        int currentChars = 0;

        auto currentLen = [&current]() {
            int len = 0;
            for (const WordEntry &cw : current) {
                len += cw.word.length() + 1;
            }
            return qMax(0, len - 1);
        };

        for (const WordEntry &w : words) {
            if (!current.isEmpty()) {
                const double pause = qMax(0.0, w.start - current.last().end);
                currentChars = currentLen() + w.word.length() + 1;

                const QChar lastChar = current.last().word.isEmpty()
                    ? QChar() : current.last().word.at(current.last().word.length() - 1);
                const bool strongEnd = lastChar == QLatin1Char('.')
                                       || lastChar == QLatin1Char('!')
                                       || lastChar == QLatin1Char('?')
                                       || lastChar == QChar(0x2026);
                const bool weakEnd = lastChar == QLatin1Char(',')
                                     || lastChar == QLatin1Char(';')
                                     || lastChar == QLatin1Char(':');

                const bool breakStrong = strongEnd && pause > 0.15;
                const bool breakWeak = weakEnd && currentChars > 24 && pause > 0.1;
                const bool breakPause = pause > gapThreshold;
                const bool breakLong = currentChars > maxChars;

                if (breakStrong || breakWeak || breakPause || breakLong) {
                    lines.append(current);
                    current.clear();
                    currentChars = 0;
                }
            }
            current.append(w);
        }
        if (!current.isEmpty()) {
            lines.append(current);
        }
    }

    // Фильтрация случайных огрызков и подмножеств слов от бит-лупов
    QList<QList<WordEntry>> filteredLines;
    static const QRegularExpression nonWordRx(QStringLiteral(R"([^\w'])"));
    for (int i = 0; i < lines.size(); ++i) {
        const auto &line = lines.at(i);
        QStringList lineClean;
        for (const auto &w : line) {
            QString c = w.word.toLower();
            c.remove(nonWordRx);
            if (!c.isEmpty()) lineClean.append(c);
        }
        if (lineClean.isEmpty()) continue;

        bool isFragment = false;
        const int startIdx = qMax(0, i - 4);
        const int endIdx = qMin(lines.size(), i + 5);
        for (int j = startIdx; j < endIdx; ++j) {
            if (i == j) continue;
            QStringList otherClean;
            for (const auto &w : lines.at(j)) {
                QString c = w.word.toLower();
                c.remove(nonWordRx);
                if (!c.isEmpty()) otherClean.append(c);
            }
            if (otherClean.size() > lineClean.size()) {
                const QString lineStr = lineClean.join(QLatin1Char(' '));
                const QString otherStr = otherClean.join(QLatin1Char(' '));
                const QSet<QString> lineSet(lineClean.begin(), lineClean.end());
                const QSet<QString> otherSet(otherClean.begin(), otherClean.end());
                if (otherStr.contains(lineStr) || (lineClean.size() <= 2 && otherSet.contains(lineSet))) {
                    isFragment = true;
                    break;
                }
            }
        }
        if (!isFragment) {
            filteredLines.append(line);
        }
    }

    QStringList out;
    for (const QList<WordEntry> &line : filteredLines) {
        if (line.isEmpty()) {
            continue;
        }
        const QString stamp = QStringLiteral("[%1]").arg(formatLrcTime(line.first().start));
        QStringList parts;
        for (const WordEntry &w : line) {
            parts.append(QStringLiteral("<%1>%2").arg(formatLrcTime(w.start), w.word));
        }
        out.append(stamp + QStringLiteral(" ") + parts.join(QStringLiteral(" ")));
    }

    return out.join(QStringLiteral("\n")) + QStringLiteral("\n");
}
