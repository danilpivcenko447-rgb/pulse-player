#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QPainter>
#include <QPixmap>
#include <QIcon>
#include <QFontDatabase>
#include <QDebug>
#include <QLocalServer>
#include <QLocalSocket>
#include <QFile>
#include <QDir>
#include <QStandardPaths>
#include <QNetworkProxyFactory>
#ifdef Q_OS_WIN
#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#include <shlobj.h>
#endif
#include "databasemanager.h"
#include "coverimageprovider.h"
#include "paletteextractor.h"
#include <QQmlContext>
#include "globalkeyfilter.h"
#include "smtcmanager.h"
#include "audioplayer.h"

static QIcon createAppIcon()
{
    QPixmap pixmap(64, 64);
    pixmap.fill(Qt::transparent);
    QPainter p(&pixmap);
    p.setRenderHint(QPainter::Antialiasing);

    // Закруглённая фиолетовая подложка в стиле PixelPlayer
    p.setBrush(QColor(QStringLiteral("#8A70D6")));
    p.setPen(QPen(QColor(QStringLiteral("#AA91F0")), 2));
    p.drawRoundedRect(2, 2, 60, 60, 16, 16);

    // Белая музыкальная нота
    p.setBrush(Qt::white);
    p.setPen(Qt::NoPen);
    p.drawEllipse(16, 36, 12, 10);
    p.drawEllipse(36, 30, 12, 10);
    p.drawRect(25, 16, 3, 25);
    p.drawRect(45, 10, 3, 25);

    QPolygon beam;
    beam << QPoint(25, 16) << QPoint(48, 10) << QPoint(48, 16) << QPoint(25, 22);
    p.drawPolygon(beam);

    return QIcon(pixmap);
}

int main(int argc, char *argv[])
{
    // Отладочный лог пишем в AppLocalData (%LOCALAPPDATA%/Pulse), чтобы не засорять папку установки dist
    static const QByteArray logFilePathUtf8 = []() {
        const QString baseDir = QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation) + QStringLiteral("/Pulse");
        QDir().mkpath(baseDir);
        const QString logPath = baseDir + QStringLiteral("/pulse_debug.log");
        // Ограничиваем размер лога при старте (не более 2 МБ)
        QFileInfo fi(logPath);
        if (fi.exists() && fi.size() > 2 * 1024 * 1024) {
            QFile::remove(logPath);
        }
        return logPath.toUtf8();
    }();
    qInstallMessageHandler([](QtMsgType type, const QMessageLogContext &context, const QString &msg) {
        Q_UNUSED(context);
        FILE *f = fopen(logFilePathUtf8.constData(), "a");
        if (f) {
            fprintf(f, "[%d] %s\n", (int)type, msg.toUtf8().constData());
            fclose(f);
        }
    });

#ifdef Q_OS_WIN
    // Явная регистрация AppUserModelID для корректного отображения иконки на панели задач Windows
    SetCurrentProcessExplicitAppUserModelID(L"Pulse.MusicPlayer.Desktop");
    // Оповещаем оболочку Windows об обновлении иконок
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST, nullptr, nullptr);
#endif

    // Предотвращение искажения масштаба и размытия на экранах с дробным масштабированием Windows (125%, 150%)
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);

    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationDisplayName(QStringLiteral("Pulse"));
    // Подхватываем системный прокси Windows (VPN / Clash и др.) для всех сетевых запросов
    QNetworkProxyFactory::setUseSystemConfiguration(true);

    // ================== SINGLE INSTANCE: ГАРАНТИЯ ОДНОГО ЭКЗЕМПЛЯРА ==================
    // Сбор файлов из аргументов командной строки (ассоциация файлов, "Открыть с помощью", drag-n-drop на exe)
    QStringList filesToOpen;
    const QStringList args = app.arguments();
    for (int i = 1; i < args.size(); ++i) {
        const QString arg = args.at(i);
        if (!arg.startsWith(QLatin1Char('-')) && (QFile::exists(arg) || arg.startsWith(QLatin1String("file:")))) {
            filesToOpen.append(arg);
        }
    }

    const QString serverName = QStringLiteral("MusicPlayerSingleInstanceServer");

