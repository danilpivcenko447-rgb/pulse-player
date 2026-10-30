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
#ifdef Q_OS_WIN
#include <windows.h>
#include <shellapi.h>
#include <shobjidl.h>
#endif
#include "databasemanager.h"
#include "coverimageprovider.h"
#include "paletteextractor.h"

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
#ifdef Q_OS_WIN
    // Явная регистрация AppUserModelID для корректного отображения иконки на панели задач Windows
    SetCurrentProcessExplicitAppUserModelID(L"MusicPlayer.DesktopApp");
#endif

    // Предотвращение искажения масштаба и размытия на экранах с дробным масштабированием Windows (125%, 150%)
    QGuiApplication::setHighDpiScaleFactorRoundingPolicy(Qt::HighDpiScaleFactorRoundingPolicy::PassThrough);

    QGuiApplication app(argc, argv);
    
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

    // ================== SINGLE INSTANCE: ПРОВЕРКА И СЕРВЕР ==================
    const QString serverName = QStringLiteral("MusicPlayerSingleInstanceServer");
    QLocalSocket singleCheckSocket;
    singleCheckSocket.connectToServer(serverName);

    // Пытаемся подключиться к уже запущенному экземпляру
    if (singleCheckSocket.waitForConnected(1000)) {
        // Отправляем команду на активацию существующего окна
        singleCheckSocket.write("ACTIVATE\n");
        singleCheckSocket.flush();

        // Ожидаем подтверждения от первого экземпляра до 1.5 секунд
        if (singleCheckSocket.waitForReadyRead(1500)) {
            const QByteArray resp = singleCheckSocket.readAll();
            if (resp.contains("ACK")) {
                // Первый экземпляр жив и активирован. Завершаем работу второго экземпляра
                return 0;
            }
        }
        // Если первый экземпляр не ответил за 1-2 секунды — считаем его зависшим
        qWarning("Первый экземпляр плеера не отвечает на сигнал активации за 1.5 секунды. Считаем его зависшим.");
        singleCheckSocket.abort();
    }

    // Удаляем устаревший сокет зависшего или аварийно закрытого экземпляра
    QLocalServer::removeServer(serverName);

    QLocalServer singleInstanceServer;
    if (!singleInstanceServer.listen(serverName)) {
        QLocalServer::removeServer(serverName);
        singleInstanceServer.listen(serverName);
    }

    // Закрытие приложения при закрытии последнего окна
    app.setQuitOnLastWindowClosed(true);

    // При завершении работы приложения: закрываем сервер и удаляем файл сокета
    QObject::connect(&app, &QGuiApplication::aboutToQuit, [&singleInstanceServer, serverName]() {
        qInfo() << "aboutToQuit triggered!";
        if (singleInstanceServer.isListening()) {
            singleInstanceServer.close();
        }
        QLocalServer::removeServer(serverName);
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

    // При поступлении команды от повторного запуска активируем и поднимаем главное окно
    QObject::connect(&singleInstanceServer, &QLocalServer::newConnection, [&singleInstanceServer, &engine]() {
        while (QLocalSocket *client = singleInstanceServer.nextPendingConnection()) {
            QObject::connect(client, &QLocalSocket::readyRead, [client, &engine]() {
                const QByteArray msg = client->readAll();
                if (msg.contains("ACTIVATE")) {
                    for (auto *obj : engine.rootObjects()) {
                        if (auto *window = qobject_cast<QQuickWindow*>(obj)) {
                            window->show();
                            window->raise();
                            window->requestActivate();
                            break;
                        }
                    }
                    client->write("ACK\n");
                    client->flush();
                }
            });
            QObject::connect(client, &QLocalSocket::disconnected, client, &QObject::deleteLater);
        }
    });

    return app.exec();
}
