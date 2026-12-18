# Headless Android emulator (API 37, Google Play, x86_64) for app QA from WSL.
# Uses nested KVM in the `android` VM on Proxmox and SwiftShader software graphics; no display server.
FROM eclipse-temurin:21-jre-noble

ARG CMDLINE_TOOLS=16111833
ARG SYSTEM_IMAGE="system-images;android-37.0;google_apis_playstore;x86_64"
ENV ANDROID_HOME=/opt/android-sdk \
    ANDROID_AVD_HOME=/avd \
    SYSTEM_IMAGE=${SYSTEM_IMAGE}
ENV PATH=$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH

# Emulator runtime libraries (headless SwiftShader still links X/GL stubs).
RUN apt-get update && apt-get install -y --no-install-recommends \
        unzip curl ca-certificates socat libpulse0 libgl1 libnss3 libxcomposite1 libxcursor1 \
        libxi6 libxtst6 libasound2t64 libxkbfile1 libdbus-1-3 \
    && rm -rf /var/lib/apt/lists/*

RUN mkdir -p $ANDROID_HOME/cmdline-tools \
    && curl -fsSL -o /tmp/tools.zip https://dl.google.com/android/repository/commandlinetools-linux-${CMDLINE_TOOLS}_latest.zip \
    && unzip -q /tmp/tools.zip -d /tmp/tools && mv /tmp/tools/cmdline-tools $ANDROID_HOME/cmdline-tools/latest \
    && rm -rf /tmp/tools /tmp/tools.zip \
    && yes | sdkmanager --licenses >/dev/null \
    && sdkmanager "platform-tools" "emulator" "$SYSTEM_IMAGE" \
    && emulator -version | head -1

COPY start.sh /usr/local/bin/start-emulator
EXPOSE 5556
CMD ["start-emulator"]
