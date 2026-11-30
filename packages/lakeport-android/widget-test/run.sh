#!/usr/bin/env bash
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$HERE/../../.." && pwd)
TASK=${LAKEPORT_WIDGET_TASK:-${XDG_CACHE_HOME:-$HOME/.cache}/lakeport/tasks/android-widget-regression}
export TMPDIR=$TASK/tmp MAVEN_USER_HOME=$TASK/maven-home
export MAVEN_OPTS="-Djava.io.tmpdir=$TMPDIR -Duser.home=$TASK/home"
mkdir -p "$TMPDIR" "$TASK/home" "$MAVEN_USER_HOME" "$TASK/source"
df -h "$TASK"
rm -rf "$TASK/source/java" "$TASK/source/test" "$TASK/native-source"
cp -a "$REPO/packages/lakeport-android/java" "$TASK/source/"
cp -a "$HERE/src" "$TASK/source/test"
mkdir -p "$TASK/source/test/dev/lakeport/runtime/ui"
for name in MirrorFixture PresentationFixture CompleteElementTest MirrorNodeTestHelper; do
 cp "$REPO/packages/lakeport-android/test/dev/lakeport/runtime/$name.java" "$TASK/source/test/dev/lakeport/runtime/"
done
cp "$REPO/packages/lakeport-android/test/dev/lakeport/runtime/ui/TestIdA11yTest.java" "$TASK/source/test/dev/lakeport/runtime/ui/"
find "$TASK/source" -type f -print0 | sort -z | xargs -0 sha256sum > "$TASK/java-inputs.sha256"
if [ ! -x "$TASK/apache-maven-3.9.9/bin/mvn" ]; then
 curl -fsSL https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/3.9.9/apache-maven-3.9.9-bin.tar.gz -o "$TASK/maven.tgz"
 tar -xzf "$TASK/maven.tgz" -C "$TASK"
fi
mkdir -p "$TASK/native-source"
for dir in packages/lakeport-android/c packages/lakeport-android/test/native packages/lakeport-host/native packages/lakeport-desktop/linux packages/lakeport-web/host; do
 while IFS= read -r source; do
  case "$source" in *.c|*.h|*.inc|*.map)
   relative=${source#"$REPO/"}
   mkdir -p "$(dirname "$TASK/native-source/$relative")"
   cp "$source" "$TASK/native-source/$relative"
  ;; esac
 done < <(rg --files "$REPO/$dir")
done
cp "$REPO/packages/lakeport-android/build-host-jni.sh" "$TASK/native-source/packages/lakeport-android/build-host-jni.sh"
find "$TASK/native-source" -type f -print0 | sort -z | xargs -0 sha256sum > "$TASK/native-inputs.sha256"
LAKEPORT_ANDROID_TASK=$TASK LAKEPORT_TOOLCHAIN_CONFIG="${LAKEPORT_TOOLCHAIN_CONFIG:-$REPO/.lakeport/toolchain.json}" \
 bash "$TASK/native-source/packages/lakeport-android/build-host-jni.sh" stub > "$TASK/native-build.log" 2>&1
mkdir -p "$TASK/fixtures"
LAKEPORT_BIN=${LAKEPORT_BIN:-"$REPO/packages/lakeport-cli/bin/lakeport"}
for name in visible hidden restyle pointer raster-opaque raster-alpha scroll-dual scroll-visible text-pointer a11y-counter a11y-tall input-error-flow; do
 case $name in visible) css='input { width:200px;height:40px; }';; hidden) css='input { display:none; }';; restyle) css='input { width:200px;height:40px;color:red; }';; pointer) css='input { width:200px;height:40px;pointer-events:none; }';; raster-opaque) css='* { background-image:linear-gradient(red,blue); }';; raster-alpha) css='* { background-image:linear-gradient(rgb(255 0 0 / .5),rgb(0 0 255 / .25)); }';; scroll-dual) css='.scroller{display:block;width:100px;height:60px;overflow:auto}.content{display:block;width:300px;height:200px;background:red}';; scroll-visible) css='.scroller{display:block;width:100px;height:60px;overflow:visible}.content{display:block;width:300px;height:200px;background:red}';; text-pointer) css='.box{display:block;width:200px;height:40px}';; a11y-counter) css='main{display:block;padding:16px}h1{display:block;font-size:24px}p{display:block;font-size:18px}button{display:block;padding:8px 16px}';; a11y-tall) css='main{display:block;height:800px;padding:16px}p{display:block;font-size:18px}';; input-error-flow) css='.form{display:flex;flex-direction:column;gap:8px;width:200px}.scroll-form{display:flex;flex-direction:column;gap:8px;width:200px;height:90px;overflow-y:auto}input{display:block;width:180px;height:44px;font-size:16px;padding:8px;border:1px solid #888;box-sizing:border-box}';; esac
 printf '%s' "$css" > "$TASK/fixtures/$name.css"
 "$LAKEPORT_BIN" compile-lpcss "$TASK/fixtures/$name.css" "$TASK/fixtures/$name.lpcss"
done
MVN=("$TASK/apache-maven-3.9.9/bin/mvn" -B -f "$HERE/pom.xml" "-Dmaven.repo.local=$TASK/repository" "-Dwidget.task=$TASK")
"${MVN[@]}" dependency:resolve
for entry in monitor:androidx/test/monitor/1.7.2/monitor-1.7.2 espresso:androidx/test/espresso/espresso-idling-resource/3.6.1/espresso-idling-resource-3.6.1; do
 name=${entry%%:*}; path=${entry#*:}
 mkdir -p "$TASK/aar/$name"
 unzip -p "$TASK/repository/$path.aar" classes.jar > "$TASK/aar/$name.jar"
 (cd "$TASK/aar/$name" && jar xf "../$name.jar")
done
status=0
"${MVN[@]}" test || status=$?
sha256sum "$TASK/build/host/liblakeport_lp2_host_jni.so" "$HERE"/src/dev/lakeport/runtime/ui/*.java > "$TASK/results.sha256"

exit "$status"
