cookbook-seaweedfs CHANGELOG
===============

## 2.1.5

  - Miguel Negrón
    - [019e7bb] Merge pull request #12 from redBorder/bugfix/#28098_s3_init_conf_permissions
  - manegron
    - [f70bd52] Make the templates with the S3 keys readable only by root

## 2.1.4

  - Miguel Negrón
    - [a943041] Merge pull request #11 from redBorder/improvement/#28026_cookbook_sbom_deps
  - manegron
    - [dd9d69d] Add the cookbook dependencies and the installed packages to the SBOM

## 2.1.3

  - Miguel Negrón
    - [ca356ca] Merge pull request #10 from redBorder/improvement/#28023_actions_node24
  - manegron
    - [9f8b829] Update the pinned actions to their Node 24 versions

## 2.1.2

  - Miguel Negrón
    - [addcc69] Merge pull request #6 from redBorder/improvement/#27985_pin_ci_tools
  - manegron
    - [dbc902e] Pin the CI tools and restrict the workflow token

## 2.1.1

  - Miguel Negrón
    - [6c40c15] Merge pull request #5 from redBorder/feature/sbom
  - manegron
    - [6c40c15] Generate the SBOM and the vulnerability report of each release

## 2.1.0

  - Miguel Negrón
    - [48fc875] Merge pull request #4 from redBorder/improvement/#27592_cluster_members
  - manegron
    - [48fc875] Merge pull request #4 from redBorder/improvement/#27592_cluster_members
    - [b3447c9] Shrink seaweedfs masters and replication only for retired managers
    - [3255a6d] Never shrink seaweedfs masters or replication automatically

## 2.0.0

  - Miguel Negrón
    - [9aa4457] Merge pull request #2 from redBorder/improvement/#27292_remove_consul
  - manegron
    - [9aa4457] Merge pull request #2 from redBorder/improvement/#27292_remove_consul
    - [681543c] Remove consul dependencies

## 1.0.0

  - First version: SeaweedFS cluster (master, volume, filer + S3) replacing cookbook-minio
