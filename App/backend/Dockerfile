FROM eclipse-temurin:21-jdk AS build

WORKDIR /workspace

COPY .mvn/ .mvn/
COPY mvnw pom.xml ./
RUN ./mvnw -B dependency:go-offline

COPY src/ src/
RUN ./mvnw -B package -DskipTests && \
    cp target/spring-petclinic-rest-*.jar target/app.jar

FROM eclipse-temurin:21-jre

WORKDIR /app
COPY --from=build /workspace/target/app.jar app.jar

# DB connection and credentials are injected at deploy time via ConfigMap (SPRING_PROFILES_ACTIVE,
# POSTGRES_URL) and Secret (POSTGRES_USER, POSTGRES_PASS) - see App/k8s/backend-deployment.yaml.
# No defaults are set here on purpose so a missing env var fails fast instead of falling back to
# the upstream dev credentials baked into application-postgres.properties.
EXPOSE 9966

ENTRYPOINT ["java", "-jar", "app.jar"]
