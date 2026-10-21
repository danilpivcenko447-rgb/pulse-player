#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQuickStyle>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);

    // Устанавливаем базовый стиль элементов управления для единообразного рендеринга
    QQuickStyle::setStyle(QStringLiteral("Basic"));

    QQmlApplicationEngine engine;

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
