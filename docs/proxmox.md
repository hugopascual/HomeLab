# Deployment on Proxmox

How to prepare a [Proxmox VE](https://www.proxmox.com/en/proxmox-virtual-environment/overview)
host to run the services of this repository. Each virtual machine is a regular
Docker host: it has its own clone of the repository and deploys only its
services, as described in [architecture](architecture.md).

## Why virtual machines

Docker runs in virtual machines (VMs) rather than in LXC containers:

- Docker inside LXC needs `nesting` and `keyctl`, NFS mounts in unprivileged
  containers are cumbersome and Proxmox upgrades have broken it in the past.
  Proxmox recommends VMs to run Docker.
- A VM is the plain Docker host the repository expects.
- VMs can be snapshotted, backed up and restored as a whole from Proxmox.

There is no need for one VM per service: each tool already runs as its own
compose project with its own network. Group services by workload instead,
e.g. one VM for light applications with databases and another one for
services with heavy disk and network usage (such as the torrent stack). A
service can be moved to another VM at any time by deploying it there,
restoring its backup and updating its ingress entry.

## Proxmox concepts

| Concept       | Description                                                                  |
| ------------- | ---------------------------------------------------------------------------- |
| Node          | The physical server. *Datacenter* is the global view of every node.          |
| `local`       | Directory storage for ISO images, templates and backups.                     |
| `local-lvm`   | LVM-thin storage for the VM disks.                                           |
| `vmbr0`       | Linux bridge on the physical NIC. VMs attached to it are hosts of the LAN.   |

## Host preparation

Done once after installing Proxmox:

1. **Repositories**: without a subscription the enterprise repositories fail
   on update. In *Node → Updates → Repositories* disable the `enterprise`
   ones (pve and ceph) and *Add* the `No-Subscription` repository. Then
   *Updates → Refresh* and *Upgrade*.
2. **ISO image**: in *local → ISO Images → Download from URL*, download the
   Debian `netinst` ISO (amd64) from the [Debian website](https://www.debian.org/distrib/netinst).

## Virtual machine creation

*Create VM* with these settings (the rest by default):

| Tab     | Setting                                                                             |
| ------- | ----------------------------------------------------------------------------------- |
| General | Name of the VM. *Advanced*: ✅ *Start at boot*                                      |
| OS      | Debian ISO, type Linux 6.x                                                          |
| System  | Machine `q35`, ✅ *Qemu Agent*                                                      |
| Disks   | `local-lvm`, bus SCSI, ✅ *Discard*, ✅ *IO thread*, ✅ *SSD emulation* (SSD disks) |
| CPU     | Cores as needed, type `host`                                                        |
| Memory  | As needed                                                                           |
| Network | Bridge `vmbr0`, model VirtIO                                                        |

Orientative sizes: 2 cores, 4 GB of memory and 40 GB of disk for applications;
2 cores, 2-4 GB of memory and 32 GB of disk for services whose data lives in
a NAS.

CPU type `host` gives the best performance. It only matters when migrating VMs
between nodes with different CPUs.

## Debian installation

- No desktop environment. Select only *SSH server* and *standard system
  utilities*.
- Partitioning: **Guided – use entire disk and set up LVM**, all files in one
  partition. Without LVM the swap partition is placed after the root one and
  the root file system cannot be extended (see [disk](#disk)).
- Create a regular user with `sudo`: it runs `make`, and
  `make schedule-backups` edits the system crontab with `sudo`.

After the installation:

```bash
sudo apt update && sudo apt install -y qemu-guest-agent git make rsync curl
```

- **QEMU guest agent**: its unit is `static`, it is started by udev when
  Proxmox provides the agent channel, so it does not need `systemctl enable`.
  The VM IP shows up in *VM → Summary* when it works. If it does not, shut
  down and start the VM from Proxmox (a reboot from inside the VM does not
  apply hardware changes).
- **Fixed IP**: DHCP reservation with the VM MAC address (*Hardware → Network
  Device*), or a static IP in `/etc/network/interfaces`.
- **Docker**: install `docker-ce` and `docker-compose-plugin` from the
  [official repository](https://docs.docker.com/engine/install/debian/), not
  the `docker.io` package of Debian. Add the user to the `docker` group
  (`sudo usermod -aG docker $USER`) and log in again.
  `docker run --rm hello-world` must work without `sudo`.

Take a snapshot (*VM → Snapshots → Take Snapshot*) before deploying services,
so the VM can go back to a clean state.

From here, the VM is a regular host: clone the repository, configure its
`.env` files and deploy its services with `make`.

## Resources changes

### Memory and CPU

Changed in *VM → Hardware → Memory / Processors*. They apply when the VM is
shut down and started from Proxmox.

### Disk

Disks can be extended but not reduced. Extend it in *Hardware → disk → Disk
Action → Resize* (the size given is added) and then, inside the VM, the
partition, LVM and file system (`lsblk` shows the actual names):

```bash
sudo apt install -y cloud-guest-utils
sudo growpart /dev/sda 2                         # Extended partition
sudo growpart /dev/sda 5                         # LVM partition inside it
sudo pvresize /dev/sda5
sudo lvextend -r -l +100%FREE /dev/<vg>/root     # -r also grows the file system
```

## Clones and templates

A VM can be copied with *Clone* (*Full clone* is independent, *Linked clone*
shares the base disk) or turned into a template with *Convert to template*,
which can only be cloned.

Make templates from a generic VM (Debian, guest agent and Docker) without the
repository nor its `.env` files, so secrets and deployments are not copied.
Before converting it, remove what must be unique on each machine:

```bash
sudo truncate -s 0 /etc/machine-id
sudo rm -f /var/lib/dbus/machine-id
sudo rm -f /etc/ssh/ssh_host_*
sudo apt clean
sudo poweroff
```

Clones with the same `machine-id` can get the same IP, since the DHCP client
identifier is derived from it. Proxmox generates a new MAC address for each
clone. On the first boot of a clone:

```bash
sudo hostnamectl set-hostname <name>
sudo systemd-machine-id-setup
sudo dpkg-reconfigure openssh-server   # New ssh host keys
```

## Access

The ingress routes each domain to `<VM IP>:<published port>` (see
[architecture](architecture.md)). Set the URL of the application in its
configuration when it needs it (e.g. `APP_URL` of Firefly III) and keep the
ports of the VMs closed in the router.

## Backups

Two complementary layers:

- **Services backups**: made by the repository on each VM and copied to the
  NAS. See [backups](backups.md).
- **VM backups**: made by Proxmox (vzdump), restore the whole VM.
  1. Share a NAS directory through NFS, allowed only to the Proxmox host.
  2. *Datacenter → Storage → Add → NFS*, content `VZDump backup file`.
  3. *Datacenter → Backup → Add*: schedule, VMs, mode `Snapshot` and
     retention (e.g. 7 daily and 4 weekly).

The services backups are taken with the tool stopped, so their databases are
always consistent and can be restored on any host. The VM backups recover a
whole machine quickly.

## NAS data

Data of services that must live in the NAS (e.g. media) is mounted through
NFS. Databases and configuration stay in the VM disk, under
`$DEPLOYMENTS_DOCKER_VOLUMES`: databases on NFS suffer locking and corruption
issues.
