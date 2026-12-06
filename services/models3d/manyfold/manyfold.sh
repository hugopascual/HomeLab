#!/bin/bash

MANYFOLD_FOLDER="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
MANYFOLD_COMPOSE_PROJECT="${PROJECT}-manyfold"
MANYFOLD_ENV_FILE="$MANYFOLD_FOLDER/.env.manyfold"
MANYFOLD_DB_ENV_FILE="$MANYFOLD_FOLDER/.db.env.manyfold"

check_manyfold_env_files(){
    local missing=false

    if [[ ! -f "$MANYFOLD_ENV_FILE" ]]; then
        echo "ERROR: missing file $MANYFOLD_ENV_FILE" >&2
        missing=true
    fi

    if [[ ! -f "$MANYFOLD_DB_ENV_FILE" ]]; then
        echo "ERROR: missing file $MANYFOLD_DB_ENV_FILE" >&2
        missing=true
    fi

    if [[ "$missing" == true ]]; then
        return 1
    fi

    return 0
}

##
# Run docker compose on the Manyfold project.
# $@ Compose command and its arguments
##
manyfold_compose(){
    docker compose \
        -p "$MANYFOLD_COMPOSE_PROJECT" \
        --project-directory "$MANYFOLD_FOLDER" \
        -f "$MANYFOLD_FOLDER/docker-compose.yml" \
        "$@"
}

# The models library is an NFS volume of the NAS, only the database is local
manyfold_deploy_docker(){
    check_manyfold_env_files || exit 1

    mkdir -p "$MANYFOLD_DB_PATH"

    manyfold_compose up -d
}

# Pull the images of the compose file and recreate the containers that changed
manyfold_update_docker(){
    check_manyfold_env_files || exit 1

    manyfold_compose pull || exit 1

    manyfold_deploy_docker
}

manyfold_stop_docker(){
    manyfold_compose stop
}

# The NFS volume is removed from Docker, the models in the NAS are kept
manyfold_clean_docker(){
    manyfold_compose down --volumes
}

# Remove the containers, volumes, images and the volumes directory. The models
# in the NAS are kept
manyfold_destroy_docker(){
    manyfold_compose down --volumes --rmi all || exit 1

    docker_volumes_delete "$MANYFOLD_BASE_VOLUMES_PATH" || exit 1
}

# Hot export of the database, made while Manyfold is running. pg_dump takes a
# consistent snapshot without locking the tables. The models, with their
# thumbnails (in .manyfold folders), live in the NAS and are not included.
manyfold_export_docker(){
    local backup_name="export-$(backup_timestamp).sql.gz"
    local backup_file="$MANYFOLD_BACKUP_PATH/$backup_name"
    local table

    mkdir -p "$MANYFOLD_BACKUP_PATH"

    echo "Creating database dump..."
    if ! (set -o pipefail; docker exec manyfold_db sh -c \
        'pg_dump --no-owner --no-privileges -U "$POSTGRES_USER" "$POSTGRES_DB"' \
        | gzip > "$backup_file"); then
        echo "ERROR: database dump failed!" >&2
        rm -f "$backup_file"
        return 1
    fi

    # Check for essential database tables
    for table in libraries models model_files users; do
        if ! zgrep -q "CREATE TABLE public.$table " "$backup_file"; then
            echo "ERROR: required table '$table' not found in database dump!" >&2
            rm -f "$backup_file"
            return 1
        fi
    done

    backup_write_checksum "$backup_file"
    backup_prune "$MANYFOLD_BACKUP_PATH" export

    echo "Backup file: $backup_file"
}

##
# Import a database export into an empty database, so no table of a newer
# version is left behind. The app is stopped meanwhile and applies the pending
# migrations when it starts.
# $1 Export file path
##
manyfold_import_docker(){
    local backup_file="$1"

    if ! docker_project_running "$MANYFOLD_COMPOSE_PROJECT"; then
        echo "ERROR: Manyfold is not running" >&2
        return 1
    fi

    echo "Stopping Manyfold app..."
    docker stop manyfold_app || return 1

    echo "Restoring database..."
    if ! docker exec manyfold_db sh -c \
        'dropdb --force --if-exists -U "$POSTGRES_USER" "$POSTGRES_DB" && createdb -U "$POSTGRES_USER" "$POSTGRES_DB"'; then
        echo "ERROR: database recreation failed!" >&2
        docker start manyfold_app
        return 1
    fi

    if ! (set -o pipefail; gunzip -c "$backup_file" | docker exec -i manyfold_db sh -c \
        'psql --quiet --set ON_ERROR_STOP=1 -U "$POSTGRES_USER" "$POSTGRES_DB"' > /dev/null); then
        echo "ERROR: database restore failed!" >&2
        docker start manyfold_app
        return 1
    fi

    echo "Restore completed successfully!"
    echo "Starting Manyfold app..."
    docker start manyfold_app
}

# The backup is only the hot export, so the service is never stopped
manyfold_backup_docker(){
    if ! docker_project_deployed "$MANYFOLD_COMPOSE_PROJECT"; then
        echo "Manyfold is not deployed, skipping backup"
        return 0
    fi

    if ! docker_project_running "$MANYFOLD_COMPOSE_PROJECT"; then
        echo "ERROR: Manyfold is not running, the export needs it running" >&2
        exit 1
    fi

    manyfold_export_docker || exit 1
}

##
# Restore an export.
# $1 Backup file name (optional, newest export by default)
##
manyfold_restore_backup_docker(){
    local backup_name="$1"

    if [[ -z "$backup_name" ]]; then
        backup_name="$(backup_latest "$MANYFOLD_BACKUP_PATH" export)"
        if [[ -z "$backup_name" ]]; then
            echo "ERROR: no exports found in $MANYFOLD_BACKUP_PATH" >&2
            exit 1
        fi
        echo "No backup provided. Using latest export: $backup_name"
    fi

    docker_restore "$MANYFOLD_COMPOSE_PROJECT" "$MANYFOLD_BASE_VOLUMES_PATH" "$MANYFOLD_BACKUP_PATH" "$backup_name" manyfold_import_docker || exit 1
}
