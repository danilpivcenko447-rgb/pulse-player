#include "batchtagmanager.h"
#include "databasemanager.h"
#include "audioplayer.h"

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>
#include <algorithm>

#include <tag.h>
#include <fileref.h>

BatchTagManager::BatchTagManager(QObject *parent)
    : QObject(parent)
{
}

void BatchTagManager::loadLibraryTracks(const QString &filterText)
{
    m_items.clear();
    const QList<TrackRecord> all = DatabaseManager::instance().getAllTracks();
    const QString needle = filterText.trimmed();

    for (const TrackRecord &r : all) {
        if (r.filePath.isEmpty() || !QFile::exists(r.filePath)) {
            continue;
        }
        if (!needle.isEmpty()) {
            const bool match = r.title.contains(needle, Qt::CaseInsensitive)
                || r.artist.contains(needle, Qt::CaseInsensitive)
                || r.album.contains(needle, Qt::CaseInsensitive)
                || r.genre.contains(needle, Qt::CaseInsensitive)
                || r.filePath.contains(needle, Qt::CaseInsensitive);
            if (!match) continue;
        }

        const QFileInfo fi(r.filePath);
        QVariantMap map;
        map[QStringLiteral("selected")] = needle.isEmpty() ? false : true;
        map[QStringLiteral("trackId")] = r.id;
        map[QStringLiteral("filePath")] = r.filePath;
        map[QStringLiteral("fileName")] = fi.fileName();
        map[QStringLiteral("title")] = r.title;
        map[QStringLiteral("artist")] = r.artist;
        map[QStringLiteral("album")] = r.album;
        map[QStringLiteral("genre")] = r.genre;
        map[QStringLiteral("year")] = r.year;
        map[QStringLiteral("trackNumber")] = r.trackNumber;
        map[QStringLiteral("albumArtist")] = r.albumArtist;
        map[QStringLiteral("durationMs")] = r.durationMs;
        map[QStringLiteral("coverCachePath")] = r.coverCachePath;

        map[QStringLiteral("previewTitle")] = r.title;
        map[QStringLiteral("previewArtist")] = r.artist;
        map[QStringLiteral("previewAlbum")] = r.album;
        map[QStringLiteral("previewGenre")] = r.genre;
        map[QStringLiteral("previewYear")] = r.year;
        map[QStringLiteral("previewTrackNumber")] = r.trackNumber;
        map[QStringLiteral("previewPath")] = r.filePath;
        map[QStringLiteral("previewFileName")] = fi.fileName();
        map[QStringLiteral("changed")] = false;
        map[QStringLiteral("conflict")] = false;
        m_items.append(map);
    }

    recalculateCounts();
    emit itemsChanged();
}

void BatchTagManager::loadFilePaths(const QStringList &filePaths)
{
    m_items.clear();
    for (const QString &fp : filePaths) {
        if (fp.isEmpty() || !QFile::exists(fp)) continue;
        const TrackRecord r = DatabaseManager::instance().getTrackByPath(fp);
        const QFileInfo fi(fp);
        QVariantMap map;
        map[QStringLiteral("selected")] = true;
        map[QStringLiteral("trackId")] = r.id;
        map[QStringLiteral("filePath")] = fp;
        map[QStringLiteral("fileName")] = fi.fileName();
        map[QStringLiteral("title")] = r.title.isEmpty() ? fi.completeBaseName() : r.title;
        map[QStringLiteral("artist")] = r.artist;
        map[QStringLiteral("album")] = r.album;
        map[QStringLiteral("genre")] = r.genre;
        map[QStringLiteral("year")] = r.year;
        map[QStringLiteral("trackNumber")] = r.trackNumber;
        map[QStringLiteral("albumArtist")] = r.albumArtist;
        map[QStringLiteral("durationMs")] = r.durationMs;
        map[QStringLiteral("coverCachePath")] = r.coverCachePath;

        map[QStringLiteral("previewTitle")] = map[QStringLiteral("title")];
        map[QStringLiteral("previewArtist")] = r.artist;
        map[QStringLiteral("previewAlbum")] = r.album;
        map[QStringLiteral("previewGenre")] = r.genre;
        map[QStringLiteral("previewYear")] = r.year;
        map[QStringLiteral("previewTrackNumber")] = r.trackNumber;
        map[QStringLiteral("previewPath")] = fp;
        map[QStringLiteral("previewFileName")] = fi.fileName();
        map[QStringLiteral("changed")] = false;
        map[QStringLiteral("conflict")] = false;
        m_items.append(map);
    }
    recalculateCounts();
    emit itemsChanged();
}

