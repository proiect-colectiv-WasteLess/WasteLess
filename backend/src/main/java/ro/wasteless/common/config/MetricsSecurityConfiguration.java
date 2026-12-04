package ro.wasteless.common.config;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.annotation.Order;
import org.springframework.security.authentication.ProviderManager;
import org.springframework.security.authentication.dao.DaoAuthenticationProvider;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.crypto.factory.PasswordEncoderFactories;
import org.springframework.security.provisioning.InMemoryUserDetailsManager;
import org.springframework.security.web.SecurityFilterChain;

@Configuration(proxyBeanMethods = false)
@ConditionalOnProperty(name = "app.metrics-enabled", havingValue = "true")
class MetricsSecurityConfiguration {
  @Bean
  @Order(1)
  SecurityFilterChain metricsSecurity(
      HttpSecurity http, @Value("${app.metrics-password}") String password) {
    if (password.length() < 24) {
      throw new IllegalArgumentException("The metrics password must have at least 24 characters");
    }
    var encoder = PasswordEncoderFactories.createDelegatingPasswordEncoder();
    var scraper =
        User.withUsername("prometheus")
            .password(encoder.encode(password))
            .roles("METRICS_SCRAPER")
            .build();
    var provider = new DaoAuthenticationProvider(new InMemoryUserDetailsManager(scraper));
    provider.setPasswordEncoder(encoder);
    return http.securityMatcher("/actuator/prometheus")
        .authenticationManager(new ProviderManager(provider))
        .sessionManagement(
            session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
        .authorizeHttpRequests(requests -> requests.anyRequest().hasRole("METRICS_SCRAPER"))
        .httpBasic(Customizer.withDefaults())
        .build();
  }
}
