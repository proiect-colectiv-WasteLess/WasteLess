package ro.wasteless.payment.infrastructure;

import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.*;
import ro.wasteless.common.port.PaymentGateway;

@Configuration
public class PaymentConfiguration {
  /** Compatibility with the existing local Compose default; never enables a bank provider. */
  @Bean
  @Profile("!prod")
  @ConditionalOnProperty(name = "app.payment-mode", havingValue = "stub", matchIfMissing = true)
  PaymentGateway localStubPayments() {
    return new MockPaymentGateway();
  }
}
