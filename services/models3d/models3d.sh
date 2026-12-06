#!/bin/bash

MODELS3D_SERVICE_FOLDER="$(dirname "$(realpath "${BASH_SOURCE[0]}")")"
source "$MODELS3D_SERVICE_FOLDER/../../lib/backup.sh"
source "$MODELS3D_SERVICE_FOLDER/manyfold/manyfold.sh"

models3d_deploy(){
    manyfold_deploy_docker
}

models3d_stop(){
    manyfold_stop_docker
}

models3d_clean(){
    manyfold_clean_docker
}

models3d_destroy(){
    manyfold_destroy_docker
}

models3d_backup(){
    manyfold_backup_docker
}

models3d_restore(){
    manyfold_restore_backup_docker "$1"
}

models3d_update(){
    manyfold_update_docker
}

action="${1:-deploy}"

case "$action" in
	deploy)
		models3d_deploy
		;;
	stop)
		models3d_stop
		;;
	clean)
		models3d_clean
		;;
	destroy)
		models3d_destroy
		;;
	backup)
		models3d_backup
		;;
	restore)
		models3d_restore "$2"
		;;
	update)
		models3d_update
		;;
	*)
		echo "Usage: $0 [deploy|stop|clean|destroy|backup|restore|update]" >&2
		exit 1
		;;
esac
