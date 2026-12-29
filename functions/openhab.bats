#!/usr/bin/env bats

load openhab.bash
load helpers.bash

setup() {
  OPENHAB_CONF="$(mktemp -d)"
  export OPENHAB_CONF
  mkdir -p "${OPENHAB_CONF}/services"
  echo "org.openhab.core:keep=me" > "${OPENHAB_CONF}/services/runtime.cfg"
  openhab_is_installed() { return 0; }
}

teardown() {
  rm -rf "$OPENHAB_CONF"
}

@test "unit-dashboard_add_tile" {
  echo -e "# ${COL_CYAN}$(timestamp) [openHABian] Dashboard tile unit test starting...${COL_DEF}" >&3
  run dashboard_add_tile openhabiandocs
  if [ "$status" -ne 0 ]; then echo "$output" >&3; fi
  [ "$status" -eq 0 ]
  run dashboard_add_tile openhabiandocs
  if [ "$status" -ne 0 ]; then echo "$output" >&3; fi
  [ "$status" -eq 0 ]
  [ "$(grep -c '^org\.openhab\.core\.ui\.tiles:openhabiandocs-link-name=' "${OPENHAB_CONF}/services/runtime.cfg")" -eq 1 ]
  [ "$(grep -c '^org\.openhab\.core\.ui\.tiles:openhabiandocs-link-imageurl=' "${OPENHAB_CONF}/services/runtime.cfg")" -eq 1 ]
  grep -qs '^org\.openhab\.core:keep=me$' "${OPENHAB_CONF}/services/runtime.cfg"
  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] Dashboard tile is replaced, not duplicated.${COL_DEF}" >&3
}

@test "unit-karaf_ssh_host" {
  local runtimeCfg="${OPENHAB_CONF}/services/runtime.cfg"
  local shellCfg="${OPENHAB_CONF}/org.apache.karaf.shell.cfg"
  local example='#org.apache.karaf.shell:sshHost = 0.0.0.0'

  printf 'sshPort = 8101\nsshHost = 127.0.0.1\n' > "$shellCfg"
  printf '# The karaf sshHost parameter configures the bind address\n%s\norg.openhab.core:keep=me\n' "$example" > "$runtimeCfg"
  [ "$(karaf_ssh_host_get "$runtimeCfg" "$shellCfg")" = "127.0.0.1" ]
  # default in shell.cfg: nothing to migrate
  run karaf_ssh_host_migrate "$runtimeCfg" "$shellCfg"
  [ "$status" -eq 1 ]

  # the commented example is replaced, other lines are kept
  karaf_ssh_host_set "0.0.0.0" "$runtimeCfg"
  [ "$(grep -c 'sshHost' "$runtimeCfg")" -eq 2 ]
  grep -qx 'org.apache.karaf.shell:sshHost = 0.0.0.0' "$runtimeCfg"
  grep -qx 'org.openhab.core:keep=me' "$runtimeCfg"
  [ "$(karaf_ssh_host_get "$runtimeCfg" "$shellCfg")" = "0.0.0.0" ]

  # an active setting is replaced, not duplicated
  karaf_ssh_host_set "127.0.0.1,100.64.0.1" "$runtimeCfg"
  [ "$(grep -c '^org.apache.karaf.shell:sshHost' "$runtimeCfg")" -eq 1 ]
  [ "$(karaf_ssh_host_get "$runtimeCfg" "$shellCfg")" = "127.0.0.1,100.64.0.1" ]

  # no example: append
  echo 'org.openhab.core:keep=me' > "$runtimeCfg"
  karaf_ssh_host_set "0.0.0.0" "$runtimeCfg"
  [ "$(tail -1 "$runtimeCfg")" = "org.apache.karaf.shell:sshHost = 0.0.0.0" ]

  # a setting made by an older openHABian in shell.cfg is moved to runtime.cfg
  printf '%s\n' "$example" > "$runtimeCfg"
  printf 'sshPort = 8101\nsshHost = 0.0.0.0\n' > "$shellCfg"
  run karaf_ssh_host_migrate "$runtimeCfg" "$shellCfg"
  [ "$status" -eq 0 ]
  grep -qx 'org.apache.karaf.shell:sshHost = 0.0.0.0' "$runtimeCfg"
  # but never overrides a setting in runtime.cfg
  printf 'org.apache.karaf.shell:sshHost = 192.168.1.2\n' > "$runtimeCfg"
  run karaf_ssh_host_migrate "$runtimeCfg" "$shellCfg"
  [ "$status" -eq 1 ]
  grep -qx 'org.apache.karaf.shell:sshHost = 192.168.1.2' "$runtimeCfg"

  run karaf_ssh_host_set "0.0.0.0" "${OPENHAB_CONF}/missing.cfg"
  [ "$status" -eq 1 ]

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] Console bind address in runtime.cfg verified.${COL_DEF}" >&3
}
