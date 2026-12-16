# Three-node Oracle RAC 26ai (23.26.1) on Docker

A Docker Compose version of Oracle's [Real Application Clusters container image](https://container-registry.oracle.com/ords/ocr/ba/database/rac). It runs a 3-node cluster on a single Docker host. Image tag: `container-registry.oracle.com/database/rac:23.26.1.0`.

## Quick start

```bash
docker login container-registry.oracle.com   # once; accept the repo terms on the website first
cd rac
./rac.sh up          # first run: ~30-60+ minutes on x86-64
```

`./rac.sh up` does the following:

1. Copies `.env.example` to `.env` if it doesn't exist.
2. Pulls the image.
3. Generates the encrypted password secrets in `secrets/`. The plaintext password is saved to `secrets/password.txt`.
4. Starts the stack.
5. Follows the setup log until `ORACLE RAC DATABASE IS READY TO USE!`.

Other commands:

| Command | Purpose |
|---|---|
| `./rac.sh status` | container health, `crsctl check cluster -all`, `srvctl status database` |
| `./rac.sh logs [n]` | follow `/tmp/orod/oracle_db_setup.log` on node *n* |
| `./rac.sh shell [n]` | shell on node *n* |
| `./rac.sh sql` | `sqlplus / as sysdba` on node 1 |
| `./rac.sh stop` / `start` | stop/start the existing cluster |
| `./rac.sh down` | remove containers and networks (keeps the ASM disks and secrets) |
| `./rac.sh clean` | remove everything, including ASM disks and secrets |

## What gets created

| Component | Details |
|---|---|
| `racnodep1..3` | RAC nodes. Public `10.0.20.170-172`, VIPs `.160-.162`, interconnects `192.168.17.17x` and `192.168.18.17x` |
| `rac-dns` | dnsmasq at `10.0.20.25`. Resolves node, VIP and SCAN names (`racnodepc1-scan` → `.235-.237`) in `example.info` |
| `rac-asm-init` | One-shot job that creates three sparse 20 GB ASM disk files on the shared `rac-asm` volume |
| Networks | `rac_eth0pub1_nw` (public, eth0), `rac_eth1priv1_nw` and `rac_eth2priv2_nw` (private, internal) |
| Secrets | `pwdsecret` and `keysecret`, mounted at `/run/secrets` as the image expects |

The database is `ORCLCDB` with PDB `ORCLPDB` and service `soepdb`, using ASM disk group `+DATA` (external redundancy). All settings are in `.env`.

### Connecting

Port 1521 on node 1 is published to the Docker host:

```bash
sqlplus system/"$(cat secrets/password.txt)"@//localhost:1521/soepdb
```

From inside the cluster network (another container on `rac_eth0pub1_nw` that uses DNS `10.0.20.25`), use the SCAN:
`//racnodepc1-scan.example.info:1521/soepdb`.

## Requirements

- **An x86-64 Linux Docker host. This is the recommended setup.** The image is `linux/amd64` only. Oracle supports RAC in containers on Oracle Linux 8/9 x86-64.
- **About 32 GB RAM for Docker**, which covers 3 nodes of roughly 8-10 GB each. Each node is limited to 16 GB with 32 GB memory+swap (`RAC_NODE_MEMORY*`). Reduce `RAC_SGA_SIZE` and `RAC_PGA_SIZE` if needed.
- **About 70 GB of free disk** for the image, container layers and ASM files. The ASM files are sparse.
- **Docker Engine 28.1+** with Compose v2.36+. The compose file uses `interface_name` and `gw_priority`.
- **cgroup v2.** On SELinux-enforcing hosts, see Oracle's SELinux policy notes.

### Apple Silicon / Docker Desktop

The stack starts on Docker Desktop for Apple Silicon through Rosetta, but Oracle doesn't support Grid Infrastructure under x86 emulation. Expect it to be very slow or to fail. Raise Docker Desktop's memory to at least 32 GB if you try it.

## How this differs from Oracle's Podman instructions

| Podman doc | Here | Why |
|---|---|---|
| `--systemd=always` | `cgroup: host` + `/sys/fs/cgroup` mounted rw + tmpfs `/run` | Docker has no systemd mode. With host cgroupns, cluvfy can also read the container's memory limits. |
| (no `--privileged`) | Not privileged; `systemd-binfmt.service` masked | Privileged systemd unregisters the host's binfmt handlers (Rosetta/QEMU) and breaks every amd64 container until Docker restarts. |
| Per-interface `rp_filter` sysctls | `net.ipv4.conf.all.rp_filter=2` | The interfaces don't exist yet when sysctls are applied. The effective value is max(all, iface). |
| Block devices | ASM disk files on a shared volume, `ASM_ON_NAS=True` | Portable; no host disks needed. All nodes are on one host, so a local volume is shared storage. |
| External DNS server | `rac-dns` container | Self-contained. |
| `podman network connect --ip` | Static `ipv4_address` + `interface_name` | Gives deterministic eth0/eth1/eth2 ordering. |

To use real shared block devices instead, replace the `rac-asm` volume with `devices:` entries. Then remove `ASM_ON_NAS` and `CRS_ASM_DISCOVERY_STRING`, set `CRS_ASM_DEVICE_LIST=/dev/asm-disk1,...`, and drop `rac-asm-init`.

## Troubleshooting

- Setup logs: `./rac.sh logs`. Installer logs are under `/u01/app/oraInventory/logs/` on node 1.
- A failed first setup can't be resumed. Run `./rac.sh down`, then `docker volume rm rac-asm`, then `./rac.sh up`.
- Change the database and OS passwords after setup. The setup password is common to grid, oracle, SYS and SYSTEM.
