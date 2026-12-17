# desc: PostgreSQL (servidor e cliente; o projeto sobe o banco dentro do jail)
# aliases: postgresql pg postgrees psql
# hosts:
# check: psql --version && pg_ctl --version
# Os binários do servidor ficam em /usr/lib/postgresql/<versão>/bin, fora do
# PATH fixo do jail: os atalhos em /usr/local/bin resolvem isso.
apt_install postgresql
link /usr/lib/postgresql/*/bin/{initdb,pg_ctl,postgres,psql,pg_isready,createdb,pg_dump,pg_restore}
