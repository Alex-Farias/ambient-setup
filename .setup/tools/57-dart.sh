# desc: Dart SDK (sem Flutter)
# aliases:
# hosts: pub.dev
# check: dart --version
# Se o "dart pub get" falhar no download dos pacotes, o pub.dev pode estar
# redirecionando para storage.googleapis.com: libere no allow_sites sabendo que
# isso abre TODO o Google Cloud Storage.
B=https://storage.googleapis.com/dart-archive/channels/stable/release/latest
curl -fsSL -o /tmp/dart.zip "$B/sdk/dartsdk-linux-$XARCH-release.zip"
unzip -q /tmp/dart.zip -d /opt && rm /tmp/dart.zip
link /opt/dart-sdk/bin/dart
