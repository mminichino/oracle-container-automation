# oracle-container-automation
Create a Container with a Database or Database Copy

This is a docker database toolset to create containers that will run either a new Oracle Database instance, import a snapshot of a running instance (in hot backup mode), or create a new instnace from a backup copy. Some components are based on utilities in the Oracle docker-images-master project. This is provided under UPL. This is only a reference sample. It is provided for informational and self-help purposes only. This is provided in good faith, however there is no representation or warranty of any kind, express or implied, regarding the accuracy, adequacy, validity, reliability, availability or completeness of anything contained herein. Under no circumstance shall there be any liability to you for any loss or damage of any kind incurred as a result of the use of these utilities.

It has been tested with Database versions 11.2.0.4, 12.1.0.2, 12.2.0.1, 18c, 19c and 26ai (23.26.1).

The host must have docker installed along with nfs-utils. To run docker as the oracle user, make sure the oracle user is a member of the docker group.

Combine this with [oracle-scripts](https://github.com/mminichino/oracle-scripts) and with the ontap_refresh_clone_oracle_db and ontap_incr_merge_clone playbooks from [ansible-playbooks](https://github.com/mminichino/ansible-playbooks) to create a simple DevOps solution for creating quick database copies for test and development purposes.

To build the image, you must have access to the installation media. For 11.2.0.4 it expects zip files 1 and 2 (of 7) of the patch 13390677 release. Otherwise it accepts the distribution files as downloaded. For 26ai (version `23.26.1`) it expects the 23.26.1.0.0 Linux x86-64 gold image `V1054592-01.zip`. It will install Enterprise Edition. Copy the installation file(s) to the package directory, and then build the docker image:

````
$ ./buildDockerImage.sh -v 19.3.0
````

For Database 26ai, use version `23.26.1`. The image is based on Oracle Linux 8 and the 23ai preinstall package. Note that 26ai does not include EM Express, so port 5500 is not served.

````
$ ./buildDockerImage.sh -v 23.26.1
````

To run a container with a new instance, docker will automatically provision a new volume for the new database. Note the password complexity requirements for 12.2 and higher.

````
$ ./runContainer.sh -v 19.3.0 -s test01 -p 'Password0!'
````

To run a database clone from a snapshot of a database, the database must have its database files on a single NFS share, and its archive logs on another NFS share. Both shares must be mounted to the docker host.

````
$ ./runContainerImport.sh -s test01 -d /oradb/data -l /oradb/arch -p 'Password0!' -v 19.3.0
$ docker logs -f test01
````

To run a database clone from a backup copy, the backup must be available to be mounted in the container (in RMAN COPY format, not RMAN BACKUPSET format). Do not use a backup that may be needed for a restore. Instead use a snapshot copy or a secondary backup copy.

````
$ ./runContainerImage.sh -d /oradb/backup -v 19.3.0 -s test01 -p 'Password0!'
$ docker logs -f test01
````

To stop a container:

````
$ docker stop test01
````

To restart the container:
````
$ docker start test01
````

## Oracle RAC (3 nodes)

The `rac/` directory runs a three-node Oracle RAC 26ai (23.26.1) cluster from Oracle's prebuilt RAC image using Docker Compose. Run `cd rac && ./rac.sh up`. See [rac/README.md](rac/README.md).
