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

@test "unit-karaf_shell" {
  local runtimeCfg="${OPENHAB_CONF}/services/runtime.cfg"
  local shellCfg="${OPENHAB_CONF}/org.apache.karaf.shell.cfg"
  local example='#org.apache.karaf.shell:sshHost = 0.0.0.0'

  printf 'sshPort = 8101\nsshHost = 127.0.0.1\n' > "$shellCfg"
  printf '# The karaf sshHost parameter configures the bind address\n%s\n\norg.openhab.core:keep=me\n' "$example" > "$runtimeCfg"
  [ "$(karaf_shell_get sshHost 127.0.0.1 "$runtimeCfg" "$shellCfg")" = "127.0.0.1" ]
  [ "$(karaf_shell_get sshPort 8101 "$runtimeCfg" "${OPENHAB_CONF}/missing")" = "8101" ]
  # default in shell.cfg: nothing to migrate
  run karaf_shell_migrate "$runtimeCfg" "$shellCfg"
  [ "$status" -eq 1 ]

  # the commented example is replaced, the port goes right after it, other lines are kept
  karaf_shell_set sshHost "0.0.0.0" "$runtimeCfg"
  karaf_shell_set sshPort "8101" "$runtimeCfg"
  [ "$(grep -A1 '^org.apache.karaf.shell:sshHost = 0.0.0.0$' "$runtimeCfg" | tail -1)" = "org.apache.karaf.shell:sshPort = 8101" ]
  [ "$(grep -c 'org.apache.karaf.shell:' "$runtimeCfg")" -eq 2 ]
  grep -qx 'org.openhab.core:keep=me' "$runtimeCfg"
  [ "$(karaf_shell_get sshHost 127.0.0.1 "$runtimeCfg" "$shellCfg")" = "0.0.0.0" ]

  # an active setting is replaced, not duplicated
  karaf_shell_set sshHost "127.0.0.1,100.64.0.1" "$runtimeCfg"
  karaf_shell_set sshPort "8102" "$runtimeCfg"
  [ "$(grep -c '^org.apache.karaf.shell:sshHost' "$runtimeCfg")" -eq 1 ]
  [ "$(grep -c '^org.apache.karaf.shell:sshPort' "$runtimeCfg")" -eq 1 ]
  [ "$(karaf_shell_get sshHost 127.0.0.1 "$runtimeCfg" "$shellCfg")" = "127.0.0.1,100.64.0.1" ]
  [ "$(karaf_shell_get sshPort 8101 "$runtimeCfg" "$shellCfg")" = "8102" ]

  # no console setting at all: append
  echo 'org.openhab.core:keep=me' > "$runtimeCfg"
  karaf_shell_set sshHost "0.0.0.0" "$runtimeCfg"
  [ "$(tail -1 "$runtimeCfg")" = "org.apache.karaf.shell:sshHost = 0.0.0.0" ]

  # settings made by an older openHABian in shell.cfg are moved to runtime.cfg
  printf '%s\n' "$example" > "$runtimeCfg"
  printf 'sshPort = 8102\nsshHost = 0.0.0.0\n' > "$shellCfg"
  run karaf_shell_migrate "$runtimeCfg" "$shellCfg"
  [ "$status" -eq 0 ]
  grep -qx 'org.apache.karaf.shell:sshHost = 0.0.0.0' "$runtimeCfg"
  grep -qx 'org.apache.karaf.shell:sshPort = 8102' "$runtimeCfg"
  # but never override a setting in runtime.cfg
  printf 'org.apache.karaf.shell:sshHost = 192.168.1.2\n' > "$runtimeCfg"
  run karaf_shell_migrate "$runtimeCfg" "$shellCfg"
  [ "$status" -eq 1 ]
  [ "$(cat "$runtimeCfg")" = "org.apache.karaf.shell:sshHost = 192.168.1.2" ]

  run karaf_shell_set sshHost "0.0.0.0" "${OPENHAB_CONF}/missing.cfg"
  [ "$status" -eq 1 ]

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] Console settings in runtime.cfg verified.${COL_DEF}" >&3
}
