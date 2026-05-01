# ==============================================================================
#  Dockerfile — Aegis Mesh Flutter/Android Build Environment
#  
#  Produces: /app/build/app/outputs/flutter-apk/app-release.apk
#
#  Usage:
#    docker build -t aegis-mesh-builder .
#    docker run --rm -v "$(pwd)/output:/output" aegis-mesh-builder
#
#  The final APK is copied to /output/aegis-mesh.apk inside the container.
# ==============================================================================

# ── Stage 1: Android SDK + Flutter SDK base ───────────────────────────────────
FROM ubuntu:22.04 AS builder

LABEL maintainer="Aegis Mesh Team"
LABEL description="Flutter + Android build environment for Aegis Mesh"

# Prevent interactive apt prompts
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=UTC

# ── System dependencies ───────────────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    wget \
    unzip \
    xz-utils \
    git \
    ca-certificates \
    openjdk-17-jdk \
    lib32z1 \
    libstdc++6 \
    libgcc-s1 \
    && rm -rf /var/lib/apt/lists/*

# ── Java environment ──────────────────────────────────────────────────────────
ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
ENV PATH="${JAVA_HOME}/bin:${PATH}"

# ── Android SDK ───────────────────────────────────────────────────────────────
ENV ANDROID_HOME=/opt/android-sdk
ENV ANDROID_SDK_ROOT=${ANDROID_HOME}
ENV PATH="${ANDROID_HOME}/cmdline-tools/latest/bin:${ANDROID_HOME}/platform-tools:${PATH}"

RUN mkdir -p ${ANDROID_HOME}/cmdline-tools \
    && wget -q "https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip" \
         -O /tmp/cmdline-tools.zip \
    && unzip -q /tmp/cmdline-tools.zip -d /tmp/cmdline-tools-extract \
    && mv /tmp/cmdline-tools-extract/cmdline-tools ${ANDROID_HOME}/cmdline-tools/latest \
    && rm -rf /tmp/cmdline-tools.zip /tmp/cmdline-tools-extract

# Accept licenses and install required SDK components
RUN yes | sdkmanager --licenses > /dev/null 2>&1 \
    && sdkmanager \
        "platform-tools" \
        "platforms;android-35" \
        "build-tools;35.0.0" \
        "build-tools;34.0.0" \
        "ndk;27.0.12077973" \
    && yes | sdkmanager --licenses > /dev/null 2>&1

# ── Flutter SDK ───────────────────────────────────────────────────────────────
ENV FLUTTER_VERSION=3.32.0
ENV FLUTTER_HOME=/opt/flutter
ENV PATH="${FLUTTER_HOME}/bin:${PATH}"
ENV PUB_CACHE=/root/.pub-cache

RUN wget -q "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_${FLUTTER_VERSION}-stable.tar.xz" \
         -O /tmp/flutter.tar.xz \
    && tar -xf /tmp/flutter.tar.xz -C /opt \
    && rm /tmp/flutter.tar.xz \
    && flutter config --no-analytics \
    && flutter config --enable-android \
    && flutter precache --android \
    && flutter doctor -v

# ── App build ─────────────────────────────────────────────────────────────────
WORKDIR /app

# Copy dependency files first (layer cache optimization)
COPY pubspec.yaml pubspec.lock ./

# Install pub dependencies
RUN flutter pub get

# Copy full source
COPY . .

# Run Isar code generation (generates *.g.dart files)
RUN dart run build_runner build --delete-conflicting-outputs

# Build the release APK
# Override key.properties with CI signing if provided via build args
ARG BUILD_MODE=release
ARG KEY_ALIAS=""
ARG KEY_STORE_PASSWORD=""
ARG KEY_PASSWORD=""

RUN if [ "${BUILD_MODE}" = "release" ]; then \
        flutter build apk --release \
            --dart-define=APP_ENV=production; \
    else \
        flutter build apk --debug \
            --dart-define=APP_ENV=debug; \
    fi

# ── Stage 2: Minimal output image ────────────────────────────────────────────
FROM alpine:3.19 AS output

RUN mkdir /output

COPY --from=builder /app/build/app/outputs/flutter-apk/*.apk /output/

# Default command: just list the APKs produced
CMD ["ls", "-lh", "/output"]
