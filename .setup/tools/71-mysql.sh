# desc: MySQL (servidor e cliente)
# aliases:
# conflicts: mariadb
# hosts:
# check: mysqld --version && mysql --version
apt_install mysql-server mysql-client
link /usr/sbin/mysqld
