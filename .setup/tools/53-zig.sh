# desc: Zig (última estável)
# aliases:
# hosts: ziglang.org
# check: zig version
J=$(curl -fsSL https://ziglang.org/download/index.json)
V=$(printf '%s' "$J" | jq -r 'del(.master) | keys_unsorted | map(select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))) | sort_by(split(".") | map(tonumber)) | last')
U=$(printf '%s' "$J" | jq -r --arg v "$V" --arg a "$UARCH-linux" '.[$v][$a].tarball')
mkdir -p /opt/zig && curl -fsSL "$U" | tar xJ -C /opt/zig --strip-components=1
link /opt/zig/zig
