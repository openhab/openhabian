#!/usr/bin/env bash

## Install Java version from dpkg repositories dynamically.
## This function is a wrapper for the OpenJDK and Adoptium Eclipse Temurin JDK install functions.
## Valid arguments: "17", "21", "25", "Temurin17", "Temurin21"
## Where the distribution has no suitable OpenJDK package, Temurin is installed
## instead (see java_select_provider).
##
## java_install(String version)
##
java_install() {
  local rc=0
  local sidSource=""
  local msg

  case "$1" in
    17|21|25|Temurin17|Temurin21) ;;
    *) echo "$(timestamp) [openHABian] Java version '${1}' is not supported, valid options are: 17, 21, 25, Temurin17, Temurin21. FAILED"; return 1;;
  esac

  java_select_provider "$1"

  if java_unstable_source_remove "/etc/apt"; then sidSource="yes"; fi

  if [[ -n $javaFallbackReason ]] || [[ -n $sidSource ]]; then
    msg=""
    if [[ -n $javaFallbackReason ]]; then
      msg="${javaFallbackReason}\nopenHABian installs Eclipse Temurin ${javaVersion} from the Adoptium repository instead."
    fi
    if [[ -n $sidSource ]]; then
      msg="${msg:+${msg}\n\n}An earlier openHABian version added Debian unstable (sid) as a package source to install Java. This may have upgraded system packages such as libc6 to unstable versions, which no longer get regular updates.\nopenHABian has removed that package source now. Packages already installed from unstable stay installed.\nWe recommend to reinstall with the current openHABian image and restore your configuration."
    fi
    echo -e "$(timestamp) [openHABian] ${msg//\\n/ }"
    if [[ -n $INTERACTIVE ]]; then
      whiptail --title "Java installation" --msgbox "$msg" 16 80
    fi
  fi

  if openhab_is_running; then
    cond_redirect systemctl stop openhab.service
  fi

  if [[ -d /opt/jdk ]]; then
    java_alternatives_reset
    rm -rf /opt/jdk
  fi
  if [[ $javaProvider == "temurin" ]]; then
    adoptium_install_apt "$javaVersion" || rc=1
  else
    openjdk_install_apt "$javaVersion" || rc=1
  fi

  if openhab_is_installed; then
    cond_redirect systemctl restart openhab.service
  fi
  return $rc
}

## Remove the Debian unstable (sid) package source.
## Older openHABian versions installed OpenJDK on bookworm from there. That can
## pull base packages such as libc6 from sid.
## Returns 0 if the source was removed, 1 if there was nothing to remove.
##
##    java_unstable_source_remove(String aptDir)
##
java_unstable_source_remove() {
  local aptDir="$1"

  if ! grep -qsE "^[[:space:]]*deb.*[[:space:]]unstable[[:space:]]" "${aptDir}/sources.list.d/java.list"; then return 1; fi
  rm -f "${aptDir}/sources.list.d/java.list" "${aptDir}/preferences.d/limit-unstable"
}

## Decide which JVM package provides the requested Java version.
## Sets javaProvider ("openjdk" or "temurin"), javaVersion (major version) and
## javaFallbackReason (empty unless Temurin replaces an unavailable OpenJDK).
##  - trixie has no OpenJDK 17
##  - bookworm has no OpenJDK 21 or 25; the Debian unstable packages need a newer
##    libc6 and would pull base system packages from unstable
##
##    java_select_provider(String version)
##
java_select_provider() {
  javaVersion="${1/Temurin/}"
  javaFallbackReason=""
  if [[ $1 == Temurin* ]]; then
    javaProvider="temurin"
  elif [[ $1 == "17" ]] && is_trixie; then
    javaProvider="temurin"
    javaFallbackReason="OpenJDK 17 is not available in Debian trixie."
  elif [[ $1 == "21" || $1 == "25" ]] && is_bookworm; then
    javaProvider="temurin"
    javaFallbackReason="OpenJDK ${1} is not available in Debian bookworm."
  else
    javaProvider="openjdk"
  fi
}

## Make the given JVM the active "java" in update-alternatives.
## Valid arguments: "openjdk" or "temurin", followed by the major version
##
##    java_alternatives_select(String provider, String version)
##
java_alternatives_select() {
  local javaBin

  if [[ $1 == "temurin" ]]; then
    javaBin="$(update-alternatives --list java 2>/dev/null | grep -E "/temurin-${2}-jre-[^/]+/bin/java$" | head -1)"
  else
    javaBin="$(update-alternatives --list java 2>/dev/null | grep -E "/java-${2}-openjdk-[^/]+/bin/java$" | head -1)"
  fi
  if [[ -z $javaBin ]]; then echo "FAILED (no ${1} ${2} java alternative found)"; return 1; fi
  cond_redirect update-alternatives --set java "$javaBin"
}

## Install packages without any interactive question: keep locally modified
## config files (e.g. /etc/login.defs) instead of waiting for user input.
##
##    java_apt_install(String package...)
##
java_apt_install() {
  DEBIAN_FRONTEND=noninteractive apt-get install --yes -o DPkg::Lock::Timeout="${APTTIMEOUT:-60}" \
    -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold" "$@"
}

