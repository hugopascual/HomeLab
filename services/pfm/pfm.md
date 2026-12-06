# Personal Finance Manager Service

## Firefly III

- [Official Site](https://www.firefly-iii.org/)

### Deployment

#### Docker Compose

- [Deployment documentation](https://docs.firefly-iii.org/how-to/firefly-iii/installation/docker/)

Docker compose file and environments files are provided by the software owner.

```shell
docker compose up -d
```

### Backup and restore

The backup is a hot export, made without stopping Firefly III: a database
dump taken in a single transaction (`mariadb-dump --single-transaction`) and
the uploads directory. There is no cold copy of the volumes. See
[backups](../../docs/backups.md).

The export does not include `.env.fireflyiii`. Keep it, especially `APP_KEY`,
apart as a secret: a restore needs the same `APP_KEY`.

```shell
make backup-pfm
make restore-pfm                                   # Newest export
make restore-pfm BACKUP=export-<timestamp>.tar.gz  # Given export
make restore-pfm BACKUP=volumes-<timestamp>.tar.gz # Old cold copy
```

The import replaces the tables of the dump and restarts Firefly III, which
runs the pending database migrations on start. To restore on a new host,
deploy the service first.

### Troubleshooting

#### Pending database migrations

Firefly III runs its database migrations each time the container starts. If
one fails, the following ones are never applied and errors appear later, such
as `Unknown column` when saving data. Look for the failed migration:

```shell
docker logs fireflyiii_core 2>&1 | grep -iE "migrat|SQLSTATE" | tail
docker exec fireflyiii_core php artisan migrate:status --pending
```

A known case is `2026_04_13_185808_migrations_04_2026` failing with
`Table 'oauth_device_codes' already exists`. That migration drops and creates
the OAuth tables, so while it fails every restart also deletes the OAuth
tokens. Make a backup, drop the table and run the migrations:

```shell
make backup-pfm
docker exec fireflyiii_db sh -c 'MYSQL_PWD="$MYSQL_PASSWORD" mariadb -u "$MYSQL_USER" "$MYSQL_DATABASE" -e "DROP TABLE oauth_device_codes;"'
docker exec fireflyiii_core php artisan migrate --force
docker exec fireflyiii_core php artisan firefly-iii:upgrade-database
```

### Update

Backup and update to the image versions of the repository. See
[updates](../../docs/updates.md).

```shell
make update-pfm
```

### Web browser interfaces

- [Firefly III](http://localhost:10100)

---
