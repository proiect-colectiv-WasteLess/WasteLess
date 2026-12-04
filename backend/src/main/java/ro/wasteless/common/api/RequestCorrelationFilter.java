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
  private static final org.slf4j.Logger LOG =
      org.slf4j.LoggerFactory.getLogger(RequestCorrelationFilter.class);

  protected void doFilterInternal(
      HttpServletRequest request, HttpServletResponse response, FilterChain chain)
      throws ServletException, IOException {
    String id = request.getHeader("X-Request-Id");
    if (id == null || !id.matches("[A-Za-z0-9_-]{1,64}")) id = UUID.randomUUID().toString();
    response.setHeader("X-Request-Id", id);
    try (var requestId = MDC.putCloseable("requestId", id);
        var traceId = MDC.putCloseable("traceId", id)) {
      try {
        chain.doFilter(request, response);
      } finally {
        LOG.atInfo().addKeyValue("httpStatus", response.getStatus()).log("HTTP request completed");
      }
    }
  }
}
