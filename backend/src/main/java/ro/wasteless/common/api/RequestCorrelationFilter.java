package ro.wasteless.common.api;

import jakarta.servlet.*;
import jakarta.servlet.http.*;
import java.io.IOException;
import java.util.UUID;
import org.slf4j.MDC;
import org.springframework.core.annotation.Order;
import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

@Component
@Order(-200)
public class RequestCorrelationFilter extends OncePerRequestFilter {
  @Override
  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    String id = request.getHeader("X-Request-Id");
    if (id == null || !id.matches("[A-Za-z0-9_-]{1,64}")) id = UUID.randomUUID().toString();
    response.setHeader("X-Request-Id", id);
    try (var ignored = MDC.putCloseable("requestId", id);
        var trace = MDC.putCloseable("traceId", id)) {
      long started = System.nanoTime();
      try {
        chain.doFilter(request, response);
      } finally {
        Object userId = request.getAttribute("authenticatedUserId");
        if (userId instanceof String idValue) MDC.put("userId", idValue);
        try {
          org.slf4j.LoggerFactory.getLogger("http.request")
              .info(
                  "HTTP method={} status={} durationMs={}",
                  request.getMethod(),
                  response.getStatus(),
                  (System.nanoTime() - started) / 1_000_000);
        } finally {
          MDC.remove("userId");
        }
      }
    }
  }
}
