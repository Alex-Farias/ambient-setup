# desc: MariaDB (servidor e cliente, compatível com MySQL)
# aliases:
# conflicts: mysql
# hosts:
# check: mariadbd --version && mariadb --version
apt_install mariadb-server mariadb-client
link /usr/sbin/mariadbd
