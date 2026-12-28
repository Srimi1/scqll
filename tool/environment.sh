# Source this on macOS when using the project-local Flutter toolchain.
if [ -x "$HOME/.flowframe-sdk/flutter/bin/flutter" ]; then
    export PATH="$HOME/.flowframe-sdk/flutter/bin:$PATH"
    export PUB_CACHE="$HOME/.flowframe-sdk/pub"
    export GRADLE_USER_HOME="$HOME/.flowframe-sdk/gradle"
    export UV_CACHE_DIR="$HOME/.flowframe-sdk/uv"
fi
if [ -d "$HOME/Library/Android/sdk" ]; then
    export ANDROID_HOME="$HOME/Library/Android/sdk"
    export PATH="$ANDROID_HOME/platform-tools:$PATH"
fi
if [ -x /opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home/bin/java ]; then
    export JAVA_HOME=/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home
    export PATH="$JAVA_HOME/bin:$PATH"
fi
