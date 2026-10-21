#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickStyle>
#include "databasemanager.h"
#include "coverimageprovider.h"

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);

    QCoreApplication::setOrganizationName(QStringLiteral("MusicPlayer"));
    QCoreApplication::setApplicationName(QStringLiteral("MusicPlayer"));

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

    return app.exec();
}
