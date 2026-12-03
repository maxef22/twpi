package com.controlj.addon.twpi.servlet;

import javax.servlet.http.HttpServlet;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;
import java.io.IOException;

/**
 * Экран одного помещения по «красивому» адресу без параметров — так элемент
 * «Add-on Content» в WebCTRL его понимает (параметр page он забирает себе
 * и превращает значение в имя JSP, поэтому адресация сделана путём).
 *
 * <pre>
 *   /twpi/tile/3      плашка помещения 3
 *   /twpi/dash/3      полный дашборд помещения 3
 *   ... ?days=90      период (необязательно)
 * </pre>
 */
public class RoomViewServlet extends HttpServlet {

    private static final long serialVersionUID = 1L;

    @Override
    protected void doGet(HttpServletRequest request, HttpServletResponse response) throws IOException {
        String path = request.getServletPath();
        int number = parseNumber(request.getPathInfo());
        if (number < 1) {
            number = 1;
        }

        String target;
        if ("/dash".equals(path)) {
            target = "/room.jsp?i=" + (number - 1) + "&embed=1";
        } else {
            target = "/tile.jsp?n=" + number;
        }

        String days = digits(request.getParameter("days"));
        if (days != null) {
            target += "&days=" + days;
        }

        try {
            request.getRequestDispatcher(target).forward(request, response);
        } catch (Exception e) {
            response.sendError(HttpServletResponse.SC_INTERNAL_SERVER_ERROR, "TWPI: " + e.getMessage());
        }
    }

    /** "/3" -> 3, "/" -> 0, мусор -> 0. */
    private static int parseNumber(String pathInfo) {
        if (pathInfo == null) {
            return 0;
        }
        String trimmed = pathInfo;
        while (trimmed.startsWith("/")) {
            trimmed = trimmed.substring(1);
        }
        while (trimmed.endsWith("/")) {
            trimmed = trimmed.substring(0, trimmed.length() - 1);
        }
        try {
            return Integer.parseInt(trimmed);
        } catch (NumberFormatException e) {
            return 0;
        }
    }

    /** Строка только из цифр или null — параметр приходит из адреса. */
    private static String digits(String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        if (trimmed.isEmpty() || trimmed.length() > 6) {
            return null;
        }
        for (int i = 0; i < trimmed.length(); i++) {
            if (!Character.isDigit(trimmed.charAt(i))) {
                return null;
            }
        }
        return trimmed;
    }
}
