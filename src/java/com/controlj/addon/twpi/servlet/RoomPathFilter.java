package com.controlj.addon.twpi.servlet;

import javax.servlet.Filter;
import javax.servlet.FilterChain;
import javax.servlet.FilterConfig;
import javax.servlet.ServletException;
import javax.servlet.ServletRequest;
import javax.servlet.ServletResponse;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import java.io.IOException;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Адресация экранов помещения без параметров и без слэшей.
 *
 * <p>Элемент «Add-on Content» в WebCTRL строку запроса не передаёт, поэтому
 * {@code room.jsp?n=1} приходит без параметров. Путь же передаётся как есть,
 * значит номер помещения можно закодировать в самом имени:</p>
 *
 * <pre>
 *   /twpi/dash1        дашборд помещения 1
 *   /twpi/dash1.jsp    то же (если элемент допишет расширение)
 *   /twpi/tile3        плашка помещения 3
 * </pre>
 */
public class RoomPathFilter implements Filter {

    private static final Pattern ROOM_PATH =
            Pattern.compile("^/(tile|dash)(\\d+)(\\.jsp)?/?$");

    @Override
    public void init(FilterConfig filterConfig) {
    }

    @Override
    public void doFilter(ServletRequest request, ServletResponse response, FilterChain chain)
            throws IOException, ServletException {
        if (!(request instanceof HttpServletRequest) || !(response instanceof HttpServletResponse)) {
            chain.doFilter(request, response);
            return;
        }

        HttpServletRequest httpRequest = (HttpServletRequest) request;
        String path = httpRequest.getServletPath();
        if (path == null) {
            path = httpRequest.getRequestURI().substring(httpRequest.getContextPath().length());
        }

        Matcher matcher = ROOM_PATH.matcher(path);
        if (!matcher.matches()) {
            chain.doFilter(request, response);
            return;
        }

        int number;
        try {
            number = Integer.parseInt(matcher.group(2));
        } catch (NumberFormatException e) {
            chain.doFilter(request, response);
            return;
        }
        if (number < 1) {
            number = 1;
        }

        String target;
        if ("dash".equals(matcher.group(1))) {
            target = "/room.jsp?i=" + (number - 1) + "&embed=1";
        } else {
            target = "/tile.jsp?n=" + number;
        }
        httpRequest.getRequestDispatcher(target).forward(request, response);
    }

    @Override
    public void destroy() {
    }
}
