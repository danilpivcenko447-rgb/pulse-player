import QtQuick

QtObject {
    id: root

    // Стек назад, стек вперёд и текущий элемент навигации
    property var backStack: []
    property var forwardStack: []
    property var current: null

    // Флаг фазы восстановления состояния: пока true, навигация не записывается в историю
    property bool isRestoring: false

    // Максимальная глубина истории (50 элементов)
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
        if ((pA.albumId !== undefined ? pA.albumId : -1) !== (pB.albumId !== undefined ? pB.albumId : -1)) return false;
        if ((pA.artistId !== undefined ? pA.artistId : -1) !== (pB.artistId !== undefined ? pB.artistId : -1)) return false;
        if ((pA.playlistId !== undefined ? pA.playlistId : -1) !== (pB.playlistId !== undefined ? pB.playlistId : -1)) return false;
        if ((pA.searchText || "") !== (pB.searchText || "")) return false;
        if ((pA.spotifyTab !== undefined ? pA.spotifyTab : -1) !== (pB.spotifyTab !== undefined ? pB.spotifyTab : -1)) return false;
        if ((pA.settingsCategory !== undefined ? pA.settingsCategory : -1) !== (pB.settingsCategory !== undefined ? pB.settingsCategory : -1)) return false;
        if ((pA.artistTab || "") !== (pB.artistTab || "")) return false;
        if ((pA.smartFilter || "all") !== (pB.smartFilter || "all")) return false;
        if ((pA.statsPeriod !== undefined ? pA.statsPeriod : -1) !== (pB.statsPeriod !== undefined ? pB.statsPeriod : -1)) return false;
        if ((pA.statsTopTab !== undefined ? pA.statsTopTab : -1) !== (pB.statsTopTab !== undefined ? pB.statsTopTab : -1)) return false;
        if (!!pA.nowPlaying !== !!pB.nowPlaying) return false;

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
    }

    // Переход на страницу: проверяет дубли, пишет current в backStack, очищает forwardStack
    function navigate(page, params, currentScrollY) {
        if (isRestoring) return;

        var newItem = {
            page: page,
            params: params ? Object.assign({}, params) : {},
            scrollY: 0
        };

        // Если страница и параметры совпадают с текущими — ничего не делаем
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
    }

    // Обновление поискового запроса на лету (по мере ввода не плодит записи по буквам)
    function updateSearchQuery(section, sectionName, searchText, currentScrollY) {
        if (isRestoring) return;

        var trimmed = (searchText || "").trim();
        if (trimmed.length > 0) {
            if (current && current.page === "search" && current.params && current.params.section === section) {
                current.params.searchText = searchText;
            } else {
                navigate("search", {
                    section: section,
                    sectionName: sectionName,
                    searchText: searchText
                }, currentScrollY);
            }
        } else {
            if (current && current.page === "search") {
                var basePage = (current.params && current.params.sectionName) ? current.params.sectionName : sectionName;
                var baseSec = (current.params && current.params.section !== undefined) ? current.params.section : section;
                if (backStack.length > 0) {
                    var top = backStack[backStack.length - 1];
                    if (top.page === basePage && (!top.params || !top.params.searchText)) {
                        var b = backStack.slice();
                        current = b.pop();
                        backStack = b;
                        forwardStack = [];
                        return;
                    }
                }
                current = {
                    page: basePage,
                    params: { section: baseSec, searchText: "" },
                    scrollY: 0
                };
                forwardStack = [];
            }
        }
    }

    // Обновление вспомогательного параметра текущего элемента (вкладка и т.д.) без записи в историю
    function updateCurrentParam(key, value) {
        if (isRestoring || !current) return;
        if (!current.params) current.params = {};
        current.params[key] = value;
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

        isRestoring = true;
        try {
            applyRequested(current);
        } finally {
            isRestoring = false;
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

        isRestoring = true;
        try {
            applyRequested(current);
        } finally {
            isRestoring = false;
        }
        return true;
    }
}
