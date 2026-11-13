# ==============================================================================
# Stage 1: Build the application using Maven and Eclipse Temurin JDK 17 (Alpine)
# ==============================================================================
FROM maven:3.9.9-eclipse-temurin-17-alpine AS builder

WORKDIR /build

# Copy Maven descriptor first to maximize Docker layer caching
COPY pom.xml .

# Pre-fetch dependencies in offline mode so code changes do not re-download them
RUN mvn dependency:go-offline -B || mvn dependency:resolve -B

# Copy application source code (Java source code & static web assets)
COPY src ./src

# Build the Spring Boot executable JAR (skip unit tests for fast, deterministic builds)
RUN mvn clean package -DskipTests -B && \
    cp target/wherenxt-backend-*.jar target/app.jar

# ==============================================================================
# Stage 2: Lightweight, secure production runtime using Eclipse Temurin JRE 17
# ==============================================================================
FROM eclipse-temurin:17-jre-alpine

# Metadata
LABEL maintainer="whereNxt Team <travel-app@wherenxt.com>" \
      description="whereNxt - AI Travel Recommendation and Itinerary Application" \
      version="1.0.0"

WORKDIR /app

# Create a dedicated unprivileged user and group for security best practice
RUN addgroup -S appgroup && adduser -S appuser -G appgroup

# Copy only the compiled JAR from builder stage with proper ownership
COPY --from=builder --chown=appuser:appgroup /build/target/app.jar app.jar

# Container-optimized JVM parameters:
# - UseContainerSupport: Automatically adjusts JVM to container cgroup CPU/memory limits
# - MaxRAMPercentage: Dynamically allocates up to 75% of container RAM limit to heap
# - java.security.egd: Faster startup by preventing entropy collection blocking
ENV JAVA_OPTS="-XX:+UseContainerSupport -XX:MaxRAMPercentage=75.0 -Djava.security.egd=file:/dev/./urandom" \
    SERVER_PORT=8080

# Switch to non-root user
USER appuser:appgroup

# Expose default HTTP port
EXPOSE 8080

# Health check hitting the application health endpoint (/api/health)
HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD wget --no-verbose --tries=1 --spider http://localhost:${SERVER_PORT}/api/health || exit 1

# Launch the application using exec to ensure POSIX signals (SIGTERM, SIGINT) propagate directly
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar app.jar"]
