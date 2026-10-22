#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QPainter>
#include <QPixmap>
#include <QIcon>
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

    QCoreApplication::setOrganizationName(QStringLiteral("MusicPlayer"));
    QCoreApplication::setApplicationName(QStringLiteral("MusicPlayer"));

    // Инициализация менеджера динамической палитры Material 3
    auto *palette = PaletteExtractor::instance();
    if (!palette) {
        palette = new PaletteExtractor(&app);
    }

    // Инициализация базы данных SQLite
    if (!DatabaseManager::instance().init()) {
        qWarning("Failed to initialize SQLite database!");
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
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection
    );

    // В Qt 6.5+ модуль загружается по имени модуля и имени компонента.
    // Движок автоматически обращается к qmldir и находит qml/Main.qml.
    engine.loadFromModule("MusicPlayer", "Main");

    // Явно назначаем иконку главному окну QQuickWindow для заголовка и панели задач Windows
    for (auto *obj : engine.rootObjects()) {
        if (auto *window = qobject_cast<QQuickWindow*>(obj)) {
            window->setIcon(appIcon);
        }
    }

    return app.exec();
}