#ifdef Q_OS_WIN
    // Атомарный мьютекс Windows на уровне ядра ОС.
    // Исключает запуск дублирующих процессов плеера даже при одновременном запуске нескольких файлов.
    HANDLE hSingleMutex = CreateMutexW(nullptr, FALSE, L"Pulse_MusicPlayer_SingleInstance_Mutex_v1");
    bool alreadyRunning = false;
    if (hSingleMutex) {
        DWORD waitRes = WaitForSingleObject(hSingleMutex, 0);
        if (waitRes == WAIT_TIMEOUT) {
            alreadyRunning = true;
        }
    }

    if (alreadyRunning) {
        // Разрешаем первому экземпляру перехватить фокус и стать активным окном
        AllowSetForegroundWindow(ASFW_ANY);

        // Пытаемся передать команду активации и список файлов первому экземпляру через IPC сокет
        QLocalSocket singleCheckSocket;
        bool connected = false;
        for (int attempt = 0; attempt < 8; ++attempt) {
            singleCheckSocket.connectToServer(serverName);
            if (singleCheckSocket.waitForConnected(200)) {
                connected = true;
                break;
            }
            Sleep(80);
        }

        if (connected) {
            QByteArray cmd = "ACTIVATE\n";
            for (const QString &f : filesToOpen) {
                cmd += "OPEN:" + f.toUtf8() + "\n";
            }
            singleCheckSocket.write(cmd);
            singleCheckSocket.flush();
            singleCheckSocket.waitForBytesWritten(1000);
            singleCheckSocket.waitForReadyRead(1000);
            singleCheckSocket.disconnectFromServer();
        } else {
            // Резервный поиск окна через Win32 API, если сокет не успел ответить
            HWND hwnd = FindWindowW(nullptr, L"Music Player");
            if (!hwnd) {
                hwnd = FindWindowW(L"Qt6QWindowIcon", nullptr);
            }
            if (hwnd) {
                if (IsIconic(hwnd)) {
                    ShowWindow(hwnd, SW_RESTORE);
                } else {
                    ShowWindow(hwnd, SW_SHOW);
                }
                SetForegroundWindow(hwnd);
            }
        }

        // Второй экземпляр гарантированно завершается — никаких лишних иконок в трее
        if (hSingleMutex) {
            CloseHandle(hSingleMutex);
        }
        return 0;
    }
