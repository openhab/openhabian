#!/usr/bin/env bats

load system.bash
load helpers.bash

@test "unit-system_timezone" {
  # /etc/localtime wins over a stale timedatectl (e.g. after dpkg-reconfigure tzdata)
  OPENHABIAN_LOCALTIME="${BATS_TEST_TMPDIR}/localtime"
  ln -sf /usr/share/zoneinfo/Europe/London "$OPENHABIAN_LOCALTIME"
  timedatectl() { echo "Europe/Amsterdam"; }
  run system_timezone
  [ "$status" -eq 0 ]
  [ "$output" = "Europe/London" ]

  # no symlink: use timedatectl
  OPENHABIAN_LOCALTIME="${BATS_TEST_TMPDIR}/missing"
  run system_timezone
  [ "$output" = "Europe/Amsterdam" ]

  # nothing at all: a value is still returned (/etc/timezone or UTC)
  timedatectl() { return 1; }
  run system_timezone
  [ "$status" -eq 0 ]
  [ -n "$output" ]

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] System timezone detection passed.${COL_DEF}" >&3
}

@test "unit-openhab_java_timezone_cleanup" {
  local file="${BATS_TEST_TMPDIR}/openhab"

  cat > "$file" <<'EOT'
##   EXTRA_JAVA_OPTS="-Djna.library.path=/lib/arm-linux-gnueabihf/ -Duser.timezone=Europe/Berlin -Dgnu.io.rxtx.SerialPorts=/dev/ttyZWave"
EXTRA_JAVA_OPTS="-Xms192m -Xmx768m -Dxtext.qn.interning=true -Duser.timezone=Europe/London -Duser.timezone=Europe/London"
EOT
  run openhab_java_timezone_cleanup "$file"
  [ "$status" -eq 0 ]
  grep -qx 'EXTRA_JAVA_OPTS="-Xms192m -Xmx768m -Dxtext.qn.interning=true"' "$file"
  # comment lines are left alone
  grep -q '^##.*-Duser.timezone=Europe/Berlin' "$file"
  # nothing left to remove
  run openhab_java_timezone_cleanup "$file"
  [ "$status" -eq 1 ]

  echo 'EXTRA_JAVA_OPTS="-Duser.timezone=Europe/London -Dfoo=bar"' > "$file"
  run openhab_java_timezone_cleanup "$file"
  [ "$status" -eq 0 ]
  grep -qx 'EXTRA_JAVA_OPTS="-Dfoo=bar"' "$file"

  echo 'EXTRA_JAVA_OPTS="-Duser.timezone=Europe/London"' > "$file"
  run openhab_java_timezone_cleanup "$file"
  [ "$status" -eq 0 ]
  grep -qx 'EXTRA_JAVA_OPTS=""' "$file"

  run openhab_java_timezone_cleanup "${BATS_TEST_TMPDIR}/missing"
  [ "$status" -eq 1 ]

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] Removal of -Duser.timezone passed.${COL_DEF}" >&3
}

@test "unit-openhabian_conf_timezone_update" {
  local file="${BATS_TEST_TMPDIR}/openhabian.conf"

  printf 'locales="en_US.UTF-8"\ntimezone=Europe/London\n' > "$file"
  run openhabian_conf_timezone_update "Europe/Amsterdam" "$file"
  [ "$status" -eq 0 ]
  grep -qx 'timezone=Europe/Amsterdam' "$file"
  run grep -q 'London' "$file"
  [ "$status" -ne 0 ]
  grep -qx 'locales="en_US.UTF-8"' "$file"
  # unchanged
  run openhabian_conf_timezone_update "Europe/Amsterdam" "$file"
  [ "$status" -eq 1 ]

  printf '#timezone=Europe/London\n' > "$file"
  run openhabian_conf_timezone_update "Europe/Amsterdam" "$file"
  [ "$status" -eq 0 ]
  [ "$(cat "$file")" = "timezone=Europe/Amsterdam" ]

  printf 'locales="en_US.UTF-8"\n' > "$file"
  run openhabian_conf_timezone_update "Europe/Amsterdam" "$file"
  [ "$status" -eq 0 ]
  grep -qx 'timezone=Europe/Amsterdam' "$file"

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] openhabian.conf timezone update passed.${COL_DEF}" >&3
}

@test "unit-openhab_ui_timezone" {
  local file="${BATS_TEST_TMPDIR}/i18n.config"

  printf ':org.apache.felix.configadmin.revision:=L"4"\nlanguage="de"\nservice.pid="org.openhab.i18n"\ntimezone="Europe/Amsterdam"\n' > "$file"
  run openhab_ui_timezone "$file"
  [ "$output" = "Europe/Amsterdam" ]

  # CRLF line endings as written by openHAB on some systems
  printf 'language="de"\r\ntimezone="Europe/Berlin"\r\n' > "$file"
  run openhab_ui_timezone "$file"
  [ "$output" = "Europe/Berlin" ]

  printf 'language="de"\n' > "$file"
  run openhab_ui_timezone "$file"
  [ -z "$output" ]

  run openhab_ui_timezone "${BATS_TEST_TMPDIR}/missing"
  [ -z "$output" ]

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] openHAB regional settings timezone detection passed.${COL_DEF}" >&3
}