## Fetch Adoptium Eclipse Temurin JDK builds (AdoptOpenJDK) using APT repository.
##
##    adoptium_fetch_apt()
##
adoptium_fetch_apt() {
  local keyName="adoptium"
  local URL="https://openems.io/download/"
  local cachedir="/var/cache/apt/archives"
  local pkgfile="temurin-21-jre-armhf_21.0.6+2.deb"
  local cachefile="temurin-21-jre_21.0.6+2_armhf.deb"


  echo -n "$(timestamp) [openHABian] Fetching Adoptium Eclipse Temurin JDK... "
  if ! cond_redirect add_keys "https://packages.adoptium.net/artifactory/api/gpg/key/public" "$keyName"; then echo "FAILED (add keys)"; return 1; fi
  local codename="${osrelease:-$(. /etc/os-release 2>/dev/null && echo "$VERSION_CODENAME")}"
  echo "deb [signed-by=/usr/share/keyrings/${keyName}.gpg] https://packages.adoptium.net/artifactory/deb ${codename:-trixie} main" > /etc/apt/sources.list.d/adoptium.list
  if ! cond_redirect apt-get update; then echo "FAILED (update apt lists)"; return 1; fi

  if ! cond_redirect apt-get install --download-only --yes "adoptium-ca-certificates"; then echo "FAILED"; return 1; fi

  # if on 32 bit OS, install unsupported Adoptium 32 bit from OpenEMS community project
  if [[ $1 == "21" ]] && [[ $(getconf LONG_BIT) == 32 ]]; then
    if ! cond_redirect wget -nv -O "${cachedir}/${cachefile}" "${URL}/${pkgfile}"; then echo "FAILED (download JVM pkg)"; rm -f "${cachedir}/${cachefile}"; return 1; fi
  else
    if ! cond_redirect dpkg --configure -a --force-confold; then echo "FAILED (dpkg)"; return 1; fi
    if cond_redirect apt-get install --download-only --yes "temurin-${1:-21}-jre"; then echo "OK"; else echo "FAILED"; return 1; fi
  fi
}

## Install Adoptium Eclipse Temurin JDK builds (AdoptOpenJDK) using APT repository.
##
##    adoptium_install_apt()
##
adoptium_install_apt() {
  local cachedir="/var/cache/apt/archives"
  local cachefile="temurin-21-jre_21.0.6+2_armhf.deb"
  local Java32bitMsg="You are still running a 32 bit operating system. There is no regular Java Virtual machine available.\\nWe've installed an experimental package for you but note this is unsupported by openHABian and the openHAB project.\\nWe ask you to migrate (reinstall) to a 64bit OS as soon as possible. See openHAB 5 release notes."


  if ! dpkg -s "temurin-${1}-jre" &> /dev/null; then # Check if already is installed
    if ! adoptium_fetch_apt "$1"; then return 1; fi
    echo -n "$(timestamp) [openHABian] Installing Adoptium Eclipse Temurin JDK... "
    cond_redirect java_alternatives_reset
    if ! cond_redirect java_apt_install adoptium-ca-certificates; then echo "FAILED (install Java certificate)"; return 1; fi
    if ! cond_redirect java_apt_install java-common libxi6 libxrender1 libxtst6; then echo "FAILED (install Java commons)"; return 1; fi
    if [[ $(getconf LONG_BIT) == 32 ]]; then
      if ! cond_redirect dpkg -i --force-confold "${cachedir}/${cachefile}"; then echo "FAILED (install experimental JVM pkg)"; return 1; fi
      if [[ -n "$INTERACTIVE" ]]; then
        whiptail --title "unsupported JVM was installed" --msgbox "${Java32bitMsg}" 9 80
      fi
    else
      # this will NOT work when cached pkg file is there but not indexed by apt
      if cond_redirect java_apt_install "temurin-${1}-jre"; then echo "OK"; else echo "FAILED"; return 1; fi
    fi
  else
    echo -n "$(timestamp) [openHABian] Reconfiguring Adoptium Eclipse Temurin JDK... "
    if cond_redirect dpkg-reconfigure "temurin-${1}-jre"; then echo "OK"; else echo "FAILED"; return 1; fi
  fi
  java_alternatives_select "temurin" "$1"
}

## Fetch OpenJDK using APT repository.
##
##    openjdk_fetch_apt()
##
openjdk_fetch_apt() {
  echo -n "$(timestamp) [openHABian] Fetching OpenJDK ${1}... "
  if ! cond_redirect apt-get update; then echo "FAILED (update apt lists)"; return 1; fi
  if ! cond_redirect dpkg --configure -a --force-confold; then echo "FAILED (dpkg)"; return 1; fi
  if cond_redirect apt-get install --download-only --yes "openjdk-${1}-jre-headless"; then echo "OK"; else echo "FAILED (download)"; return 1; fi
}

## Install OpenJDK using APT repository.
##
##    openjdk_install_apt()
##
openjdk_install_apt() {
  if ! dpkg -s "openjdk-${1}-jre-headless" &> /dev/null; then # Check if already is installed
    if ! openjdk_fetch_apt "$1"; then return 1; fi
    echo -n "$(timestamp) [openHABian] Installing OpenJDK ${1}... "
    if cond_redirect java_apt_install "openjdk-${1}-jre-headless"; then echo "OK"; else echo "FAILED"; return 1; fi
  else
    echo -n "$(timestamp) [openHABian] Reconfiguring OpenJDK ${1}... "
    if cond_redirect dpkg-reconfigure "openjdk-${1}-jre-headless"; then echo "OK"; else echo "FAILED"; return 1; fi
  fi
  java_alternatives_select "openjdk" "$1"
}

## Reset Java in update-alternatives
##
##    java_alternatives_reset()
##
java_alternatives_reset() {
  local jdkBin

  jdkBin="$(find /opt/jdk/*/bin ... -print -quit)"
  if [[ -z "$jdkBin" ]]; then
    return 0
  fi

  # shellcheck disable=SC2016
  cond_redirect find "$jdkBin" -maxdepth 1 -perm -111 -type f -exec bash -c 'update-alternatives --quiet --remove-all $(basename {})' \;
}
