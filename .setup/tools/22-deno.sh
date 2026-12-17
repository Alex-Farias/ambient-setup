# desc: Deno (runtime JavaScript/TypeScript)
# aliases:
# hosts: deno.land jsr.io
# check: deno --version
curl -fsSL -o /tmp/deno.zip "https://github.com/denoland/deno/releases/latest/download/deno-$UARCH-unknown-linux-gnu.zip"
unzip -o -q /tmp/deno.zip -d /usr/local/bin && rm /tmp/deno.zip
