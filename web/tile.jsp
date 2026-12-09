<%@ page contentType="text/html; charset=UTF-8" pageEncoding="UTF-8" %>
<%
    // Плашка одного помещения для интерфейса WebCTRL.
    // Адресация: tile.jsp?n=1 (номер из настроек) или tile.jsp?i=0 (с нуля),
    // период — ?days=30 (по умолчанию 30, допустимо 7...550).
    String nParam = request.getParameter("n");
    String iParam = request.getParameter("i");
    String daysParam = request.getParameter("days");
    String indexValue = "0";
    try {
        if (nParam != null && nParam.trim().length() > 0) {
            indexValue = String.valueOf(Integer.parseInt(nParam.trim()) - 1);
        } else if (iParam != null && iParam.trim().length() > 0) {
            indexValue = String.valueOf(Integer.parseInt(iParam.trim()));
        }
    } catch (NumberFormatException ignored) {
        indexValue = "0";
    }
    int days = 30;
    try {
        if (daysParam != null) {
            days = Integer.parseInt(daysParam.trim());
        }
    } catch (NumberFormatException ignored) {
        days = 30;
    }
    if (days < 7) { days = 7; }
    if (days > 550) { days = 550; }

    // Ширину бокса WebCTRL передаёт параметром w_ctx. Без неё body растягивается
    // по содержимому (длинная подпись) и правый край уезжает за кадр.
    String bodyStyle = "";
    String wCtx = request.getParameter("w_ctx");
    if (wCtx != null && wCtx.trim().matches("\\d{2,4}")) {
        int ctxWidth = Integer.parseInt(wCtx.trim());
        if (ctxWidth >= 120) {
            bodyStyle = " style=\"width:" + ctxWidth + "px;min-width:" + ctxWidth + "px\"";
        }
    }
%>
<!DOCTYPE html>
<html lang="ru">
<head>
    <meta charset="utf-8">
    <meta http-equiv="Cache-Control" content="no-store, must-revalidate">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <title>TWPI — помещение</title>
    <link rel="stylesheet" href="theme.css?v=0.6.1">
</head>
<body class="tile"<%= bodyStyle %>>
<div class="tile-wrap">
    <div class="tile-card" id="card">
        <select class="tile-period" id="days" title="Период расчёта">
            <option value="7">7 дн.</option>
            <option value="30">30 дн.</option>
            <option value="90">90 дн.</option>
            <option value="365">365 дн.</option>
            <option value="550">550 дн.</option>
        </select>
        <div class="tile-name" id="name">Помещение</div>
        <div class="tile-value"><span id="twpi">—</span><span class="tile-unit">лет</span></div>
        <div class="tile-sub" id="sub"></div>
    </div>
</div>

<script>
(function () {
    "use strict";

    var INDEX = <%= indexValue %>;
    var DAYS = <%= days %>;
    var REFRESH_MS = 10 * 60 * 1000;
    var $ = function (id) { return document.getElementById(id); };

    function fmt(value) {
        if (value === null || value === undefined || isNaN(value)) { return "—"; }
        return Number(value).toFixed(1).replace(".", ",");
    }

    function apiBase() {
        var path = window.location.pathname;
        if (!/\/$/.test(path) && !/\.[a-z0-9]+$/i.test(path)) { path += "/"; }
        return path.replace(/[^\/]*$/, "");
    }

    /** Внутри WebCTRL location может быть чужим — пробуем и абсолютный /twpi/. */
    function getJson(path) {
        var bases = [apiBase()];
        if (bases.indexOf("/twpi/") === -1) { bases.push("/twpi/"); }
        var index = 0;
        function attempt() {
            if (index >= bases.length) {
                return Promise.reject(new Error("не удалось запросить " + path));
            }
            var url = bases[index++] + path;
            var startedAt = Date.now();
            return fetch(url, { headers: { "Accept": "application/json" }, cache: "no-store" })
                .then(function (response) {
                    if (response.status === 404 && index < bases.length) { return attempt(); }
                    return response.text().then(function (text) {
                        var body;
                        try { body = JSON.parse(text); }
                        catch (e) {
                            throw new Error("сервер вернул не JSON (HTTP " + response.status + ")");
                        }
                        if (!body.ok) { throw new Error(body.error || ("HTTP " + response.status)); }
                        return body;
                    });
                }).catch(function (e) {
                    if (index < bases.length) { return attempt(); }
                    throw e;
                });
        }
        return attempt();
    }

    function state(value) {
        if (value === null || value === undefined || isNaN(value)) { return "err"; }
        if (value >= 60) { return "good"; }
        if (value >= 40) { return "warn"; }
        return "bad";
    }

    function paint(className) {
        $("card").className = "tile-card " + className;
    }

    function load() {
        getJson("api/room?i=" + INDEX + "&days=" + DAYS + "&months=12")
            .then(function (data) {
                $("name").textContent = data.name || ("Помещение " + (INDEX + 1));
                if (data.error) {
                    $("twpi").textContent = "—";
                    $("sub").textContent = data.error;
                    paint("err");
                    return;
                }
                $("twpi").textContent = fmt(data.twpi);
                var parts = [];
                parts.push("T " + fmt(data.t) + " °C");
                parts.push("RH " + fmt(data.rh) + " %");
                if (data.coverage !== null && data.coverage !== undefined) {
                    parts.push("покрытие " + Math.round(data.coverage * 100) + " %");
                }
                $("sub").textContent = parts.join(" · ");
                paint(state(data.twpi));
            })
            .catch(function (e) {
                $("twpi").textContent = "—";
                $("sub").textContent = e.message || String(e);
                paint("err");
            });
    }

    // Период выбирается прямо на плашке — пересчитываем без перезагрузки
    var periodSelect = $("days");
    if (periodSelect) {
        periodSelect.value = String(DAYS);
        periodSelect.addEventListener("change", function () {
            var next = parseInt(periodSelect.value, 10);
            if (!isNaN(next) && next >= 7) {
                DAYS = next;
                load();
            }
        });
    }

    load();
    setInterval(function () { if (!document.hidden) { load(); } }, REFRESH_MS);
    document.addEventListener("visibilitychange", function () {
        if (!document.hidden) { load(); }
    });

    // ?debug=1 — строка для настройки встраивания
    if (/[?&]debug=1/.test(window.location.search)) {
        var dbg = document.createElement("div");
        dbg.style.cssText = "position:fixed;left:0;bottom:0;font:10px monospace;color:#7fd39b;"
            + "background:#0009;padding:2px 4px;max-width:100%;overflow:hidden;white-space:nowrap";
        dbg.textContent = "n=" + (INDEX + 1) + " days=" + DAYS + " | "
            + window.location.search + " | " + window.innerWidth + "x" + window.innerHeight
            + " | " + (window.top === window ? "top" : "iframe");
        document.body.appendChild(dbg);
    }
}());
</script>
</body>
</html>
