#!/usr/bin/env bats

load helpers.bash

testNonExistingHost() {
  tryUntil "ping -c 1 $1" 10 1
}

testAppearingHost() {
  ( sleep 3; echo "127.0.0.1  $1" >> /etc/hosts ) &

  tryUntil "ping -c 1 $1" 10 1
}

@test "inactive-tryExistingSite" {
  run testAppearingHost thiswillappear
  [ "$status" -eq 7 ]

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] Ping to host appearing after 3 seconds succeeded.${COL_DEF}" >&3
}

@test "inactive-tryNonExistingSite" {
  run testNonExistingHost nothisdoesnotexit
  [ "$status" -eq 0 ]

  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] Pinging to nonexistingsite failed (correctly so).${COL_DEF}" >&3
}

@test "unit-cond_echo" {
  run cond_echo 'Generic Text @!/\1'
  [ "$status" -eq 0 ]
  [[ $output == *'Generic Text @!/\1'* ]]

  SILENT=1
  run cond_echo 'Generic Text @!/\2'
  [ "$status" -eq 0 ]
  [[ $output == '' ]]
}

@test "unit-homegear_key_update" {
  local dir="$BATS_TEST_TMPDIR"
  local list="${dir}/sources.list.d/homegear.list"
  local key="${dir}/homegear-archive-keyring.gpg"
  local url="https://apt.homegear.eu/debian/bookworm/homegear/stable/ bookworm main"
  mkdir -p "${dir}/sources.list.d"
  # no network access and no real key needed
  curl() { echo "key"; }
  gpg() { cat; }

  # Homegear not in use
  run homegear_key_update "$dir" "$dir"
  [ "$status" -eq 0 ]
  [ ! -e "$key" ]

  # missing key
  echo "deb [signed-by=${key}] ${url}" > "$list"
  run homegear_key_update "$dir" "$dir"
  [ "$status" -eq 0 ]
  [ "$(cat "$key")" = "key" ]
  [ "$(stat -c %a "$key")" = "644" ]

  # outdated key
  echo "old" > "$key"
  run homegear_key_update "$dir" "$dir"
  [ "$(cat "$key")" = "key" ]

  # source without signed-by, without and with other options
  echo "deb ${url}" > "$list"
  run homegear_key_update "$dir" "$dir"
  [ "$(cat "$list")" = "deb [signed-by=${key}] ${url}" ]
  echo "deb [arch=arm64] ${url}" > "$list"
  run homegear_key_update "$dir" "$dir"
  [ "$(cat "$list")" = "deb [signed-by=${key} arch=arm64] ${url}" ]

  # user defined key is left alone
  echo "deb [signed-by=${dir}/my.gpg] ${url}" > "$list"
  run homegear_key_update "$dir" "$dir"
  [ "$status" -eq 0 ]
  [ ! -e "${dir}/my.gpg" ]

  # failed download keeps the existing key
  echo "deb [signed-by=${key}] ${url}" > "$list"
  echo "old" > "$key"
  curl() { return 22; }
  run homegear_key_update "$dir" "$dir"
  [ "$status" -eq 1 ]
  [ "$(cat "$key")" = "old" ]
}