void BatchTagManager::toggleSelected(int index)
{
    if (index < 0 || index >= m_items.size()) return;
    QVariantMap row = m_items.at(index).toMap();
    row[QStringLiteral("selected")] = !row.value(QStringLiteral("selected")).toBool();
    m_items[index] = row;
    recalculateCounts();
    emit itemsChanged();
}

void BatchTagManager::setAllSelected(bool selected)
{
    for (int i = 0; i < m_items.size(); ++i) {
        QVariantMap row = m_items.at(i).toMap();
        row[QStringLiteral("selected")] = selected;
        m_items[i] = row;
    }
    recalculateCounts();
    emit itemsChanged();
}

void BatchTagManager::recalculateCounts()
{
    int sel = 0;
    int chg = 0;
    for (const QVariant &v : m_items) {
        const QVariantMap row = v.toMap();
        if (row.value(QStringLiteral("selected")).toBool()) {
            ++sel;
            if (row.value(QStringLiteral("changed")).toBool()) {
                ++chg;
            }
        }
    }
    m_selectedCount = sel;
    m_changedCount = chg;
}

QString BatchTagManager::applyCaseTransform(const QString &text, int caseMode)
{
    if (caseMode == 0 || text.isEmpty()) return text;
    if (caseMode == 1) {
        // Title Case: каждое слово с заглавной буквы
        QString out = text.toLower();
        bool capNext = true;
        for (int i = 0; i < out.size(); ++i) {
            if (out[i].isSpace() || out[i] == QLatin1Char('-') || out[i] == QLatin1Char('(') || out[i] == QLatin1Char('[')) {
                capNext = true;
            } else if (capNext && out[i].isLetter()) {
                out[i] = out[i].toUpper();
                capNext = false;
            } else {
                capNext = false;
            }
        }
        return out;
    }
    if (caseMode == 2) return text.toUpper();
    if (caseMode == 3) return text.toLower();
    return text;
}

QString BatchTagManager::sanitizePathSegment(const QString &raw)
{
    QString s = raw.trimmed();
    s.replace(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|]+")), QStringLiteral("_"));
    while (s.endsWith(QLatin1Char('.')) || s.endsWith(QLatin1Char(' '))) {
        s.chop(1);
    }
    return s.isEmpty() ? QStringLiteral("Unknown") : s;
}

QString BatchTagManager::expandRenameTemplate(const QString &tpl,
                                              const QString &title,
                                              const QString &artist,
                                              const QString &album,
                                              const QString &genre,
                                              int year,
                                              int trackNumber,
                                              const QString &extension)
{
    QString out = tpl.trimmed();
    if (out.isEmpty()) {
        out = QStringLiteral("%track2% - %title%");
    }
    const QString trackStr = trackNumber > 0 ? QString::number(trackNumber) : QStringLiteral("00");
    const QString track2Str = trackNumber > 0 ? QString::number(trackNumber).rightJustified(2, QLatin1Char('0')) : QStringLiteral("00");
    const QString yearStr = year > 0 ? QString::number(year) : QStringLiteral("0000");

    out.replace(QStringLiteral("%title%"), sanitizePathSegment(title));
    out.replace(QStringLiteral("%artist%"), sanitizePathSegment(artist));
    out.replace(QStringLiteral("%album%"), sanitizePathSegment(album));
    out.replace(QStringLiteral("%genre%"), sanitizePathSegment(genre));
    out.replace(QStringLiteral("%year%"), yearStr);
    out.replace(QStringLiteral("%track2%"), track2Str);
    out.replace(QStringLiteral("%track%"), trackStr);

    // Очистка пустых скобок вроде "Album ()"
    out.replace(QRegularExpression(QStringLiteral("\\s*\\(0000\\)")), QString());
    out.replace(QRegularExpression(QStringLiteral("\\\\+")), QStringLiteral("/"));
    out.replace(QRegularExpression(QStringLiteral("/+")), QStringLiteral("/"));
    if (!extension.isEmpty()) {
        out += QStringLiteral(".") + extension;
    }
    return out;
}

