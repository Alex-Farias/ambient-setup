# desc: Java (JDK padrão do Ubuntu) com Maven e Gradle
# aliases: jdk maven mvn gradle
# hosts: gradle.org
# check: java -version && mvn -v && gradle --version
apt_install default-jdk-headless maven
GV=$(curl -fsSL https://services.gradle.org/versions/current | jq -r .version)
curl -fsSL -o /tmp/gradle.zip "https://services.gradle.org/distributions/gradle-$GV-bin.zip"
unzip -q /tmp/gradle.zip -d /opt && rm /tmp/gradle.zip
link "/opt/gradle-$GV/bin/gradle"
