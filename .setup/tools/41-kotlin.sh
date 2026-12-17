# desc: Kotlin (compilador kotlinc; usa o Java)
# aliases: kt kotlinc
# needs: java
# hosts:
# check: kotlinc -version
U=$(curl -fsSL https://api.github.com/repos/JetBrains/kotlin/releases/latest \
    | jq -r '.assets[] | select(.name | test("^kotlin-compiler-[0-9.]+\\.zip$")) | .browser_download_url' | head -1)
curl -fsSL -o /tmp/kotlin.zip "$U"
unzip -q /tmp/kotlin.zip -d /opt && rm /tmp/kotlin.zip
link /opt/kotlinc/bin/kotlinc /opt/kotlinc/bin/kotlin