#endif

    // Первичный экземпляр: настраиваем локальный сервер для приёма команд от будущих запусков
    QLocalServer::removeServer(serverName);
    QLocalServer singleInstanceServer;
    if (!singleInstanceServer.listen(serverName)) {
        QLocalServer::removeServer(serverName);
        singleInstanceServer.listen(serverName);
    }

    // Установка иконки приложения (для окна и панели задач)
    QIcon appIcon(QStringLiteral(":/qt/qml/MusicPlayer/resources/icon.ico"));
    if (appIcon.isNull() || appIcon.availableSizes().isEmpty()) {
        appIcon = QIcon(QStringLiteral("resources/icon.ico"));
    }
    if (appIcon.isNull() || appIcon.availableSizes().isEmpty()) {
        appIcon = QIcon(QStringLiteral(":/qt/qml/MusicPlayer/resources/icon.png"));
    }
    if (appIcon.isNull() || appIcon.availableSizes().isEmpty()) {
        appIcon = QIcon(QStringLiteral("resources/icon.png"));
    }
    if (appIcon.isNull() || appIcon.availableSizes().isEmpty()) {
        appIcon = QIcon(QStringLiteral("resources/app_icon.png"));
    }
    if (appIcon.isNull() || appIcon.availableSizes().isEmpty()) {
        appIcon = createAppIcon();
    }
    app.setWindowIcon(appIcon);

    // Установка единого системного шрифта Segoe UI для всего интерфейса
    QFont defaultAppFont(QStringLiteral("Segoe UI"));
    defaultAppFont.setStyleHint(QFont::SansSerif);
    app.setFont(defaultAppFont);

    // ================== РЕГИСТРАЦИЯ АКЦИДЕНТНОГО ШРИФТА TT ESPINA ==================
    int fontRegularId = QFontDatabase::addApplicationFont(QStringLiteral(":/qt/qml/MusicPlayer/resources/fonts/TTEspina-Regular.ttf"));
    if (fontRegularId == -1) {
        fontRegularId = QFontDatabase::addApplicationFont(QStringLiteral("resources/fonts/TTEspina-Regular.ttf"));
    }
    int fontBoldId = QFontDatabase::addApplicationFont(QStringLiteral(":/qt/qml/MusicPlayer/resources/fonts/TTEspina-Bold.ttf"));
    if (fontBoldId == -1) {
        fontBoldId = QFontDatabase::addApplicationFont(QStringLiteral("resources/fonts/TTEspina-Bold.ttf"));
    }
    int fontDemiBoldId = QFontDatabase::addApplicationFont(QStringLiteral(":/qt/qml/MusicPlayer/resources/fonts/TTEspina-DemiBold.ttf"));
    if (fontDemiBoldId == -1) {
        fontDemiBoldId = QFontDatabase::addApplicationFont(QStringLiteral("resources/fonts/TTEspina-DemiBold.ttf"));
    }
    if (fontRegularId != -1) {
        const QStringList families = QFontDatabase::applicationFontFamilies(fontRegularId);
        qInfo() << "Акцидентный шрифт TT Espina успешно зарегистрирован:" << families;
    }

    QCoreApplication::setOrganizationName(QStringLiteral("MusicPlayer"));
    QCoreApplication::setApplicationName(QStringLiteral("MusicPlayer"));

    // Закрытие приложения при закрытии последнего окна
    app.setQuitOnLastWindowClosed(true);

    // При завершении работы приложения: закрываем сервер, сокет и освобождаем мьютекс
    QObject::connect(&app, &QGuiApplication::aboutToQuit, [&singleInstanceServer, serverName
#ifdef Q_OS_WIN
        , hSingleMutex
#endif
    ]() {
        qInfo() << "aboutToQuit triggered!";
        if (singleInstanceServer.isListening()) {
            singleInstanceServer.close();
        }
        QLocalServer::removeServer(serverName);
#ifdef Q_OS_WIN
        if (hSingleMutex) {
            CloseHandle(hSingleMutex);
        }
#endif
    });

    // Инициализация менеджера динамической палитры Material 3
    auto *palette = PaletteExtractor::instance();
    if (!palette) {
        palette = new PaletteExtractor(&app);
    }

    // Инициализация базы данных SQLite
    if (!DatabaseManager::instance().init()) {
        qWarning("Failed to initialize SQLite database!");
    } else {
        palette->setCoverCacheDirectory(DatabaseManager::instance().coverCacheDirectory());
    }

    // Устанавливаем базовый стиль элементов управления для единообразного рендеринга
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QQmlApplicationEngine engine;

    // Гарантируем закрытие приложения при вызове Qt.quit() из QML
    QObject::connect(&engine, &QQmlApplicationEngine::quit, &app, &QGuiApplication::quit, Qt::QueuedConnection);

    // Регистрация провайдера миниатюр обложек из кэша
    engine.addImageProvider(QStringLiteral("covers"), new CoverImageProvider());

    // Завершаем работу с кодом ошибки, если корневой QML-объект не удалось создать
    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        [](const QUrl &url) {
            qCritical() << "Failed to load QML from" << url;
            QCoreApplication::exit(-1);
        },
        Qt::QueuedConnection
    );

    // Глобальный фильтр хоткеев (Ctrl+F, Ctrl+P, Ctrl+L, Ctrl+D) для любой раскладки (RU/EN)
    auto *keyFilter = new GlobalKeyFilter(&app);
    app.installEventFilter(keyFilter);
    engine.rootContext()->setContextProperty(QStringLiteral("globalKeyFilter"), keyFilter);

    // В Qt 6.5+ модуль загружается по имени модуля и имени компонента.
    // Движок автоматически обращается к qmldir и находит qml/Main.qml.
    engine.loadFromModule("MusicPlayer", "Main");

    // Явно назначаем иконку главному окну QQuickWindow для заголовка и панели задач Windows
    for (auto *obj : engine.rootObjects()) {
        if (auto *window = qobject_cast<QQuickWindow*>(obj)) {
            window->setIcon(appIcon);
            window->show();
        }
    }

    // При поступлении команды от повторного запуска активируем и поднимаем главное окно, и открываем переданные треки
    QObject::connect(&singleInstanceServer, &QLocalServer::newConnection, [&singleInstanceServer, &engine]() {
        while (QLocalSocket *client = singleInstanceServer.nextPendingConnection()) {
            QObject::connect(client, &QLocalSocket::readyRead, [client, &engine]() {
                const QString msg = QString::fromUtf8(client->readAll());
                const QStringList lines = msg.split(QLatin1Char('\n'), Qt::SkipEmptyParts);
                for (const QString &line : lines) {
                    if (line == QLatin1String("ACTIVATE")) {
                        for (auto *obj : engine.rootObjects()) {
                            if (auto *window = qobject_cast<QQuickWindow*>(obj)) {
                                window->setVisible(true);
                                if (window->visibility() == QWindow::Minimized) {
                                    window->showNormal();
                                } else {
                                    window->show();
                                }
                                window->raise();
                                window->requestActivate();
#ifdef Q_OS_WIN
                                HWND hwnd = reinterpret_cast<HWND>(window->winId());
                                if (hwnd) {
                                    if (IsIconic(hwnd)) {
                                        ShowWindow(hwnd, SW_RESTORE);
                                    } else {
                                        ShowWindow(hwnd, SW_SHOW);
                                    }
                                    SetForegroundWindow(hwnd);
                                }
#endif
                                break;
                            }
                        }
                    } else if (line.startsWith(QLatin1String("OPEN:"))) {
                        const QString filePath = line.mid(5).trimmed();
                        if (!filePath.isEmpty()) {
                            for (auto *obj : engine.rootObjects()) {
                                if (auto *window = qobject_cast<QQuickWindow*>(obj)) {
                                    window->setVisible(true);
                                    if (window->visibility() == QWindow::Minimized) {
                                        window->showNormal();
                                    } else {
                                        window->show();
                                    }
                                    window->raise();
                                    window->requestActivate();
#ifdef Q_OS_WIN
                                    HWND hwnd = reinterpret_cast<HWND>(window->winId());
                                    if (hwnd) {
                                        if (IsIconic(hwnd)) {
                                            ShowWindow(hwnd, SW_RESTORE);
                                        } else {
                                            ShowWindow(hwnd, SW_SHOW);
                                        }
                                        SetForegroundWindow(hwnd);
                                    }
#endif
                                }
                                auto *player = obj->findChild<AudioPlayer*>("audioPlayer");
                                if (player) {
                                    player->openFile(QUrl::fromLocalFile(filePath));
                                    break;
                                }
                            }
                        }
                    } else if (line == QLatin1String("NOWPLAYING") || line == QLatin1String("TOGGLE_NOWPLAYING")) {
                        for (auto *obj : engine.rootObjects()) {
                            QMetaObject::invokeMethod(obj, "toggleNowPlaying");
                        }
                    }
                }
                client->write("ACK\n");
                client->flush();
            });
            QObject::connect(client, &QLocalSocket::disconnected, client, &QObject::deleteLater);
        }
    });

    // Если файлы были переданы при первом запуске приложения
    if (!filesToOpen.isEmpty()) {
        const QString firstFile = filesToOpen.first();
        for (auto *obj : engine.rootObjects()) {
            auto *player = obj->findChild<AudioPlayer*>("audioPlayer");
            if (player) {
                player->openFile(QUrl::fromLocalFile(firstFile));
                break;
            }
        }
    }

    const int exitCode = app.exec();

#ifdef Q_OS_WIN
    // Гарантируем полное завершение процесса Windows без висящих фоновых потоков в диспетчере
    ::ExitProcess(static_cast<UINT>(exitCode));
#else
    return exitCode;
#endif
}
