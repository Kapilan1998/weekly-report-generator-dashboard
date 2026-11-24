# Backend image: Spring Boot 4.1.1 on Java 21.
#
# Two stages, so the image that runs carries a JRE and the application - not Maven, the JDK,
# the sources or the dependency downloads it took to build them.
#
# Deliberately no "# syntax=" line and no RUN --mount cache: both need BuildKit, and the
# Docker package on Amazon Linux 2023 (where Jenkins builds this) may run the classic builder.
# Everything here works on either.

# ---- stage 1: build the jar and split it into layers ------------------------------------
# The official Maven image rather than ./mvnw: the wrapper is the "only-script" kind, which
# downloads Maven at build time with curl/wget + unzip that the JDK image does not promise to
# have. Maven 3.9 on Temurin 21 is the same toolchain the wrapper pins.
FROM maven:3.9-eclipse-temurin-21 AS build
WORKDIR /workspace

# The pom first, on its own layer. Dependencies are only re-downloaded when the pom changes,
# not on every source edit - the difference between a 20-second rebuild and a 3-minute one.
COPY pom.xml .
RUN mvn -B -q dependency:go-offline

COPY src ./src
# Tests run in their own Jenkins stage against a real MySQL; the image build only packages.
RUN mvn -B -q package -DskipTests \
    && cp target/*.jar app.jar

# Split the fat jar into Spring Boot's layers: third-party dependencies (~63 MB, change only
# when pom.xml does), the Boot loader, snapshot dependencies, and our own classes (~1 MB,
# change on every commit). Each becomes its own image layer below, so a normal code change
# rebuilds, pushes to ECR and pulls on EC2 only the last one - about 1 MB instead of the
# whole 64 MB jar - and ECR stores the dependencies once rather than once per version.
RUN java -Djarmode=tools -jar app.jar extract --layers --destination extracted

# ---- stage 2: run it ---------------------------------------------------------------------
# Alpine rather than Ubuntu: about 150 MB smaller. Alpine uses musl instead of glibc, which
# only matters to native code, and this application has none - it is plain JVM bytecode.
FROM eclipse-temurin:21-jre-alpine

# Never run the application as root: a compromised process would own the container.
RUN addgroup -S app && adduser -S -G app -h /app app

WORKDIR /app
# Least-often-changed first, so Docker's layer cache - and ECR's layer dedup - reuse as much
# as possible from one release to the next. The application layer holds app.jar, whose
# manifest points at the libraries the earlier layers put in lib/.
COPY --from=build /workspace/extracted/dependencies/ ./
COPY --from=build /workspace/extracted/spring-boot-loader/ ./
COPY --from=build /workspace/extracted/snapshot-dependencies/ ./
COPY --from=build /workspace/extracted/application/ ./
USER app

EXPOSE 8080

# MaxRAMPercentage sizes the heap from the container's memory limit rather than the host's,
# which is what keeps a 1 GB container from being OOM-killed on a 2 GB server.
# ExitOnOutOfMemoryError makes a dead JVM exit, so Docker's restart policy can bring it back,
# instead of leaving a process that is up but no longer answering.
ENV JAVA_OPTS="-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError"

# Flyway migrates on start-up, so the first boot against an empty database takes a while.
# start-period gives it that long before a failing check counts.
# wget, not curl: Alpine's busybox ships wget, and installing curl would add a package layer
# for nothing. A non-2xx answer (health DOWN is 503) makes wget exit non-zero.
HEALTHCHECK --interval=15s --timeout=5s --start-period=90s --retries=5 \
    CMD wget -q -O /dev/null http://localhost:8080/actuator/health || exit 1

# exec, so java becomes PID 1 and receives Docker's SIGTERM for a clean shutdown.
ENTRYPOINT ["sh", "-c", "exec java $JAVA_OPTS -jar /app/app.jar"]
