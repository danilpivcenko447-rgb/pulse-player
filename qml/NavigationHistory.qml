import QtQuick

QtObject {
    id: root

    // Стек назад, стек вперёд и текущий элемент навигации
    property var backStack: []
    property var forwardStack: []
    property var current: null

    // Флаг фазы восстановления состояния: пока true, навигация не записывается в историю
    property bool isRestoring: false

    // Максимальная глубина истории (по правилам — 50 элементов)
    property int maxHistory: 50

    // Доступность переходов по истории
    readonly property bool canGoBack: backStack.length > 0
    readonly property bool canGoForward: forwardStack.length > 0

    // Сигнал восстановления состояния для применения в Main.qml
    signal applyRequested(var targetItem)

    // Проверка эквивалентности двух состояний навигации (для исключения дубликатов подряд)
    function isEqual(a, b) {
        if (!a || !b) return false;
        if (a.page !== b.page) return false;

        var pA = a.params || {};
        var pB = b.params || {};

        if ((pA.section !== undefined ? pA.section : -1) !== (pB.section !== undefined ? pB.section : -1)) return false;
        if ((pA.albumId || -1) !== (pB.albumId || -1)) return false;
        if ((pA.artistId || -1) !== (pB.artistId || -1)) return false;
        if ((pA.playlistId || -1) !== (pB.playlistId || -1)) return false;
        if ((pA.searchText || "") !== (pB.searchText || "")) return false;

        return true;
    }

    // Инициализация начальной страницы (например, Главная при старте)
    function init(page, params, scrollY) {
        current = {
            page: page,
            params: params ? Object.assign({}, params) : {},
            scrollY: scrollY || 0
        };
        backStack = [];
        forwardStack = [];
        printDebug("INIT", current);
    }

    // Переход на страницу: проверяет дубли, пишет current в backStack, очищает forwardStack
    function navigate(page, params, currentScrollY) {
        if (isRestoring) return;

        var newItem = {
            page: page,
            params: params ? Object.assign({}, params) : {},
            scrollY: 0
        };

        // Если страница и параметры совпадают с текущими — не плодим дубликатов
        if (current && isEqual(current, newItem)) {
            return;
        }

        if (current) {
            current.scrollY = currentScrollY || 0;
            var b = backStack.slice();
            b.push(current);
            if (b.length > maxHistory) {
                b.shift();
            }
            backStack = b;
        }

        // Любой новый переход сбрасывает стек «Вперёд»
        forwardStack = [];
        current = newItem;
        printDebug("NAVIGATE", current);
    }

    // Переход Назад по истории
    function back(currentScrollY) {
        if (backStack.length === 0) return false;

        if (current) {
            current.scrollY = currentScrollY || 0;
            var f = forwardStack.slice();
            f.push(current);
            if (f.length > maxHistory) {
                f.shift();
            }
            forwardStack = f;
        }

        var b = backStack.slice();
        var prevItem = b.pop();
        backStack = b;
        current = prevItem;
        printDebug("BACK", current);

        isRestoring = true;
        try {
            applyRequested(current);
        } finally {
            Qt.callLater(function() {
                isRestoring = false;
            });
        }
        return true;
    }

    // Переход Вперёд по истории
    function forward(currentScrollY) {
        if (forwardStack.length === 0) return false;

        if (current) {
            current.scrollY = currentScrollY || 0;
            var b = backStack.slice();
            b.push(current);
            if (b.length > maxHistory) {
                b.shift();
            }
            backStack = b;
        }

        var f = forwardStack.slice();
        var nextItem = f.pop();
        forwardStack = f;
        current = nextItem;
        printDebug("FORWARD", current);

        isRestoring = true;
        try {
            applyRequested(current);
        } finally {
            Qt.callLater(function() {
                isRestoring = false;
            });
        }
        return true;
    }

    // Отладочный вывод содержимого стеков
    function printDebug(action, item) {
        var str = "[NavigationHistory] " + action + " -> page: " + (item ? item.page : "null")
            + " | backStack: " + backStack.length
            + " | forwardStack: " + forwardStack.length;
        if (item && item.params) {
            if (item.params.section !== undefined) str += " | sec: " + item.params.section;
            if (item.params.albumId && item.params.albumId > 0) str += " | albumId: " + item.params.albumId;
            if (item.params.artistId && item.params.artistId > 0) str += " | artistId: " + item.params.artistId;
            if (item.params.playlistId && item.params.playlistId > 0) str += " | playlistId: " + item.params.playlistId;
            if (item.params.searchText) str += " | query: '" + item.params.searchText + "'";
        }
        console.log(str);
    }
}
