# desc: Redis (ou Valkey, se o Ubuntu só trouxer ele)
# aliases: valkey
# hosts:
# check: redis-server --version
apt_install redis-server || apt_install valkey-server valkey-tools
[ -e /usr/bin/redis-server ] || ln -sf /usr/bin/valkey-server /usr/local/bin/redis-server
[ -e /usr/bin/redis-cli ]    || ln -sf /usr/bin/valkey-cli    /usr/local/bin/redis-cli
