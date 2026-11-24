#pragma once

#include <QObject>
#include <QEvent>
#include <QKeyEvent>
#include <QMouseEvent>
#include <QAbstractNativeEventFilter>

// Глобальный перехватчик сочетаний клавиш и мыши на уровне QGuiApplication.
// Гарантирует срабатывание Ctrl+F / Ctrl+P и Ctrl+L / Ctrl+D на ЛЮБОЙ раскладке,
// а также надёжный перехват боковых кнопок мыши (Back/Forward, XButton1/XButton2, WM_APPCOMMAND).
class GlobalKeyFilter : public QObject, public QAbstractNativeEventFilter {
    Q_OBJECT

public:
    explicit GlobalKeyFilter(QObject *parent = nullptr);
    ~GlobalKeyFilter() override;

signals:
    void spotlightRequested();
    void favoriteRequested();
    void shuffleRequested();
    void navigateBackRequested();
    void navigateForwardRequested();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;
    bool nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result) override;

private:
    void triggerBack();
    void triggerForward();

    qint64 m_lastBackTime = 0;
    qint64 m_lastForwardTime = 0;
};