bool BatchTagManager::parseFilenameWithTemplate(const QString &baseName,
                                                const QString &tpl,
                                                QString &outTitle,
                                                QString &outArtist,
                                                QString &outAlbum,
                                                QString &outGenre,
                                                int &outYear,
                                                int &outTrack)
{
    if (tpl.trimmed().isEmpty() || baseName.trimmed().isEmpty()) {
        return false;
    }

    // Преобразуем шаблон с токенами в регулярное выражение с именованными группами
    QString regexStr;
    const QString raw = tpl.trimmed();
    int i = 0;
    QStringList tokensFound;
    while (i < raw.size()) {
        bool matchedTok = false;
        const struct { const char *tok; const char *group; const char *pat; } map[] = {
            { "%track2%", "track", "(\\d{1,3})" },
            { "%track%",  "track", "(\\d{1,3})" },
            { "%year%",   "year",  "(\\d{4})" },
            { "%artist%", "artist","(.+?)" },
            { "%album%",  "album", "(.+?)" },
            { "%genre%",  "genre", "(.+?)" },
            { "%title%",  "title", "(.+?)" }
        };
        for (const auto &m : map) {
            const QString tok = QString::fromLatin1(m.tok);
            if (raw.mid(i, tok.size()) == tok) {
                regexStr += QString::fromLatin1(m.pat);
                tokensFound.append(QString::fromLatin1(m.group));
                i += tok.size();
                matchedTok = true;
                break;
            }
        }
        if (!matchedTok) {
            regexStr += QRegularExpression::escape(QString(raw.at(i)));
            ++i;
        }
    }

    if (tokensFound.isEmpty()) {
        return false;
    }

    const QRegularExpression rx(QStringLiteral("^") + regexStr + QStringLiteral("$"));
    const QRegularExpressionMatch match = rx.match(baseName);
    if (!match.hasMatch()) {
        return false;
    }

    for (int g = 0; g < tokensFound.size(); ++g) {
        const QString grp = tokensFound.at(g);
        const QString val = match.captured(g + 1).trimmed();
        if (grp == QLatin1String("title")) outTitle = val;
        else if (grp == QLatin1String("artist")) outArtist = val;
        else if (grp == QLatin1String("album")) outAlbum = val;
        else if (grp == QLatin1String("genre")) outGenre = val;
        else if (grp == QLatin1String("year")) outYear = val.toInt();
        else if (grp == QLatin1String("track")) outTrack = val.toInt();
    }
    return true;
}

