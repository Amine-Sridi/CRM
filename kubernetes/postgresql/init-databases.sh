#!/bin/bash
# Exécuté une seule fois, à la création du volume : une base et un rôle propriétaire par microservice.
set -euo pipefail

create_database() {
  local name=$1 password=$2
  psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --set=name="$name" --set=password="$password" <<-'SQL'
	CREATE ROLE :"name" LOGIN PASSWORD :'password';
	CREATE DATABASE :"name" OWNER :"name";
	-- Par défaut tout rôle peut se connecter à toute base : on retire ce droit.
	REVOKE CONNECT ON DATABASE :"name" FROM PUBLIC;
	SQL
}

create_database orders "$ORDERS_PASSWORD"
create_database inventory "$INVENTORY_PASSWORD"
