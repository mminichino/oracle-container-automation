# Three-node Oracle RAC 26ai (23.26.1) on Docker

A Docker Compose version of Oracle's [Real Application Clusters container image](https://container-registry.oracle.com/ords/ocr/ba/database/rac). It runs a 3-node cluster on a single Docker host, either Docker Desktop on macOS (Apple Silicon) or Linux x86-64. Image tag: `container-registry.oracle.com/database/rac:23.26.1.0`.

## Quick start

```bash
docker login container-registry.oracle.com   # once; accept the repo terms on the website first
cd rac
./rac.sh up
```

`./rac.sh up` does the following:

1. Copies `.env.example` to `.env` if it doesn't exist.
2. Pulls the image.
3. Generates the encrypted password secrets in `secrets/`. The plaintext password is saved to `secrets/password.txt`.
4. Starts the stack.
5. Follows the setup log until `ORACLE RAC DATABASE IS READY TO USE!`.

A first setup takes about 30–60 minutes on x86-64 and **about 1.5–2 hours on Apple Silicon**.

| Command | Purpose |
|---|---|
| `./rac.sh status` | container health, `crsctl check cluster -all`, `srvctl status database` |
| `./rac.sh logs [n]` | follow `/tmp/orod/oracle_db_setup.log` on node *n* |
| `./rac.sh shell [n]` | shell on node *n* |
| `./rac.sh sql` | `sqlplus / as sysdba` on node 1 |
| `./rac.sh stop` / `start` | stop/start the existing cluster. `start` also works after a Docker restart. |
| `./rac.sh down` | remove containers and networks and detach the ASM loop devices (keeps disks and secrets) |
| `./rac.sh clean` | remove everything, including ASM disks and secrets |

## Requirements

| | macOS (Docker Desktop, Apple Silicon) | Linux x86-64 |
|---|---|---|
| Docker memory | **48 GB** (Settings → Resources), plus 8 GB swap | 48 GB RAM |
| CPUs | 8+ | 8+ |
| Disk | about 80 GB free (image, layers, 60 GB of sparse ASM disks) | same |
| Docker | Docker Desktop with "Use Rosetta for x86_64/amd64 emulation" enabled | Engine 28.1+ with Compose v2.36+ |

Each node runs Grid Infrastructure (about 5 GB) plus a database instance (SGA 2 GB, PGA 1 GB by default). `rac.sh` refuses to start with less than 30 GB.

## What gets created

| Component | Details |
|---|---|
| `racnodep1..3` | RAC nodes. Public `10.0.20.170-172`, VIPs `.160-.162`, interconnects `192.168.17.17x` and `192.168.18.17x` |
| `rac-dns` | dnsmasq at `10.0.20.25`. Resolves node, VIP and SCAN names (`racnodepc1-scan` → `.235-.237`) in `rac.local` |
| `rac-asm-init` | Creates three sparse 20 GB backing files on the `rac-asm` volume and attaches them as `/dev/loop40-42`. The nodes see them as shared block devices `/dev/asm-disk1-3`. It runs on every `up`. |
| Networks | `rac_eth0pub1_nw` (public, eth0), `rac_eth1priv1_nw` and `rac_eth2priv2_nw` (interconnect) |
| Secrets | `pwdsecret` and `keysecret`, mounted at `/run/secrets` as the image expects |

The database is `ORCLCDB` with PDB `ORCLPDB` and service `soepdb`, using ASM disk group `+DATA` (external redundancy). All settings are in `.env`.

### Connecting

Port 1521 on node 1 is published to the Docker host:

```bash
sqlplus system/"$(cat secrets/password.txt)"@//localhost:1521/soepdb
```

Inside the cluster network (another container on `rac_eth0pub1_nw` that uses DNS `10.0.20.25`), use the SCAN `//racnodepc1-scan.rac.local:1521/soepdb`.

## How this differs from Oracle's Podman instructions (and why)

| Oracle's Podman doc | Here | Why |
|---|---|---|
| `--systemd=always` | Private cgroup namespace, remounted rw by the entrypoint (needs `SYS_ADMIN`). tmpfs `/run`. | Docker has no systemd mode. |
| (Podman) | PID 1 env `container=podman`, and `/.dockerenv` removed | Clusterware's `init.ohasd` refuses to start in a container it identifies as Docker on cgroup v2. That's a leftover check from 19c/21c on OL7. Oracle's supported Podman/cgroup v2 code path is the same as the generic-container one. |
| not privileged | Not privileged. `systemd-binfmt` and binfmt_misc units masked. | Privileged systemd unregisters the host's binfmt handlers (Rosetta/QEMU) and breaks every amd64 container until Docker restarts. |
| Block devices | Loop devices backed by files on a volume | ASM rejects plain files on a local filesystem (`ORA-15059`). It accepts files only on NFS. |
| Per-interface `rp_filter` sysctls | `net.ipv4.conf.all.rp_filter=2` | The interfaces don't exist yet when sysctls are applied. The effective value is max(all, iface). |
| External DNS | `rac-dns` container | Self-contained. |
| — | `IGNORE_CRS_PREREQS=true` | Some cluvfy host checks (swap size, `file-max`, shared-storage detection for loop devices) reflect the Docker VM rather than real problems. |
| — | private networks are not `internal: true` | Docker's internal-network firewall rules drop multicast and broadcast, which the interconnect needs. |

### Apple Silicon specifics

The image is `linux/amd64` only and runs under Rosetta. Oracle's Java tools (`gridSetup`, `cluvfy`, `dbca`, `srvctl` and so on) spawn many child processes. Under Rosetta that can deadlock the JVM: every thread ends up blocked in `futex_lock_pi`, and the installer hangs forever. `config/java-launch.sh` is mounted into `/etc/profile.d` and sets `JAVA_TOOL_OPTIONS="-Xint -Djdk.lang.Process.launchMechanism=FORK"`, which avoids the deadlock. It is applied only when Rosetta is detected, so native x86-64 hosts are unaffected. The tools print `Picked up JAVA_TOOL_OPTIONS: ...`, which is harmless.

## Troubleshooting

- **Logs:** setup logs via `./rac.sh logs`. Installer logs are under `/u01/app/oraInventory/logs/`. `root.sh` logs are under `/u01/app/grid/crsdata/<node>/crsconfig/`.
- **Failed first setup:** it can't be resumed. Run `./rac.sh clean`, then `./rac.sh up`.
- **Docker Desktop restart:** loop devices don't survive one. Use `./rac.sh start`, not `docker compose start`, so they're re-attached before the nodes start.
- **Passwords:** change the database and OS passwords after setup. The setup password is common to grid, oracle, SYS and SYSTEM.