void BatchTagManager::computePreview(int mode,
                                     const QString &setArtist,
                                     const QString &setAlbum,
                                     const QString &setGenre,
                                     const QString &setYear,
                                     bool autoTrackNumber,
                                     int titleCaseMode,
                                     const QString &regexField,
                                     const QString &regexPattern,
                                     const QString &regexReplace,
                                     bool useRegex,
                                     bool caseSensitive,
                                     const QString &parseTemplate,
                                     const QString &renameTemplate,
                                     const QUrl &targetRootFolder)
{
    int seqNum = 1;
    QSet<QString> usedTargetPaths;
    const QString rootFolderPath = targetRootFolder.isLocalFile()
        ? QDir::cleanPath(targetRootFolder.toLocalFile())
        : (targetRootFolder.toString().trimmed());

    QRegularExpression rx;
    bool rxValid = false;
    if (!regexPattern.isEmpty() && useRegex) {
        rx = QRegularExpression(
            regexPattern,
            caseSensitive ? QRegularExpression::NoPatternOption : QRegularExpression::CaseInsensitiveOption
        );
        rxValid = rx.isValid();
    }

    for (int i = 0; i < m_items.size(); ++i) {
        QVariantMap row = m_items.at(i).toMap();
        const bool selected = row.value(QStringLiteral("selected")).toBool();
        const QString origPath = row.value(QStringLiteral("filePath")).toString();
        const QFileInfo fi(origPath);

        QString title = row.value(QStringLiteral("title")).toString();
        QString artist = row.value(QStringLiteral("artist")).toString();
        QString album = row.value(QStringLiteral("album")).toString();
        QString genre = row.value(QStringLiteral("genre")).toString();
        int year = row.value(QStringLiteral("year")).toInt();
        int trackNum = row.value(QStringLiteral("trackNumber")).toInt();
        QString newPath = origPath;

        if (selected) {
            if (mode == ModeTagAndRegex) {
                if (!setArtist.trimmed().isEmpty()) artist = setArtist.trimmed();
                if (!setAlbum.trimmed().isEmpty()) album = setAlbum.trimmed();
                if (!setGenre.trimmed().isEmpty()) genre = setGenre.trimmed();
                bool okY = false;
                const int parsedY = setYear.trimmed().toInt(&okY);
                if (okY && parsedY > 0) year = parsedY;
                if (autoTrackNumber) trackNum = seqNum++;

                auto applyRx = [&](const QString &src) -> QString {
                    if (regexPattern.isEmpty()) return src;
                    if (useRegex) {
                        if (!rxValid) return src;
                        QString tmp = src;
                        tmp.replace(rx, regexReplace);
                        return tmp;
                    }
                    QString tmp = src;
                    tmp.replace(regexPattern, regexReplace, caseSensitive ? Qt::CaseSensitive : Qt::CaseInsensitive);
                    return tmp;
                };

                if (regexField == QLatin1String("title") || regexField == QLatin1String("all")) title = applyRx(title);
                if (regexField == QLatin1String("artist") || regexField == QLatin1String("all")) artist = applyRx(artist);
                if (regexField == QLatin1String("album") || regexField == QLatin1String("all")) album = applyRx(album);
                if (regexField == QLatin1String("genre") || regexField == QLatin1String("all")) genre = applyRx(genre);

                if (titleCaseMode > 0) {
                    if (regexField == QLatin1String("title") || regexField == QLatin1String("all")) title = applyCaseTransform(title, titleCaseMode);
                    if (regexField == QLatin1String("artist") || regexField == QLatin1String("all")) artist = applyCaseTransform(artist, titleCaseMode);
                    if (regexField == QLatin1String("album") || regexField == QLatin1String("all")) album = applyCaseTransform(album, titleCaseMode);
                }
            } else if (mode == ModeFilenameToTags) {
                parseFilenameWithTemplate(fi.completeBaseName(), parseTemplate, title, artist, album, genre, year, trackNum);
            } else if (mode == ModeRenameAndSort) {
                const QString relTarget = expandRenameTemplate(
                    renameTemplate, title, artist, album, genre, year, trackNum, fi.suffix()
                );
                const QString baseDir = !rootFolderPath.isEmpty() ? rootFolderPath : fi.absolutePath();
                newPath = QDir::cleanPath(baseDir + QLatin1Char('/') + relTarget);
            }
        }

        const bool tagChanged =
            title != row.value(QStringLiteral("title")).toString()
            || artist != row.value(QStringLiteral("artist")).toString()
            || album != row.value(QStringLiteral("album")).toString()
            || genre != row.value(QStringLiteral("genre")).toString()
            || year != row.value(QStringLiteral("year")).toInt()
            || trackNum != row.value(QStringLiteral("trackNumber")).toInt();
        const bool pathChanged = (QDir::cleanPath(newPath).compare(QDir::cleanPath(origPath), Qt::CaseInsensitive) != 0);

        bool conflict = false;
        if (selected && pathChanged) {
            const QString key = QDir::cleanPath(newPath).toLower();
            if (usedTargetPaths.contains(key) || QFile::exists(newPath)) {
                conflict = true;
            }
            usedTargetPaths.insert(key);
        }

        row[QStringLiteral("previewTitle")] = title;
        row[QStringLiteral("previewArtist")] = artist;
        row[QStringLiteral("previewAlbum")] = album;
        row[QStringLiteral("previewGenre")] = genre;
        row[QStringLiteral("previewYear")] = year;
        row[QStringLiteral("previewTrackNumber")] = trackNum;
        row[QStringLiteral("previewPath")] = newPath;
        row[QStringLiteral("previewFileName")] = QFileInfo(newPath).fileName();
        row[QStringLiteral("changed")] = (tagChanged || pathChanged) && !conflict;
        row[QStringLiteral("conflict")] = conflict;
        m_items[i] = row;
    }

    recalculateCounts();
    if (!regexPattern.isEmpty() && useRegex && !rxValid && mode == ModeTagAndRegex) {
        m_lastStatus = tr("Ошибка в регулярном выражении: %1").arg(rx.errorString());
        emit lastStatusChanged();
    } else if (!m_lastStatus.isEmpty()) {
        m_lastStatus.clear();
        emit lastStatusChanged();
    }
    emit itemsChanged();
}

