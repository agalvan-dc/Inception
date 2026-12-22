#!/bin/bash
set -eu

# Read a Docker secret mounted at /run/secrets/<name>
read_secret() {
	local name="$1"
	local file="/run/secrets/${name}"
	if [ ! -f "$file" ]; then
		echo "Missing secret: $file" >&2
		exit 1
	fi
	tr -d '\r\n' < "$file"
}

: "${DB_NAME:?DB_NAME is required}"
: "${DB_USER:?DB_USER is required}"

DB_PASSWORD="$(read_secret db_password)"
DB_ROOT_PASSWORD="$(read_secret db_root_password)"

mkdir -p /run/mysqld /var/lib/mysql
chown -R mysql:mysql /run/mysqld /var/lib/mysql

# Initialise only on first run (persistent volume is empty)
if [ ! -d "/var/lib/mysql/mysql" ]; then
	echo "Initializing MariaDB database..."
	mariadb-install-db --user=mysql --datadir=/var/lib/mysql --skip-test-db >/dev/null

	# Temporary server, socket only (no network) for bootstrap
	mariadbd --user=mysql --datadir=/var/lib/mysql --skip-networking --socket=/run/mysqld/mysqld.sock &
	pid="$!"

	until mariadb-admin --socket=/run/mysqld/mysqld.sock ping --silent >/dev/null 2>&1; do
		sleep 1
	done

	# Create database and two users (app user + root password)
	mariadb --socket=/run/mysqld/mysqld.sock <<-SQL
		ALTER USER 'root'@'localhost' IDENTIFIED BY '${DB_ROOT_PASSWORD}';
		CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`;
		CREATE USER IF NOT EXISTS '${DB_USER}'@'%' IDENTIFIED BY '${DB_PASSWORD}';
		GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'%';
		CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
		GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
		FLUSH PRIVILEGES;
	SQL

	# Clean shutdown of temporary server
	mariadb-admin --socket=/run/mysqld/mysqld.sock -uroot -p"${DB_ROOT_PASSWORD}" shutdown
	wait "$pid"
	echo "MariaDB initialization done."
fi

exec mariadbd --user=mysql --datadir=/var/lib/mysql
