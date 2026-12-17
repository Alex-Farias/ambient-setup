# desc: PHP (CLI e extensões comuns) com Composer
# aliases: composer
# hosts:
# check: php --version && composer --version
apt_install php-cli php-mbstring php-xml php-curl php-zip php-intl php-sqlite3 php-pgsql php-mysql
curl -fsSL https://getcomposer.org/installer | php -- --install-dir=/usr/local/bin --filename=composer
