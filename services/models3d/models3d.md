# 3D Models Library Service

## Manyfold

- [Official Site](https://manyfold.app/)

Library of 3D models, mainly for 3D printing: browses, previews and organizes
the model files of a folder.

### Deployment

#### Docker Compose

- [Deployment documentation](https://manyfold.app/get-started/docker)

Docker compose file based on the
[example](https://github.com/manyfold3d/manyfold/blob/main/docker-compose.example.yml)
of the software owner, with PostgreSQL as database and Redis for the cache and
the background jobs.

```shell
make models3d
```

### Configuration outside the repository

The models library lives in the NAS and is mounted by Docker as an NFS volume
(`MANYFOLD_LIBRARY_NFS_*` in the service `.env`), so nothing is mounted on the
host. In the NAS:

- Share the models dataset by NFS, allowed to the host that runs Manyfold.
- `PUID` and `PGID` of `.env.manyfold` must be able to write on the share:
  use the owner of the dataset, or map every client to it in the NFS share
  (*Mapall User/Group* in TrueNAS).

Docker creates the NFS volume the first time the stack starts and keeps its
options. After changing `MANYFOLD_LIBRARY_NFS_*`, recreate it with
`make clean-models3d` and `make models3d`; the models in the NAS are not
touched. If the volume fails to mount, check that the host reaches the NAS
and that the kernel NFS client is available (package `nfs-common` on Debian).

Once deployed, create the admin account and add a library with the path
`/libraries/models`. Manyfold scans the existing models and stores their
thumbnails in `.manyfold` folders inside the library.

### Backup and restore

The backup is a hot export of the database (`pg_dump`), made without stopping
Manyfold. The models and their thumbnails are in the NAS, so they are not
included: back them up from the NAS. See [backups](../../docs/backups.md).

The export does not include `.env.manyfold` nor `.db.env.manyfold`. Keep them
apart as secrets.

```shell
make backup-models3d
make restore-models3d                                  # Newest export
make restore-models3d BACKUP=export-<timestamp>.sql.gz # Given export
```

The import stops the app, recreates the database empty, loads the dump and
starts the app again, which applies the pending database migrations. Restoring
an export of an older version leaves no table of the newer one behind. To
restore on a new host, deploy the service first.

### Update

Backup and update to the image versions of the repository. See
[updates](../../docs/updates.md).

```shell
make update-models3d
```

A new major version of PostgreSQL cannot read the data of the previous one.
Make an export, delete the old database with `make destroy-models3d` (backups
and the models in the NAS are kept), deploy the new version and restore the
export.

### Web browser interfaces

- [Manyfold](http://localhost:10101)

---
