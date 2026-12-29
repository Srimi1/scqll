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
if [ -z "${JAVA_HOME:-}" ]; then
    for home in "$HOME/.flowframe-sdk/jdk21/Contents/Home" /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home /opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home; do
        if [ -x "$home/bin/java" ]; then
            export JAVA_HOME="$home"
            break
        fi
    done
fi
if [ -n "${JAVA_HOME:-}" ]; then
    export PATH="$JAVA_HOME/bin:$PATH"
fi
