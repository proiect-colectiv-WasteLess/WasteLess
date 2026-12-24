package ro.wasteless.common.api;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.*;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.web.ErrorResponse;
import org.springframework.web.bind.MethodArgumentNotValidException;
import org.springframework.web.bind.annotation.*;

@RestControllerAdvice
public class GlobalExceptionHandler {
  @ExceptionHandler(DomainException.class)
  ProblemDetail domain(DomainException e) {
    return ProblemResponses.of(e.status(), e.code(), e.getMessage());
  }

  @ExceptionHandler(MethodArgumentNotValidException.class)
  ProblemDetail validation(MethodArgumentNotValidException e) {
    var p =
        ProblemResponses.of(HttpStatus.BAD_REQUEST, ErrorCode.VALIDATION_FAILED, "Invalid request");
    p.setProperty(
        "fieldErrors",
        e.getBindingResult().getFieldErrors().stream()
            .map(
                f ->
                    java.util.Map.of(
                        "field",
                        f.getField(),
                        "message",
                        f.getDefaultMessage() == null ? "Invalid value" : f.getDefaultMessage()))
            .toList());
    return p;
  }

  @ExceptionHandler({
    org.springframework.http.converter.HttpMessageNotReadableException.class,
    org.springframework.web.method.annotation.MethodArgumentTypeMismatchException.class,
    org.springframework.web.bind.MissingRequestHeaderException.class,
    org.springframework.web.bind.MissingServletRequestParameterException.class,
    jakarta.validation.ConstraintViolationException.class
  })
  ProblemDetail invalid(Exception e) {
    return ProblemResponses.of(
        HttpStatus.BAD_REQUEST, ErrorCode.VALIDATION_FAILED, "Invalid request");
  }

  @ExceptionHandler(AccessDeniedException.class)
  ProblemDetail forbidden(Exception e) {
    return ProblemResponses.of(HttpStatus.FORBIDDEN, ErrorCode.FORBIDDEN, "Access denied");
  }

  @ExceptionHandler(DataIntegrityViolationException.class)
  ProblemDetail conflict(Exception e) {
    return ProblemResponses.of(
        HttpStatus.CONFLICT, ErrorCode.CONFLICT, "Resource conflicts with existing data");
  }

  @ExceptionHandler(Exception.class)
  ResponseEntity<ProblemDetail> other(Exception e) {
    if (e instanceof ErrorResponse error) {
      var status = HttpStatus.resolve(error.getStatusCode().value());
      if (status != null) {
        var code =
            switch (status) {
              case UNAUTHORIZED -> ErrorCode.UNAUTHORIZED;
              case FORBIDDEN -> ErrorCode.FORBIDDEN;
              case NOT_FOUND -> ErrorCode.NOT_FOUND;
              case CONFLICT -> ErrorCode.CONFLICT;
              case TOO_MANY_REQUESTS -> ErrorCode.RATE_LIMITED;
              default ->
                  status.is5xxServerError()
                      ? ErrorCode.INTERNAL_ERROR
                      : ErrorCode.VALIDATION_FAILED;
            };
        return ResponseEntity.status(status)
            .headers(error.getHeaders())
            .body(ProblemResponses.of(status, code, status.getReasonPhrase()));
      }
    }
    org.slf4j.LoggerFactory.getLogger(getClass()).error("Unhandled request error {}", e.getClass());
    return ResponseEntity.internalServerError()
        .body(
            ProblemResponses.of(
                HttpStatus.INTERNAL_SERVER_ERROR,
                ErrorCode.INTERNAL_ERROR,
                "Internal server error"));
  }
}
