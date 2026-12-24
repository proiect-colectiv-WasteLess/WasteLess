FROM eclipse-temurin:21-jdk AS build
WORKDIR /source
COPY .mvn .mvn
COPY mvnw pom.xml ./
RUN chmod +x mvnw
COPY src src
RUN ./mvnw -B -DskipTests -Dspotless.skip=true package
RUN java -Djarmode=tools -jar target/backend-0.0.1-SNAPSHOT.jar extract --layers --destination extracted
FROM eclipse-temurin:21-jre
RUN apt-get update && apt-get install -y --no-install-recommends curl && rm -rf /var/lib/apt/lists/*
RUN groupadd --system app && useradd --system --gid app app
WORKDIR /app
COPY --from=build --chown=app:app /source/extracted/dependencies/ ./
COPY --from=build --chown=app:app /source/extracted/spring-boot-loader/ ./
COPY --from=build --chown=app:app /source/extracted/snapshot-dependencies/ ./
COPY --from=build --chown=app:app /source/extracted/application/ ./
USER app
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=3s --start-period=60s --retries=5 CMD curl --fail --silent http://localhost:8080/actuator/health/readiness || exit 1
ENTRYPOINT ["java", "-jar", "backend-0.0.1-SNAPSHOT.jar"]
