FROM docker.io/library/node:20-slim

ARG SANDBOX_NAME="llxprt-code-sandbox"
ARG CLI_VERSION_ARG
ARG HOST_UID=1000
ARG HOST_GID=1000
ARG GO_VERSION=1.23.4
ARG ANDROID_SDK_CMDLINE_TOOLS_VERSION=11076708
ARG ANDROID_PLATFORM_VERSION=34
ARG ANDROID_BUILD_TOOLS_VERSION=34.0.0
ENV SANDBOX="$SANDBOX_NAME"
ENV CLI_VERSION=$CLI_VERSION_ARG

RUN apt-get update && apt-get install -y --no-install-recommends \
  ca-certificates \
  wget \
  gnupg \
  && update-ca-certificates \
  && mkdir -p /etc/apt/keyrings \
  && wget -O- https://packages.adoptium.net/artifactory/api/gpg/key/public | gpg --dearmor -o /etc/apt/keyrings/adoptium.gpg \
  && echo "deb [signed-by=/etc/apt/keyrings/adoptium.gpg] https://packages.adoptium.net/artifactory/deb $(awk -F= '/^VERSION_CODENAME/{print $2}' /etc/os-release) main" > /etc/apt/sources.list.d/adoptium.list \
  && apt-get update

RUN apt-get install -y --no-install-recommends \
  temurin-17-jdk \
  iputils-ping \
  python3 \
  make \
  g++ \
  man-db \
  curl \
  dnsutils \
  less \
  jq \
  bc \
  gh \
  git \
  unzip \
  rsync \
  ripgrep \
  procps \
  psmisc \
  lsof \
  socat \
  netcat-openbsd \
  ca-certificates \
  chromium \
  libglib2.0-0 \
  libnss3 \
  libatk1.0-0 \
  libatk-bridge2.0-0 \
  libcups2 \
  libdrm2 \
  libxkbcommon0 \
  libx11-6 \
  libxcomposite1 \
  libxdamage1 \
  libxext6 \
  libxfixes3 \
  libxrandr2 \
  libgbm1 \
  libasound2 \
  libpango-1.0-0 \
  libpangocairo-1.0-0 \
  libgtk-3-0 \
  fonts-liberation \
  xvfb \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/* \
  && ln -s "$(dirname $(dirname $(readlink -f $(which javac))))" /usr/lib/jvm/temurin-17-jdk

RUN ARCH="$(dpkg --print-architecture)" \
  && case "$ARCH" in \
       amd64) GO_ARCH="amd64" ;; \
       arm64) GO_ARCH="arm64" ;; \
       *) echo "Unsupported architecture: $ARCH" && exit 1 ;; \
     esac \
  && curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${GO_ARCH}.tar.gz" -o /tmp/go.tar.gz \
  && tar -C /usr/local -xzf /tmp/go.tar.gz \
  && rm /tmp/go.tar.gz

ENV PATH=/usr/local/go/bin:$PATH
ENV GOPATH=/home/node/go
ENV PATH=$GOPATH/bin:$PATH

ENV JAVA_HOME=/usr/lib/jvm/temurin-17-jdk
ENV PATH=$JAVA_HOME/bin:$PATH

ENV ANDROID_HOME=/home/node/android-sdk
ENV ANDROID_SDK_ROOT=$ANDROID_HOME
ENV PATH=$ANDROID_HOME/cmdline-tools/latest/bin:$ANDROID_HOME/platform-tools:$PATH

RUN groupmod -g $HOST_GID node \
  && usermod -u $HOST_UID node \
  && mkdir -p /home/node/go \
  && chown -R $HOST_UID:$HOST_GID /home/node

RUN mkdir -p /app
USER node

ENV NVM_DIR=/home/node/.nvm

RUN curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash \
  && . "$NVM_DIR/nvm.sh" \
  && nvm install 22 \
  && nvm alias default 22 \
  && nvm use default \
  && ln -s "$(dirname $(nvm which default))" /home/node/.node-bin \
  && npm install -g @anthropic-ai/claude-code @vybestack/llxprt-code opencode-ai puppeteer-core \
  && rm -rf "$(dirname $(nvm which default))/../lib/node_modules/@vybestack/llxprt-code/node_modules/@napi-rs/keyring"* \
  && rm -rf "$(dirname $(nvm which default))/../lib/node_modules/@vybestack/llxprt-code/node_modules/@vybestack/llxprt-code-core/node_modules/@napi-rs/keyring"*

ENV PATH=/home/node/.node-bin:$PATH

RUN mkdir -p "$ANDROID_HOME/cmdline-tools" \
  && curl -fsSL "https://dl.google.com/android/repository/commandlinetools-linux-${ANDROID_SDK_CMDLINE_TOOLS_VERSION}_latest.zip" -o /tmp/cmdline-tools.zip \
  && unzip -q /tmp/cmdline-tools.zip -d "$ANDROID_HOME/cmdline-tools" \
  && mv "$ANDROID_HOME/cmdline-tools/cmdline-tools" "$ANDROID_HOME/cmdline-tools/latest" \
  && rm /tmp/cmdline-tools.zip \
  && yes | sdkmanager --licenses > /dev/null \
  && sdkmanager --install \
       "platform-tools" \
       "platforms;android-${ANDROID_PLATFORM_VERSION}" \
       "build-tools;${ANDROID_BUILD_TOOLS_VERSION}" \
  && rm -rf "$ANDROID_HOME"/.temp

CMD ["/bin/sh", "-c", "exec ${CONTAINER_CMD:-llxprt --yolo}"]
