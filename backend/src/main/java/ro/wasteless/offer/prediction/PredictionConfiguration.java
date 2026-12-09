package ro.wasteless.offer.prediction;

import org.springframework.boot.context.properties.EnableConfigurationProperties;
import org.springframework.context.annotation.Configuration;

@Configuration
@EnableConfigurationProperties(PredictionSettings.class)
public class PredictionConfiguration {}
