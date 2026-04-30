# ==============================================================================
#  Dockerfile — Aegis Mesh Build Environment
#  
#  Provides a fully reproducible, hermetic Flutter + Android SDK build
#  environment. Developers and CI systems can build the APK without any
#  local Flutter or Android SDK installation.
#
#  BASE IMAGE CHOICES:
#  - Ubuntu 22.04 LTS (Jammy) for broad package compatibility.
#  - OpenJDK 17 (required by AGP 8.x and Kotlin 1.9.x).
#  - Android SDK command-line tools (no Android Studio needed).
#  - Flutter SDK cloned from the official GitHub mirror.
#
#  BUILD STAGES:
#  Stage 1 (sdk-base): Installs OS deps, JDK, and Android cmdline-tools.
#  Stage 2 (flutter):  Adds Flutter SDK on top of sdk-base.
#  Stage 3 (builder):  Copies source, runs pub get + build_runner, builds APK.
#
#  USAGE:
#    docker build -t aegis-mesh-builder .
#    docker run --rm -v $(pwd)/output:/output aegis-mesh-builder
#
#  The release APK will be copied to ./output/aegis_mesh.apk
# ==============================================================================

# ── Stage 1: Android SDK Base ─────────────────────────────────────────────────
FROM ubuntu:22.04 AS sdk-base

LABEL maintainer="Aegis Mesh Dev Team"
LABEL description="Flutter + Android SDK build environment for Aegis Mesh"

# Prevent interactive prompts during apt installs.
ENV DEBIAN_FRONTEND=noninteractive

# Install system dependencies:
# - curl/unzip/git: Download and unpack SDKs
# - openjdk-17-jdk: Required by Gradle 8.x and Kotlin 1.9.x
# - lib32stdc++6 / lib32z1: Required by 32-bit Android build tools
# - xz-utils: Required by some Flutter asset tools
RUN apt-get update && apt-get install -y --no-install-recommends \
    curl \
    unzip \
    git \
    wget \
    openjdk-17-jdk \
    lib32stdc++6 \
    lib32z1 \
    xz-utils \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# ── Android SDK Setup ─────────────────────────────────────────────────────────

ENV ANDROID_SDK_ROOT=/opt/android-sdk
ENV ANDROID_HOME=${ANDROID_SDK_ROOT}
ENV PATH=${PATH}:${ANDROID_SDK_ROOT}/cmdline-tools/latest/bin:${ANDROID_SDK_ROOT}/platform-tools

# Download and install Android command-line tools.
# Using the specific version hash for reproducibility.
ARG ANDROID_CMDTOOLS_URL="https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip"
RUN mkdir -p ${ANDROID_SDK_ROOT}/cmdline-tools && \
    curl -L -o /tmp/cmdtools.zip "${ANDROID_CMDTOOLS_URL}" && \
    unzip -q /tmp/cmdtools.zip -d /tmp/cmdtools_extracted && \
    mv /tmp/cmdtools_extracted/cmdline-tools ${ANDROID_SDK_ROOT}/cmdline-tools/latest && \
    rm -rf /tmp/cmdtools.zip /tmp/cmdtools_extracted

# Accept all Android SDK licences (required for CI/automated builds).
# The 'yes' command responds 'y' to each licence prompt.
RUN yes | sdkmanager --licenses > /dev/null 2>&1 || true

# Install the required Android SDK components:
# - platform-tools: adb, fastboot
# - platforms;android-34: Android 14 SDK platform
# - build-tools;34.0.0: dx, aapt2, zipalign for APK building
# - ndk;25.1.8937393: Native build tools (required by some Flutter plugins)
RUN sdkmanager \
    "platform-tools" \
    "platforms;android-34" \
    "build-tools;34.0.0" \
    "ndk;25.1.8937393"

# ── Java Environment ─────────────────────────────────────────────────────────
ENV JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64
ENV PATH=${PATH}:${JAVA_HOME}/bin

# ── Stage 2: Flutter SDK ──────────────────────────────────────────────────────
FROM sdk-base AS flutter

# Flutter version pinned for reproducibility.
# Update this ARG to upgrade Flutter across all builds.
ARG FLUTTER_VERSION=3.22.2
ARG FLUTTER_CHANNEL=stable
ENV FLUTTER_ROOT=/opt/flutter
ENV PATH=${PATH}:${FLUTTER_ROOT}/bin

# Clone Flutter at the pinned version. Using --depth 1 for a shallow clone
# to dramatically reduce image build time and layer size.
RUN git clone \
    --depth 1 \
    --branch ${FLUTTER_VERSION} \
    https://github.com/flutter/flutter.git \
    ${FLUTTER_ROOT}

# Pre-cache Flutter's Dart SDK and Android toolchain.
# Running 'flutter doctor' forces download of all required artefacts.
# The '|| true' handles non-zero exit from missing emulator (not needed in CI).
RUN flutter config --no-analytics && \
    flutter precache --android && \
    flutter doctor --android-licenses || true

# ── Stage 3: Project Build ────────────────────────────────────────────────────
FROM flutter AS builder

WORKDIR /app

# Copy dependency manifest first (cache layer for pub get).
# Only re-runs pub get if pubspec.yaml or pubspec.lock changes.
COPY pubspec.yaml pubspec.lock* ./
RUN flutter pub get

# Copy the rest of the source code.
# .dockerignore excludes build/, .dart_tool/, android/local.properties, etc.
COPY . .

# Generate Isar schemas and freezed/json classes.
RUN dart run build_runner build --delete-conflicting-outputs

# Write local.properties with SDK paths for the Gradle build.
RUN echo "sdk.dir=${ANDROID_SDK_ROOT}" > android/local.properties && \
    echo "flutter.sdk=${FLUTTER_ROOT}" >> android/local.properties

# Build the release APK.
# --no-pub skips pub get (already done above).
# --obfuscate + --split-debug-info reduces APK size and protects code.
RUN flutter build apk \
    --release \
    --no-pub \
    --obfuscate \
    --split-debug-info=/app/debug-info

# ── Final: Export APK ─────────────────────────────────────────────────────────
FROM scratch AS export
COPY --from=builder /app/build/app/outputs/flutter-apk/app-release.apk /aegis_mesh.apk
