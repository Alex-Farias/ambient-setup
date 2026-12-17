# desc: Go (última estável; a versão do go.mod vem sozinha pelo GOTOOLCHAIN)
# aliases: golang
# hosts:
# check: go version
GOV=$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -1)
curl -fsSL "https://go.dev/dl/${GOV}.linux-$ARCH.tar.gz" | tar xz -C /usr/local
link /usr/local/go/bin/go /usr/local/go/bin/gofmt
