#!/usr/bin/env bash
# Source from android-play.sh. The standalone release is pinned by checksum.
if [[ -n ${BUNDLETOOL_JAR:-} ]]; then
    tool=(java -jar "$BUNDLETOOL_JAR")
elif [[ -n ${TEUM_BUNDLETOOL_CLASSPATH:-} ]]; then
    # Allows an offline build with an existing Android Gradle Plugin toolchain.
    tool=(java -cp "$TEUM_BUNDLETOOL_CLASSPATH" com.android.tools.build.bundletool.BundleToolMain)
else
    bundletool=build/android/bundletool-all-1.18.3.jar
    if [[ ! -s $bundletool ]]; then
        curl -fsSL --retry 3 https://github.com/google/bundletool/releases/download/1.18.3/bundletool-all-1.18.3.jar -o "$work/bundletool.jar"
        echo "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29  $work/bundletool.jar" | shasum -a 256 --check
        mv "$work/bundletool.jar" "$bundletool"
    fi
    echo "a099cfa1543f55593bc2ed16a70a7c67fe54b1747bb7301f37fdfd6d91028e29  $bundletool" | shasum -a 256 --check
    tool=(java -jar "$bundletool")
fi
