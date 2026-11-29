#include "globalkeyfilter.h"
#include <QGuiApplication>
#include <QDateTime>
#include <QDebug>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

GlobalKeyFilter::GlobalKeyFilter(QObject *parent)
    : QObject(parent)
{
    if (qApp) {
        qApp->installNativeEventFilter(this);
    }
}

GlobalKeyFilter::~GlobalKeyFilter()
{
    if (qApp) {
        qApp->removeNativeEventFilter(this);
    }
}

void GlobalKeyFilter::triggerBack()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    // Короткий антидребезг 45мс отсекает дубль WM_XBUTTONDOWN+APPCOMMAND, но не глотает быстрые двойные нажатия
    if (now - m_lastBackTime < 45) return;
    m_lastBackTime = now;
    qInfo() << "GlobalKeyFilter: triggerBack()";
    emit navigateBackRequested();
}

void GlobalKeyFilter::triggerForward()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (now - m_lastForwardTime < 45) return;
    m_lastForwardTime = now;
    qInfo() << "GlobalKeyFilter: triggerForward()";
    emit navigateForwardRequested();
}

bool GlobalKeyFilter::nativeEventFilter(const QByteArray &eventType, void *message, qintptr *result)
{
#ifdef Q_OS_WIN
    if (eventType == "windows_generic_MSG" || eventType == "windows_dispatcher_MSG") {
        MSG *msg = static_cast<MSG*>(message);
        if (msg->message == WM_XBUTTONDOWN || msg->message == WM_NCXBUTTONDOWN
            || msg->message == WM_XBUTTONDBLCLK || msg->message == WM_NCXBUTTONDBLCLK) {
            WORD btn = HIWORD(msg->wParam);
            if (btn == XBUTTON1) {
                triggerBack();
                if (result) *result = 1;
                return true;
            } else if (btn == XBUTTON2) {
                triggerForward();
                if (result) *result = 1;
                return true;
            }
        } else if (msg->message == WM_XBUTTONUP || msg->message == WM_NCXBUTTONUP) {
            // Поглощаем отпускание кнопки для исключения дублирования
            if (result) *result = 1;
            return true;
        } else if (msg->message == WM_APPCOMMAND) {
            WORD cmd = GET_APPCOMMAND_LPARAM(msg->lParam);
            if (cmd == APPCOMMAND_BROWSER_BACKWARD) {
                triggerBack();
                if (result) *result = 1;
                return true;
            } else if (cmd == APPCOMMAND_BROWSER_FORWARD) {
                triggerForward();
                if (result) *result = 1;
                return true;
            }
        }
    }
#endif
    Q_UNUSED(result);
    return false;
}

bool GlobalKeyFilter::eventFilter(QObject *watched, QEvent *event)
{
    // 1. Боковые кнопки мыши (XButton1 / XButton2 / Qt::BackButton / Qt::ForwardButton)
    // Реагируем строго на нажатие (Press / DblClick), а MouseButtonRelease поглощаем
    if (event->type() == QEvent::MouseButtonPress || event->type() == QEvent::MouseButtonDblClick) {
        auto *mouseEvent = static_cast<QMouseEvent*>(event);
        const auto btn = mouseEvent->button();
        if (btn == Qt::BackButton || btn == Qt::ExtraButton1) {
            triggerBack();
            mouseEvent->accept();
            return true;
        } else if (btn == Qt::ForwardButton || btn == Qt::ExtraButton2) {
            triggerForward();
            mouseEvent->accept();
            return true;
        }
    } else if (event->type() == QEvent::MouseButtonRelease) {
        auto *mouseEvent = static_cast<QMouseEvent*>(event);
        const auto btn = mouseEvent->button();
        if (btn == Qt::BackButton || btn == Qt::ExtraButton1 || btn == Qt::ForwardButton || btn == Qt::ExtraButton2) {
            mouseEvent->accept();
            return true;
        }
    }

    // 2. Отслеживаем KeyPress для хоткеев и клавиатурной навигации
    if (event->type() == QEvent::KeyPress) {
        auto *keyEvent = static_cast<QKeyEvent*>(event);
        const auto mods = keyEvent->modifiers();
        const int key = keyEvent->key();

        // Клавиши браузерной навигации Back / Forward
        if (key == Qt::Key_Back || (mods == Qt::AltModifier && key == Qt::Key_Left)) {
            triggerBack();
            keyEvent->accept();
            return true;
        }
        if (key == Qt::Key_Forward || (mods == Qt::AltModifier && key == Qt::Key_Right)) {
            triggerForward();
            keyEvent->accept();
            return true;
        }

        // Проверяем: зажат только Ctrl (без Alt и Shift)
        if ((mods & Qt::ControlModifier) && !(mods & Qt::AltModifier) && !(mods & Qt::ShiftModifier)) {
            const quint32 vkey = keyEvent->nativeVirtualKey();
            const int keyVal = keyEvent->key();

            // 0x46 = клавиша F (на русской раскладке — буква А)
            // 0x50 = клавиша P (на русской раскладке — буква З)
            if (vkey == 0x46 || vkey == 0x50 || keyVal == Qt::Key_F || keyVal == Qt::Key_P) {
                emit spotlightRequested();
                keyEvent->accept();
                return true;
            }

            // 0x4C = клавиша L (на русской раскладке — буква Д)
            // 0x44 = клавиша D (на русской раскладке — буква В)
            if (vkey == 0x4C || vkey == 0x44 || keyVal == Qt::Key_L || keyVal == Qt::Key_D) {
                emit favoriteRequested();
                keyEvent->accept();
                return true;
            }

            // 0x53 = клавиша S (на русской раскладке — буква Ы)
            if (vkey == 0x53 || keyVal == Qt::Key_S) {
                emit shuffleRequested();
                keyEvent->accept();
                return true;
            }
        }
    }

    return QObject::eventFilter(watched, event);
}
