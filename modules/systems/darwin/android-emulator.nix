{
  pkgs,
  ...
}:

let
  androidSdkRoot = "/opt/homebrew/share/android-commandlinetools";
  systemImage = "system-images;android-35;google_apis_playstore;arm64-v8a";
  avdName = "ig-pixel";

  igEmu = pkgs.writeShellScriptBin "ig-emu" ''
    set -euo pipefail

    export ANDROID_HOME="${androidSdkRoot}"
    export ANDROID_SDK_ROOT="${androidSdkRoot}"
    export JAVA_HOME="${pkgs.jdk17.home}"
    export PATH="$JAVA_HOME/bin:$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"

    if [ ! -d "$ANDROID_HOME/cmdline-tools/latest" ]; then
      echo "Missing $ANDROID_HOME/cmdline-tools/latest (install android-commandlinetools via brew/nix-darwin)." >&2
      exit 1
    fi

    if [ ! -x "$ANDROID_HOME/emulator/emulator" ] || [ ! -d "$ANDROID_HOME/system-images/android-35/google_apis_playstore/arm64-v8a" ]; then
      echo "Installing Android SDK components (platform-tools, emulator, Android 35 arm64 Play Store image)..."
      yes | sdkmanager --licenses >/dev/null 2>&1 || true
      sdkmanager \
        "platform-tools" \
        "emulator" \
        "platforms;android-35" \
        "${systemImage}"
    fi

    if ! avdmanager list avd 2>/dev/null | grep -q "Name: ${avdName}"; then
      echo "Creating AVD '${avdName}'..."
      echo "no" | avdmanager create avd \
        -n "${avdName}" \
        -k "${systemImage}" \
        -d "pixel_7"
    fi

    avd_config="$HOME/.android/avd/${avdName}.avd/config.ini"
    if [ -f "$avd_config" ]; then
      if grep -q '^hw\.keyboard=' "$avd_config"; then
        sed -i "" 's/^hw\.keyboard=.*/hw.keyboard=yes/' "$avd_config"
      else
        echo 'hw.keyboard=yes' >> "$avd_config"
      fi
    fi

    exec "$ANDROID_HOME/emulator/emulator" -avd "${avdName}" "$@"
  '';
in
{
  home.packages = [
    pkgs.jdk17
    igEmu
  ];

  home.sessionVariables = {
    ANDROID_HOME = androidSdkRoot;
    ANDROID_SDK_ROOT = androidSdkRoot;
    JAVA_HOME = "${pkgs.jdk17.home}";
  };

  home.sessionPath = [
    "${androidSdkRoot}/emulator"
    "${androidSdkRoot}/platform-tools"
    "${androidSdkRoot}/cmdline-tools/latest/bin"
  ];
}
