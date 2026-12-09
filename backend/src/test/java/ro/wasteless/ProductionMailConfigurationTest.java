package ro.wasteless;

import static org.assertj.core.api.Assertions.*;
import static org.mockito.Mockito.*;

import java.util.Map;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;
import org.springframework.boot.env.YamlPropertySourceLoader;
import org.springframework.context.annotation.AnnotationConfigApplicationContext;
import org.springframework.core.env.MapPropertySource;
import org.springframework.core.io.ClassPathResource;
import org.springframework.mail.SimpleMailMessage;
import org.springframework.mail.javamail.JavaMailSender;
import ro.wasteless.auth.infrastructure.MailConfiguration;
import ro.wasteless.common.port.MailerPort;

class ProductionMailConfigurationTest {
  @Test
  void mergedProductionYamlCreatesMailerWithConfiguredSender() throws Exception {
    var sender = mock(JavaMailSender.class);
    try (var context = new AnnotationConfigApplicationContext()) {
      var env = context.getEnvironment();
      env.setActiveProfiles("prod");
      env.getPropertySources()
          .addFirst(
              new MapPropertySource(
                  "test-values", Map.of("MAIL_FROM", "integration@wasteless.example")));
      for (var source :
          new YamlPropertySourceLoader()
              .load("production", new ClassPathResource("application-prod.yml")))
        env.getPropertySources().addLast(source);
      context.registerBean(JavaMailSender.class, () -> sender);
      context.register(MailConfiguration.class);
      context.refresh();
      context
          .getBean(MailerPort.class)
          .send("recipient@example.test", "Integration test", "Test-only message");
      var message = ArgumentCaptor.forClass(SimpleMailMessage.class);
      verify(sender).send(message.capture());
      assertThat(message.getValue().getFrom()).isEqualTo("integration@wasteless.example");
      assertThat(message.getValue().getTo()).containsExactly("recipient@example.test");
    }
  }
}
