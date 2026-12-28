#!/usr/bin/env bats

load java-jre.bash
load helpers.bash

# Major version of the currently active "java", e.g. 21
java_major_version() {
  java -version 2>&1 | head -1 | awk -F'"' '{ print $2 }' | cut -d'.' -f1
}

@test "unit-java_install_unsupported" {
  run java_install "11" 3>&-
  [ "$status" -ne 0 ]
  [[ "$output" == *"not supported"* ]]
}

# shellcheck disable=SC2034,SC2154
@test "unit-java_select_provider_bookworm" {
  osrelease="bookworm"
  java_select_provider "21"
  [ "$javaProvider" = "temurin" ]
  [ "$javaVersion" = "21" ]
  [ -n "$javaFallbackReason" ]
  java_select_provider "25"
  [ "$javaProvider" = "temurin" ]
  [ "$javaVersion" = "25" ]
  [ -n "$javaFallbackReason" ]
  java_select_provider "Temurin17"
  [ "$javaProvider" = "temurin" ]
  [ "$javaVersion" = "17" ]
  [ -z "$javaFallbackReason" ]
}

# shellcheck disable=SC2154
@test "unit-java_select_provider_trixie" {
  if ! is_trixie; then skip "not running on trixie"; fi
  java_select_provider "17"
  [ "$javaProvider" = "temurin" ]
  [ "$javaVersion" = "17" ]
  [ -n "$javaFallbackReason" ]
  java_select_provider "21"
  [ "$javaProvider" = "openjdk" ]
  [ "$javaVersion" = "21" ]
  [ -z "$javaFallbackReason" ]
  java_select_provider "25"
  [ "$javaProvider" = "openjdk" ]
  [ "$javaVersion" = "25" ]
  [ -z "$javaFallbackReason" ]
}

@test "installation-java_install_openjdk17" {
  echo -e "# ${COL_CYAN}$(timestamp) [openHABian] OpenJDK 17 Java is being (test-)installed...${COL_DEF}" >&3
  run java_install "17" 3>&-
  if [ "$status" -ne 0 ]; then echo "$output" >&3; fi
  [ "$status" -eq 0 ]
  run java_major_version
  if [ "$output" != "17" ]; then echo "# expected Java 17, active is: $output" >&3; fi
  [ "$output" = "17" ]
  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] OpenJDK 17 Java installation successful.${COL_DEF}" >&3
}

@test "installation-java_install_openjdk21" {
  echo -e "# ${COL_CYAN}$(timestamp) [openHABian] OpenJDK 21 Java is being (test-)installed...${COL_DEF}" >&3
  run java_install "21" 3>&-
  if [ "$status" -ne 0 ]; then echo "$output" >&3; fi
  [ "$status" -eq 0 ]
  run java_major_version
  if [ "$output" != "21" ]; then echo "# expected Java 21, active is: $output" >&3; fi
  [ "$output" = "21" ]
  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] OpenJDK 21 Java installation successful.${COL_DEF}" >&3
}

@test "installation-java_install_openjdk25" {
  echo -e "# ${COL_CYAN}$(timestamp) [openHABian] OpenJDK 25 Java is being (test-)installed...${COL_DEF}" >&3
  run java_install "25" 3>&-
  if [ "$status" -ne 0 ]; then echo "$output" >&3; fi
  [ "$status" -eq 0 ]
  run java_major_version
  if [ "$output" != "25" ]; then echo "# expected Java 25, active is: $output" >&3; fi
  [ "$output" = "25" ]
  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] OpenJDK 25 Java installation successful.${COL_DEF}" >&3
}

@test "installation-java_install_temurin17" {
  echo -e "# ${COL_CYAN}$(timestamp) [openHABian] Temurin 17 Java is being (test-)installed...${COL_DEF}" >&3
  run java_install "Temurin17" 3>&-
  if [ "$status" -ne 0 ]; then echo "$output" >&3; fi
  [ "$status" -eq 0 ]
  run java_major_version
  if [ "$output" != "17" ]; then echo "# expected Java 17, active is: $output" >&3; fi
  [ "$output" = "17" ]
  echo -e "# ${COL_GREEN}$(timestamp) [openHABian] Temurin 17 Java installation successful.${COL_DEF}" >&3
}

@test "unit-java_unstable_source_remove" {
  mkdir -p "${BATS_TEST_TMPDIR}/sources.list.d" "${BATS_TEST_TMPDIR}/preferences.d"
  local list="${BATS_TEST_TMPDIR}/sources.list.d/java.list"

  run java_unstable_source_remove "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]

  echo "deb http://deb.debian.org/debian/ bookworm main" > "$list"
  run java_unstable_source_remove "$BATS_TEST_TMPDIR"
  [ "$status" -eq 1 ]
  [ -f "$list" ]

  echo "deb [signed-by=/usr/share/keyrings/debian-bookworm.gpg]  http://deb.debian.org/debian/ unstable main" > "$list"
  touch "${BATS_TEST_TMPDIR}/preferences.d/limit-unstable"
  run java_unstable_source_remove "$BATS_TEST_TMPDIR"
  [ "$status" -eq 0 ]
  [ ! -e "$list" ]
  [ ! -e "${BATS_TEST_TMPDIR}/preferences.d/limit-unstable" ]
}