int BatchTagManager::applyChanges()
{
    int applied = 0;
    int skipped = 0;
    QList<TrackRecord> dbBatch;
    AudioPlayer *player = AudioPlayer::activeInstance();

    for (int i = 0; i < m_items.size(); ++i) {
        QVariantMap row = m_items.at(i).toMap();
        if (!row.value(QStringLiteral("selected")).toBool() || !row.value(QStringLiteral("changed")).toBool()) {
            continue;
        }

        const QString oldPath = row.value(QStringLiteral("filePath")).toString();
        const QString newPath = row.value(QStringLiteral("previewPath")).toString();
        const int trackId = row.value(QStringLiteral("trackId")).toInt();

        const QString newTitle = row.value(QStringLiteral("previewTitle")).toString();
        const QString newArtist = row.value(QStringLiteral("previewArtist")).toString();
        const QString newAlbum = row.value(QStringLiteral("previewAlbum")).toString();
        const QString newGenre = row.value(QStringLiteral("previewGenre")).toString();
        const int newYear = row.value(QStringLiteral("previewYear")).toInt();
        const int newTrackNum = row.value(QStringLiteral("previewTrackNumber")).toInt();

        const bool tagChanged =
            newTitle != row.value(QStringLiteral("title")).toString()
            || newArtist != row.value(QStringLiteral("artist")).toString()
            || newAlbum != row.value(QStringLiteral("album")).toString()
            || newGenre != row.value(QStringLiteral("genre")).toString()
            || newYear != row.value(QStringLiteral("year")).toInt()
            || newTrackNum != row.value(QStringLiteral("trackNumber")).toInt();
        const bool pathChanged = (QDir::cleanPath(newPath).compare(QDir::cleanPath(oldPath), Qt::CaseInsensitive) != 0);

        auto writeTagsLambda = [&]() -> bool {
            const std::wstring widePath = QDir::toNativeSeparators(oldPath).toStdWString();
            TagLib::FileRef ref(widePath.c_str());
            if (ref.isNull() || !ref.tag()) {
                return false;
            }
            TagLib::Tag *t = ref.tag();
            t->setTitle(TagLib::String(newTitle.trimmed().toStdWString()));
            t->setArtist(TagLib::String(newArtist.trimmed().toStdWString()));
            t->setAlbum(TagLib::String(newAlbum.trimmed().toStdWString()));
            t->setGenre(TagLib::String(newGenre.trimmed().toStdWString()));
            t->setYear(newYear > 0 ? newYear : 0);
            t->setTrack(newTrackNum > 0 ? newTrackNum : 0);
            return ref.save();
        };

        bool ok = true;
        if (tagChanged) {
            if (player) {
                ok = player->runWithFileUnlocked(oldPath, writeTagsLambda);
            } else {
                ok = writeTagsLambda();
            }
        }

        QString finalPath = oldPath;
        if (ok && pathChanged) {
            const QFileInfo destInfo(newPath);
            QDir().mkpath(destInfo.absolutePath());
            if (QFile::rename(oldPath, newPath)) {
                finalPath = newPath;
                DatabaseManager::instance().renameTrackFilePath(trackId, oldPath, newPath);
            } else {
                ok = false;
            }
        }

        if (!ok) {
            ++skipped;
            continue;
        }

        const QFileInfo finalInfo(finalPath);
        TrackRecord rec;
        rec.id = trackId;
        rec.filePath = finalPath;
        rec.title = newTitle;
        rec.artist = newArtist;
        rec.album = newAlbum;
        rec.genre = newGenre;
        rec.albumArtist = row.value(QStringLiteral("albumArtist")).toString();
        rec.durationMs = row.value(QStringLiteral("durationMs")).toLongLong();
        rec.trackNumber = newTrackNum;
        rec.year = newYear;
        rec.fileSize = finalInfo.size();
        rec.mtime = finalInfo.lastModified().toSecsSinceEpoch();
        rec.coverCachePath = row.value(QStringLiteral("coverCachePath")).toString();
        dbBatch.append(rec);

        row[QStringLiteral("filePath")] = finalPath;
        row[QStringLiteral("fileName")] = finalInfo.fileName();
        row[QStringLiteral("title")] = newTitle;
        row[QStringLiteral("artist")] = newArtist;
        row[QStringLiteral("album")] = newAlbum;
        row[QStringLiteral("genre")] = newGenre;
        row[QStringLiteral("year")] = newYear;
        row[QStringLiteral("trackNumber")] = newTrackNum;
        row[QStringLiteral("changed")] = false;
        m_items[i] = row;
        ++applied;
    }

    if (!dbBatch.isEmpty()) {
        DatabaseManager::instance().insertOrUpdateTracksBatch(dbBatch, true);
    }

    recalculateCounts();
    m_lastStatus = skipped > 0
        ? tr("Обновлено треков: %1 • Пропущено (ошибка/занято): %2").arg(applied).arg(skipped)
        : tr("Успешно обновлено треков: %1").arg(applied);
    emit lastStatusChanged();
    emit itemsChanged();
    emit batchApplied(applied);
    return applied;
}
