FROM jetbrains/teamcity-minimal-agent:2024.03.3
ENV DEBIAN_FRONTEND=noninteractive

USER root

RUN apt-get -qqy update && apt-get install -y --no-install-recommends \
    bzip2 \
    apt-utils \
    gconf2 \
    unzip \
    curl \
    build-essential \
    libfontconfig \
    python3-crcmod \
    gnupg2 \
    apt-transport-https \
    openssh-client \
    zip \
    wget \
    git \
    libgtk2.0-0 \
    libgtk-3-0 \
    libgbm-dev \
    libnotify-dev \
    libnss3 \
    libxss1 \
    libasound2 \
    libxtst6 \
    xauth \
    xvfb

ENV CLOUD_SDK_VERSION 596.0.0
ENV PYTHON_VERSION 3.11
ENV PYTHON_PATCH_VERSION $PYTHON_VERSION.14
ENV CLOUDSDK_PYTHON /usr/local/bin/python$PYTHON_VERSION

# Python >= 3.9 is required by Google Cloud SDK
RUN apt install -y libreadline-dev libncursesw5-dev libssl-dev libsqlite3-dev tk-dev libgdbm-dev libc6-dev libbz2-dev libffi-dev zlib1g-dev && wget --quiet https://www.python.org/ftp/python/${PYTHON_PATCH_VERSION}/Python-${PYTHON_PATCH_VERSION}.tgz && tar -xf Python-${PYTHON_PATCH_VERSION}.tgz && cd Python-${PYTHON_PATCH_VERSION} && ./configure --enable-optimizations && make -j4 && make altinstall
RUN $CLOUDSDK_PYTHON --version

# This base image's APT repositories do not provide JDK 25.
# Preserve TeamCity's runtime and install Temurin for Google Cloud SDK components.
RUN set -eux; \
    case "$(dpkg --print-architecture)" in \
        amd64) java_arch=x64 ;; \
        arm64) java_arch=aarch64 ;; \
        *) echo "Unsupported Java architecture" >&2; exit 1 ;; \
    esac; \
    curl -fL --retry 3 -o /tmp/jdk.tar.gz \
        "https://api.adoptium.net/v3/binary/latest/25/ga/linux/${java_arch}/jdk/hotspot/normal/eclipse"; \
    mv /opt/java/openjdk /opt/buildagent/jre; \
    mkdir -p /opt/java/openjdk; \
    tar -xzf /tmp/jdk.tar.gz -C /opt/java/openjdk --strip-components=1; \
    rm /tmp/jdk.tar.gz
RUN java --version

# Google no longer distribute builds compatible with this base image, so instead we install chromium and chromedriver from a Debian package.
RUN wget -qO /tmp/debian-keyring.deb https://deb.debian.org/debian/pool/main/d/debian-archive-keyring/debian-archive-keyring_2023.3+deb12u2_all.deb \
    && dpkg -x /tmp/debian-keyring.deb /tmp/debian-keyring \
    && cat /tmp/debian-keyring/usr/share/keyrings/debian-archive-bookworm-automatic.gpg /tmp/debian-keyring/usr/share/keyrings/debian-archive-bookworm-stable.gpg > /usr/share/keyrings/debian-bookworm-chromium.gpg \
    && rm -rf /tmp/debian-keyring.deb /tmp/debian-keyring \
    && echo "deb [signed-by=/usr/share/keyrings/debian-bookworm-chromium.gpg] https://deb.debian.org/debian bookworm main" > /etc/apt/sources.list.d/debian-chromium.list \
    && printf 'Package: *\nPin: release o=Debian\nPin-Priority: 100\n' > /etc/apt/preferences.d/debian-chromium \
    && apt-get -qqy update \
    && apt-get install -y -t bookworm --no-install-recommends chromium chromium-driver \
    && ln -sf /usr/bin/chromium /usr/bin/chromium-browser \
    && chown 1000:1000 /usr/bin/chromedriver \
    && chmod +x /usr/bin/chromedriver \
    && rm -f /etc/apt/sources.list.d/debian-chromium.list /etc/apt/preferences.d/debian-chromium \
    && apt-get -qqy update

USER buildagent

# More recent versions of Google Cloud SDK do not seem to be available for Ubuntu 20.04 on their PPA.
# We therefore use versioned archives to install the correct version.
# For Google Cloud SDK to be available to non-root users, we need to install it as buildagent
RUN cd /home/buildagent && wget --quiet https://storage.googleapis.com/cloud-sdk-release/google-cloud-cli-${CLOUD_SDK_VERSION}-linux-$(uname -m | sed 's/aarch64/arm/').tar.gz && tar -xzf ./google-cloud-cli-${CLOUD_SDK_VERSION}-linux-$(uname -m | sed 's/aarch64/arm/').tar.gz
RUN cd /home/buildagent && ./google-cloud-sdk/install.sh --additional-components beta app-engine-java cloud-datastore-emulator cloud-firestore-emulator app-engine-python
ENV PATH="$PATH:/home/buildagent/google-cloud-sdk/bin"
ENV CLOUDSDK_CORE_DISABLE_PROMPTS=1
RUN gcloud --version

RUN gcloud config set core/disable_usage_reporting true --installation && \
    gcloud config set component_manager/disable_update_check true --installation && \
    gcloud config set metrics/environment github_docker_image --installation

ENV NVM_VERSION v0.35.3

RUN curl -so- https://raw.githubusercontent.com/creationix/nvm/$NVM_VERSION/install.sh | sh
