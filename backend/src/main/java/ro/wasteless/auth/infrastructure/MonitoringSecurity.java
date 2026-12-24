package ro.wasteless.auth.infrastructure;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.annotation.Order;
import org.springframework.security.authentication.dao.DaoAuthenticationProvider;
import org.springframework.security.config.Customizer;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.provisioning.InMemoryUserDetailsManager;
import org.springframework.security.web.SecurityFilterChain;

@Configuration
@ConditionalOnProperty("app.monitoring.password")
public class MonitoringSecurity {
  @Bean
  @Order(1)
  SecurityFilterChain prometheusSecurity(
      HttpSecurity http,
      PasswordEncoder encoder,
      @Value("${app.monitoring.password}") String password)
      throws Exception {
    if (password.length() < 32)
      throw new IllegalArgumentException("Monitoring password must have at least 32 characters");
    var reader =
        User.withUsername("monitor").password(encoder.encode(password)).roles("MONITOR").build();
    var provider = new DaoAuthenticationProvider(new InMemoryUserDetailsManager(reader));
    provider.setPasswordEncoder(encoder);
    http.securityMatcher("/actuator/prometheus")
        .authenticationProvider(provider)
        .sessionManagement(
            session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
        .authorizeHttpRequests(request -> request.anyRequest().hasRole("MONITOR"))
        .httpBasic(Customizer.withDefaults());
    return http.build();
  }
}
