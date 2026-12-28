#!/usr/bin/env bash

## Function for checking for and installing whiptail.
## This enables the display of the interactive menu used by openHABian.
##
##    whiptail_check()
##
whiptail_check() {
  if ! [[ -x $(command -v whiptail) ]]; then
    echo -n "$(timestamp) [openHABian] Installing whiptail... "
    if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" whiptail; then echo "OK"; else echo "FAILED"; exit 1; fi
  fi
}

## Function for upgrading installed packages from apt.
## Additionally, this also updates Java if an update is available.
##
##    system_upgrade()
##
system_upgrade() {
  local upgradeText="ATTENTION !\\n\\nYou chose upgrade ALL of your operating system software packages in one go.\\nNote this will be a major upgrade and can break your working system.\\n\\n Are you sure this is what you want?\\n"
  local OH4upgradeText="ATTENTION !\\n\\nYou chose to upgrade ALL of your software packages\\nThis is not possible when you are not on one of the current major version of openHAB, OH4 or OH5.\\n\\nIn order to upgrade to openHAB 4 first, use the next menu option 03."

  echo "$(timestamp) [openHABian] Updating repositories and upgrading installed packages..."
  if [[ -n "$INTERACTIVE" ]]; then
    if openhab5_is_installed || openhab4_is_installed; then
      if ! (whiptail --title "Upgrade ALL software" --yes-button "Continue" --no-button "Cancel" --yesno "$upgradeText" 12 80); then echo "CANCELED"; return 1; fi
    else
      whiptail --title "Old openHAB version" --msgbox "$OH4upgradeText" 7 80
      return 1
    fi
  fi

  export DEBIAN_FRONTEND=noninteractive
  comitup_apt_source_update
  if ! apt-get clean --yes -o DPkg::Lock::Timeout="$APTTIMEOUT"; then echo "FAILED"; return 1; fi
  # bad packages may require interactive input despite of this setting so do not mask output (no cond_redirect)
  if ! apt-get upgrade --yes --allow-downgrades -o DPkg::Lock::Timeout="$APTTIMEOUT" -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"; then echo "FAILED"; return 1; fi
  if ! cond_redirect java -version &> /dev/null; then
    update_config_java "21" && java_install "21"
  fi
  unset DEBIAN_FRONTEND
}

## Function for installing basic Linux packages.
##
##    basic_packages()
##
basic_packages() {
  echo -n "$(timestamp) [openHABian] Installing basic can't-be-wrong packages (screen, vim, ...)... "
  dpkg --configure -a --force-confnew  # just in case to ensure apt works

  # removed pkg software-properties-common
  if cond_redirect apt-get -o DPkg::Lock::Timeout="$APTTIMEOUT" install --yes \
    acl arping apt-utils bash-completion bzip2 coreutils \
    curl dirmngr ethtool git htop man-db mc multitail nano nmap lsb-release screen \
    telnet usbutils util-linux vfu vim wget whiptail xz-utils zip; \
  then echo "OK"; else echo "FAILED"; exit 1; fi
}

## Function for installing additional needed Linux packages.
##
##    needed_packages()
##
needed_packages() {
  # Install apt-transport-https - update packages through https repository
  # Install bc/sysstat/jq/moreutils - needed for FireMotD
  # Install avahi-daemon - hostname based discovery on local networks
  # Install python3/python3-pip/python3-wheel/python3-setuptools - for python packages
  echo -n "$(timestamp) [openHABian] Installing additional needed packages... "
  if cond_redirect apt-get -o DPkg::Lock::Timeout="$APTTIMEOUT" install --yes apt-transport-https avahi-daemon bc jq mbpoll \
    moreutils python3 python3-pip python3-wheel python3-setuptools sysstat fontconfig; then echo "OK"; else echo "FAILED"; return 1; fi
  if is_pi_wlan && [[ -z $PREOFFLINE ]]; then
    echo -n "$(timestamp) [openHABian] Installing python3 serial package... "
    if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" python3-smbus python3-serial; then echo "OK"; else echo "FAILED"; fi
    echo -n "$(timestamp) [openHABian] Installing pigpio package... "
    if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" rgpiod; then echo "OK"; else echo "FAILED"; fi
    echo -n "$(timestamp) [openHABian] Installing additional bluetooth packages... "
    if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" bluez python3-dev libbluetooth-dev \
      raspberrypi-sys-mods pi-bluetooth; then echo "OK"; else echo "FAILED"; fi
  fi
}

## Get the timezone of the operating system.
## This is the single source of truth for all timezone settings: openHAB's JVM
## uses it as long as no -Duser.timezone is set in /etc/default/openhab, and
## the timezone in openhabian.conf only mirrors it.
##
##    system_timezone()
##
system_timezone() {
  local tz=""
  local localtime="${OPENHABIAN_LOCALTIME:-/etc/localtime}"   # can be changed for testing

  # /etc/localtime is what Java uses. Read it first: timedatectl may report a
  # stale value when it was changed by other means such as dpkg-reconfigure tzdata.
  if [[ -L $localtime ]]; then
    tz="$(readlink -f "$localtime")"
    if [[ $tz == */zoneinfo/* ]]; then tz="${tz#*/zoneinfo/}"; else tz=""; fi
  fi
  if [[ -z $tz ]]; then tz="$(timedatectl show --property=Timezone --value 2> /dev/null)"; fi
  if [[ -z $tz ]]; then tz="$(cat /etc/timezone 2> /dev/null)"; fi
  echo "${tz:-UTC}"
}

## Remove all -Duser.timezone options from EXTRA_JAVA_OPTS so openHAB's JVM
## uses the timezone of the operating system. Comment lines are left alone.
## Returns 0 if an option was removed, 1 if there was none.
##
##    openhab_java_timezone_cleanup(String file)
##
openhab_java_timezone_cleanup() {
  local file="${1:-/etc/default/openhab}"

  if ! grep -qE '^[[:space:]]*EXTRA_JAVA_OPTS=.*-Duser\.timezone=' "$file" 2> /dev/null; then return 1; fi
  sed -ri -e '/^[[:space:]]*EXTRA_JAVA_OPTS=/{s/[[:space:]]*-Duser\.timezone=[^[:space:]"'"'"']*//g; s/=(["'"'"'])[[:space:]]+/=\1/}' "$file"
}

## Get the timezone set in openHAB's regional settings, empty if none.
##
##    openhab_ui_timezone(String file)
##
openhab_ui_timezone() {
  local file="${1:-${OPENHAB_USERDATA:-/var/lib/openhab}/config/org/openhab/i18n.config}"

  # the file may have CRLF line endings
  sed -n 's|^timezone="\([^"]*\)"[[:space:]]*$|\1|p' "$file" 2> /dev/null | head -1
}

## Set the timezone parameter in openhabian.conf (and the running shell) to the
## given value, if it differs. Returns 0 if the file was changed.
##
##    openhabian_conf_timezone_update(String timezone, String file)
##
openhabian_conf_timezone_update() {
  local tz="$1"
  local file="${2:-/etc/openhabian.conf}"

  if ! [[ -f $file ]] || grep -qFx "timezone=${tz}" "$file"; then return 1; fi
  if grep -qE '^#?timezone=' "$file"; then
    sed -ri -e "s|^#?timezone=.*$|timezone=${tz}|" "$file"
  else
    echo "timezone=${tz}" >> "$file"
  fi
  timezone="$tz"
}

## Restart openHAB if it is running so it picks up a timezone change.
## Interactively ask first, else restart right away.
##
##    openhab_timezone_restart(String reason)
##
openhab_timezone_restart() {
  if ! systemctl is-active --quiet openhab.service 2> /dev/null; then return 0; fi
  if [[ -n $INTERACTIVE ]]; then
    if ! whiptail --title "openHAB restart needed" --yes-button "Restart" --no-button "Later" --yesno "${1}\\n\\nopenHAB only applies the timezone at startup. Restart openHAB now?" 12 80; then
      echo "$(timestamp) [openHABian] openHAB restart needed to apply the timezone, skipped by user."
      return 0
    fi
  fi
  echo -n "$(timestamp) [openHABian] Restarting openHAB to apply the timezone... "
  if cond_redirect systemctl restart openhab.service; then echo "OK"; else echo "FAILED"; return 1; fi
}

## Make all timezone settings follow the operating system timezone:
## keep /etc/timezone and openhabian.conf in sync, remove -Duser.timezone from
## /etc/default/openhab, warn if openHAB's regional settings use another
## timezone and restart openHAB if needed.
## Pass "changed" if the system timezone was just changed.
##
##    timezone_consistency_check(String changed)
##
timezone_consistency_check() {
  local tz
  local uiTz
  local restartReason=""
  local uiText

  tz="$(system_timezone)"
  if [[ -f /etc/timezone ]] && [[ "$(cat /etc/timezone)" != "$tz" ]]; then
    echo "$tz" > /etc/timezone
  fi
  if openhabian_conf_timezone_update "$tz"; then
    echo "$(timestamp) [openHABian] Updated timezone in /etc/openhabian.conf to the system timezone ${tz}."
  fi
  if [[ $1 == "changed" ]] && openhab_is_installed; then
    restartReason="The system timezone was changed to ${tz}."
  fi
  if openhab_java_timezone_cleanup "/etc/default/openhab"; then
    echo "$(timestamp) [openHABian] Removed -Duser.timezone from /etc/default/openhab, openHAB now uses the system timezone ${tz}."
    restartReason="openHABian removed the -Duser.timezone setting from /etc/default/openhab. openHAB now uses the system timezone ${tz}."
  fi
  if [[ -n $restartReason ]]; then openhab_timezone_restart "$restartReason"; fi

  uiTz="$(openhab_ui_timezone "${OPENHAB_USERDATA:-/var/lib/openhab}/config/org/openhab/i18n.config")"
  if [[ -n $uiTz ]] && [[ $uiTz != "$tz" ]]; then
    uiText="openHAB's regional settings use the timezone ${uiTz}, but the system timezone is ${tz}.\\n\\nRules and schedules may run at unexpected times. In the openHAB UI, go to Settings -> Regional Settings and set the timezone to ${tz} or leave it empty. To use another timezone, change the system timezone in menu option 33."
    echo -e "$(timestamp) [openHABian] WARNING: ${uiText//\\n/ }"
    if [[ -n $INTERACTIVE ]]; then
      whiptail --title "Timezone mismatch" --msgbox "$uiText" 14 80
    fi
  fi
  return 0
}

## Function for setting the timezone of the current system.
##
##   The timezone setting will default to the users choice on an INTERACTIVE setup,
## or it will use whatever value is provided in the openhabian.conf file.
##
##   As a last resort, it will default to using the IP geolocation of the user to
## determine the current timezone.
##
##   Afterwards the system timezone is the single source of truth, see
## timezone_consistency_check().
##
##    timezone_setting()
##
timezone_setting() {
  local before

  before="$(system_timezone)"
  # shellcheck source=/etc/openhabian.conf disable=SC2154
  if [[ -n $INTERACTIVE ]]; then
    echo -n "$(timestamp) [openHABian] Setting timezone based on user choice... "
    if dpkg-reconfigure tzdata; then echo "OK ($(system_timezone))"; else echo "FAILED"; return 1; fi
  elif [[ -n $timezone ]]; then
    echo -n "$(timestamp) [openHABian] Setting timezone based on openhabian.conf... "
    if ! running_in_docker && ! running_on_github; then
      if cond_redirect timedatectl set-timezone "$timezone"; then echo "OK ($timezone)"; else echo "FAILED"; return 1; fi
      echo "$timezone" > /etc/timezone
    else
      echo "SKIPPED"
      return 0
    fi
  else
    echo "$(timestamp) [openHABian] Beginning setup of timezone based on IP geolocation... OK"
    if ! dpkg -s 'python3' 'python3-pip' 'python3-wheel' 'python3-setuptools' &> /dev/null; then
      echo -n "$(timestamp) [openHABian] Installing Python for needed packages... "
      if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" python3 python3-pip python3-wheel python3-setuptools; then echo "OK"; else echo "FAILED"; return 1; fi
    fi
    echo -n "$(timestamp) [openHABian] Setting timezone based on IP geolocation... "
    if ! cond_redirect pip3 install --upgrade tzupdate; then echo "FAILED (update tzupdate)"; return 1; fi
    if cond_redirect tzupdate; then echo "OK ($(system_timezone))"; else echo "FAILED"; return 1; fi
  fi

  if [[ "$(system_timezone)" != "$before" ]]; then
    timezone_consistency_check "changed"
  else
    timezone_consistency_check
  fi
}

## Function for setting the locale of the current system.
##
##   The locale setting will default to the users choice on an INTERACTIVE setup,
## or it will use whatever value is provided in the openhabian.conf file.
##
##    locale_setting()
##
locale_setting() {
  local syslocale

  if ! dpkg -s 'locales' &> /dev/null; then
    echo -n "$(timestamp) [openHABian] Installing locales from apt... "
    if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" locales; then echo "OK"; else echo "FAILED"; return 1; fi
  fi

  if [[ -n $INTERACTIVE ]]; then
    echo -n "$(timestamp) [openHABian] Setting locale based on user choice... "
    if ! dpkg-reconfigure locales; then echo "FAILED (reconfigure locales)"; return 1; fi
    if ! syslocale="$(grep "^[[:space:]]*LANG=" /etc/default/locale | sed 's|LANG=||g')"; then echo "FAILED"; return 1; fi
  else
    echo -n "$(timestamp) [openHABian] Setting locale based on openhabian.conf... "
    # shellcheck disable=SC2154,SC2086
    if is_ubuntu; then
      if ! cond_redirect locale-gen $locales; then echo "FAILED (locale-gen)"; return 1; fi
    else
      for loc in $locales; do
         sed -i '/^#[[:space:]]'"${loc}"'/s/^#[[:space:]]//' /etc/locale.gen
      done
      if ! cond_redirect locale-gen; then echo "FAILED (locale-gen)"; return 1; fi
    fi
    # shellcheck disable=SC2154
    syslocale=${system_default_locale:-en_US.UTF-8}
  fi

  if cond_redirect update-locale LANG="${syslocale}" LC_ALL="${syslocale}" LC_CTYPE="${syslocale}" LANGUAGE="${syslocale}"; then echo "OK (reboot required)"; else echo "FAILED"; return 1; fi

  if [[ -n $INTERACTIVE ]]; then
    whiptail --title "Change locale" --msgbox "For the locale change to take effect, please reboot your system now." 11 80
  fi
}

## Function for setting the hostname of the current system.
##
##   The hostname setting will default to the users choice on an INTERACTIVE setup,
## or it will use whatever value is provided in the openhabian.conf file.
##
##    hostname_change()
##
hostname_change() {
  if running_in_docker; then echo "$(timestamp) [openHABian] Setting hostname of the base system... SKIPPED"; return 0; fi

  local newHostname

  if [[ -n $INTERACTIVE ]]; then
    echo -n "$(timestamp) [openHABian] Setting hostname of the base system based on user choice... "
    if ! newHostname="$(whiptail --title "Change hostname" --inputbox "\\nPlease enter the new system hostname (no special characters, no spaces):" 9 80 3>&1 1>&2 2>&3)"; then echo "FAILED"; return 1; fi
    if [[ -z $newHostname ]] || ( echo "$newHostname" | grep -q ' ' ); then
      whiptail --title "Change hostname" --msgbox "The hostname you have entered is not a valid hostname. Please try again." 7 80
      echo "FAILED"
      return 1
    fi
  else
    echo -n "$(timestamp) [openHABian] Setting hostname of the base system based on openhabian.conf... "
    newHostname="${hostname:-openhabian}"
  fi

  if ! cond_redirect hostnamectl set-hostname "$newHostname"; then echo "FAILED (hostnamectl)"; return 1; fi
  if sed -i 's|127.0.1.1.*$|127.0.1.1 '"${newHostname}"'|g' /etc/hosts; then echo "OK"; else echo "FAILED (edit hosts)"; return 1; fi

  if [[ -n $INTERACTIVE ]]; then
    whiptail --title "Change hostname" --msgbox "For the hostname change to take effect, please reboot your system now." 7 80
  fi
}

## Function for adding tuned bash configuration files to the current system.
##
##    bashrc_copy()
##
bashrc_copy() {
  echo -n "$(timestamp) [openHABian] Adding slightly tuned bash configuration files to system... "
  if ! cp "${BASEDIR:-/opt/openhabian}"/includes/generic/bash.bashrc /etc/bash.bashrc; then echo "FAILED (user bashrc)"; return 1; fi
  if ! cp "${BASEDIR:-/opt/openhabian}"/includes/generic/bashrc-root /root/.bashrc; then echo "FAILED (root bashrc)"; return 1; fi
  if ! cp "${BASEDIR:-/opt/openhabian}"/includes/generic/bash_profile /home/"${username:-openhabian}"/.bash_profile; then echo "FAILED (user bash_profile)"; return 1; fi
  if ! cp "${BASEDIR:-/opt/openhabian}"/includes/generic/bash_aliases /home/"${username:-openhabian}"/.bash_aliases; then echo "FAILED (user bash_aliases)"; return 1; fi
  if chown "${username:-openhabian}:${username:-openhabian}" /home/"${username:-openhabian}"/.bash_*; then echo "OK"; else echo "FAILED (permissions)"; return 1; fi
  if ! cp "${BASEDIR:-/opt/openhabian}"/includes/generic/bash_aliases /root/.bash_aliases; then echo "FAILED (root bash_aliases)"; return 1; fi
}

## Function for adding a tuned vim configuration file to the current system.
##
##    vimrc_copy()
##
vimrc_copy() {
  echo -n "$(timestamp) [openHABian] Adding slightly tuned vim configuration file to system... "
  if cp "${BASEDIR:-/opt/openhabian}/includes/vimrc" /etc/vim/vimrc; then echo "OK"; else echo "FAILED"; return 1; fi
}

## Function for adding a mountpoint to the system.
##
##    create_mount(String source, String destination)
##
create_mount() {
  # Docker systemctl replacement does not support mount services, but a
  # container booted with real systemd (e.g. systemd BATS tests) does
  if running_in_docker && ! is_systemd_booted; then
    echo "$(timestamp) [openHABian] Creating mount $2 in '/srv/openhab-${1}'... SKIPPED"
    return 0
  fi

  local destination
  local mountPoint
  local source

  destination="$2"
  mountPoint="$(systemd-escape --path "/srv/openhab-${destination}" --suffix "mount")"
  source="$1"

  echo -n "$(timestamp) [openHABian] Creating mount $source in '/srv/openhab-${destination}'... "
  if ! sed -e 's|%SRC|'"${source}"'|g; s|%DEST|'"${destination}"'|g' "${BASEDIR:-/opt/openhabian}"/includes/srv_mount_template > /etc/systemd/system/"$mountPoint"; then echo "FAILED (sed)"; return 1; fi
  if ! cond_redirect systemctl -q daemon-reload; then echo "FAILED (daemon-reload)"; return 1; fi
  if cond_redirect systemctl enable --now "$mountPoint"; then echo "OK"; else echo "FAILED (enable service)"; return 1; fi
}

## Function for adding openHAB folder mountpoints to the /srv/ folder.
##
##    srv_bind_mounts()
##
srv_bind_mounts() {
  if [[ -f /etc/ztab ]] && [[ $(systemctl is-active zram-config.service) == "active" ]]; then
    echo -n "$(timestamp) [openHABian] Stopping zram service... "
    if cond_redirect systemctl stop zram-config.service; then echo "OK"; else echo "FAILED"; return 1; fi
  fi

  echo -n "$(timestamp) [openHABian] Preparing openHAB folder mounts under '/srv/openhab-*'... "
  cond_redirect umount -q /srv/openhab-{sys,conf,userdata,addons}
  if ! cond_redirect rm -f /etc/systemd/system/srv*.mount; then echo "FAILED (clean mounts)"; return 1; fi
  if ! cond_redirect mkdir -p /srv/openhab-{sys,conf,userdata,addons}; then echo "FAILED (prepare dirs)"; return 1; fi
  if ! cond_redirect cp "${BASEDIR:-/opt/openhabian}"/includes/srv_readme.txt /srv/README.txt; then echo "FAILED (copy readme)"; return 1; fi
  if ! cond_redirect chmod ugo+w /srv /srv/README.txt; then echo "FAILED (permissions for readme)"; return 1; fi

  if ! cond_redirect create_mount "/usr/share/openhab" "sys"; then echo "FAILED (sys)"; return 1; fi
  if ! cond_redirect create_mount "/etc/openhab" "conf"; then echo "FAILED (conf)"; return 1; fi
  if ! cond_redirect create_mount "/var/lib/openhab" "userdata"; then echo "FAILED (userdata)"; return 1; fi
  if cond_redirect create_mount "/usr/share/openhab/addons" "addons"; then echo "OK"; else echo "FAILED (addons)"; return 1; fi

  if [[ -f /etc/ztab ]]; then
    echo -n "$(timestamp) [openHABian] Restarting zram service... "
    if cond_redirect systemctl restart zram-config.service; then echo "OK"; else echo "FAILED"; return 1; fi
  fi
}

## Function for applying common user account permission settings to system folders.
##
##    permissions_corrections()
##
permissions_corrections() {
  local gpioDir="/sys/devices/platform/soc"
  local groups=("audio" "bluetooth" "dialout" "gpio" "tty")
  local openhabFolders=("/etc/openhab" "/var/lib/openhab" "/var/log/openhab" "/usr/share/openhab")
  local openhabHome="/var/lib/openhab"
  local backupsFolder="${OPENHAB_BACKUPS:-/var/lib/openhab/backups}"
  local evccFolder="/var/lib/evcc"
  local privkey="/var/lib/openhab/etc/openhab_rsa"
  local retval=0

  echo -n "$(timestamp) [openHABian] Applying file permissions recommendations... "
  if ! openhab_is_installed; then
    echo "FAILED (please execute after openHAB is installed)"
    return 1
  fi

  # Set Java and arping file capabilites
  cond_echo "\\nSetting Java and arping file capabilites"
  if ! cond_redirect setcap 'cap_net_raw,cap_net_admin=+eip cap_net_bind_service=+ep' "$(realpath "$(command -v java)")"; then echo "FAILED (setcap java)"; fi
  if ! cond_redirect setcap 'cap_net_raw,cap_net_admin=+eip cap_net_bind_service=+ep' /usr/sbin/arping; then echo "FAILED (setcap arping)"; fi

  for pGroup in "${groups[@]}"; do
    if grep -qs "^[[:space:]]*${pGroup}:" /etc/group; then
      if ! cond_redirect usermod --append --groups "$pGroup" openhab ; then echo "FAILED (openhab ${pGroup})"; retval=1; fi
      if ! cond_redirect usermod --append --groups "$pGroup" "${username:-openhabian}"; then echo "FAILED (${username:-openhabian} ${pGroup})"; retval=1; fi
    fi
  done
  if ! cond_redirect usermod --append --groups openhab "${username:-openhabian}"; then echo "FAILED (${username:-openhabian} openhab)"; retval=1; fi

  cond_redirect chown --silent openhab:openhab /srv /opt
  cond_redirect chmod --silent ugo+w /srv
  if ! cond_redirect chown --recursive openhab:openhab "${openhabFolders[@]}"; then echo "FAILED (openhab folders)"; retval=1; fi
  if ! cond_redirect chmod --recursive u+wX,g+wX /opt "${openhabFolders[@]}"; then echo "FAILED (folders)"; retval=1; fi
  if [[ -d "$openhabHome"/.ssh ]]; then
    if ! cond_redirect chmod --recursive go-rwx "$openhabHome"/.ssh; then echo "FAILED (set .ssh access)"; retval=1; fi
  fi
  if ! [[ -d "$backupsFolder" ]]; then
    mkdir -p "$backupsFolder"
  fi
  if ! cond_redirect chown "${username:-openhabian}:openhab" "$backupsFolder"; then echo "FAILED (chown backups folder)"; retval=1; fi
  if ! cond_redirect chmod g+ws "$backupsFolder"; then echo "FAILED (setgid backups folder)"; retval=1; fi

  if ! cond_redirect fix_permissions  "/home/${username:-openhabian}" "${username:-openhabian}:${username:-openhabian}"; then echo "FAILED (${username:-openhabian} chown $HOME)"; retval=1; fi
  if ! cond_redirect setfacl --recursive --remove-all "${openhabFolders[@]}"; then echo "FAILED (reset file access lists)"; retval=1; fi

  if ! cond_redirect fix_permissions /var/log/unattended-upgrades root:root 644 755; then echo "FAILED (unattended upgrades logdir)"; retval=1; fi
  if ! cond_redirect fix_permissions /var/log/samba root:root 640 750; then echo "FAILED (samba logdir)"; retval=1; fi
  if ! cond_redirect fix_permissions /var/log/openhab "openhab:${username:-openhabian}" 664 775; then echo "FAILED (openhab log)"; retval=1; fi

  if mosquitto_is_installed; then
    if ! cond_redirect fix_permissions /etc/mosquitto/passwd "mosquitto:${username:-openhabian}" 640 750; then echo "FAILED (mosquitto passwd permissions)"; retval=1; fi
    if ! cond_redirect fix_permissions /var/log/mosquitto "mosquitto:${username:-openhabian}" 644 755; then echo "FAILED (mosquitto log permissions)"; retval=1; fi
  fi

  if ! [[ -d "$evccFolder" ]]; then
    mkdir -p "$evccFolder"
  fi
  if ! cond_redirect chgrp openhab "$evccFolder"; then echo "FAILED (chown evcc folder)"; retval=1; fi
  if ! cond_redirect chmod g+w "$evccFolder"; then echo "FAILED (set group writable evcc folder)"; retval=1; fi

  if zigbee2mqtt_is_installed; then
    if ! cond_redirect fix_permissions /var/log/zigbee2mqtt "${username:-openhabian}:openhab" 644 755; then echo "FAILED (zigbee2mqtt log permissions)"; retval=1; fi
  fi

  if zram_is_installed; then
    if influxdb_is_installed; then
       if ! cond_redirect fix_permissions /opt/zram/influxdb.bind influxdb:influxdb 664 775; then echo "FAILED (InfluxDB storage on zram)"; retval=1; fi
    fi
    if grafana_is_installed; then
      if ! cond_redirect fix_permissions /opt/zram/log.bind/grafana root:root 644 755; then echo "FAILED (grafana logdir on zram)"; retval=1; fi
    fi
    if mosquitto_is_installed; then
      if ! cond_redirect fix_permissions /opt/zram/log.bind/mosquitto "mosquitto:${username:-openhabian}" 644 755; then echo "FAILED (mosquitto log permissions on zram)"; retval=1; fi
    fi
    if ! cond_redirect fix_permissions /opt/zram/log.bind/samba root:root 640 750; then echo "FAILED (samba logdir on zram)"; retval=1; fi
    if ! cond_redirect fix_permissions /opt/zram/log.bind/openhab "openhab:${username:-openhabian}" 664 775; then echo "FAILED (openhab log on zram)"; retval=1; fi
    if ! cond_redirect fix_permissions /opt/zram/persistence.bind "openhab:${username:-openhabian}" 664 775; then echo "FAILED (persistence on zram)"; retval=1; fi
  fi
  echo "OK"

  if homegear_is_installed; then
    echo -n "$(timestamp) [openHABian] Applying additional file permissions recommendations for Homegear... "
    if ! cond_redirect chown --recursive root:root /etc/homegear; then echo "FAILED (chown)"; retval=1; fi
    if ! (find /etc/homegear -type d -print0 | xargs -0 chmod 755); then echo "FAILED (chmod directories)"; retval=1; fi
    if ! (find /etc/homegear -type f -print0 | xargs -0 chmod 644); then echo "FAILED (chmod files)"; retval=1; fi
    if ! (find /etc/homegear -name "*.key" -print0 | xargs -0 chmod 644); then echo "FAILED (chmod *.key)"; retval=1; fi
    if ! (find /etc/homegear -name "*.key" -print0 | xargs -0 chown homegear:homegear); then echo "FAILED (chown *.key)"; retval=1; fi
    if ! cond_redirect chown homegear:homegear /etc/homegear/rpcclients.conf; then echo "FAILED (chown rpcclients)"; retval=1; fi
    if ! cond_redirect chmod 400 /etc/homegear/rpcclients.conf; then echo "FAILED (chmod rpcclients)"; retval=1; fi
    if ! cond_redirect chown --recursive homegear:homegear /var/log/homegear; then echo "FAILED (chown logs)"; retval=1; fi

    # homeMatic/homegear controller HM-MOD-RPI-PCB uses GPIO 18 to reset HW
    if ! [[ -d ${gpioDir}/gpio18 ]]; then
      echo "18" > /sys/class/gpio/export
      echo "out" > /sys/class/gpio/gpio18/direction
      echo "0" > /sys/class/gpio/gpio18/value
    else
      if ! cond_redirect chgrp --silent --recursive gpio "${gpioDir}/gpio18"; then echo "FAILED (set GPIO 18 group)"; retval=1; fi
      if cond_redirect chmod g+rw --silent --recursive "${gpioDir}/gpio18"; then echo "OK"; else echo "FAILED (set GPIO 18 access)"; retval=1; fi
    fi
  fi

  if [[ -d /opt/habapp ]]; then
    echo -n "$(timestamp) [openHABian] Applying additional file permissions recommendations for HABApp... "
    if cond_redirect fix_permissions "/opt/habapp" 775 775; then echo "OK"; else echo "FAILED (HABApp venv permissions)"; retval=1; fi
  fi

  if [[ -f "${privkey}" ]]; then
    chmod 600 "${privkey}"
  fi
  return $retval
}

## Function for applying miscellaneous system settings.
##
##    misc_system_settings()
##
misc_system_settings() {
  echo -n "$(timestamp) [openHABian] Applying miscellaneous system settings... "

  # Add README.txt note to the end user's home folder
  cond_echo "Creating a README note for end user's home folder"
  echo -e "This is your linux user's \"home\" folder.\\nPlace personal files, programs or scripts here." > "/home/${username:-openhabian}/README.txt"

  # Create a SSH key file for the end user
  cond_echo "Creating SSH key files"
  if ! cond_redirect mkdir -p /home/"${username:-openhabian}"/.ssh; then echo "FAILED (create .ssh)"; return 1; fi
  if ! cond_redirect chmod 700 /home/"${username:-openhabian}"/.ssh; then echo "FAILED (set .ssh permissions)"; return 1; fi
  if ! cond_redirect touch /home/"${username:-openhabian}"/.ssh/authorized_keys; then echo "FAILED (create authorized_keys)"; return 1; fi
  if ! cond_redirect chmod 600 /home/"${username:-openhabian}"/.ssh/authorized_keys; then echo "FAILED (set authorized_keys permissions)"; return 1; fi
  if ! cond_redirect chown -R "${username:-openhabian}:${username:-openhabian}" /home/"${username:-openhabian}"/.ssh; then echo "FAILED (chown .ssh)"; return 1; fi

  if is_raspbian || is_raspios; then
    # By default, systemd logs are kept in volatile memory. Relocate to persistent memory to allow log rotation and archiving
    sed -i '/SystemMax/d' /etc/systemd/journald.conf
    echo -e "SystemMaxUse=50M\\nSystemMaxFileSize=10M\\nSystemMaxFiles=5" >> /etc/systemd/journald.conf
    cond_echo "Creating persistent systemd journal folder location: /var/log/journal"
    if ! cond_redirect mkdir -p /var/log/journal; then echo "FAILED (create /var/log/journal)"; return 1; fi
    if ! cond_redirect systemd-tmpfiles --create --prefix /var/log/journal; then echo "FAILED (systemd-tmpfiles)"; return 1; fi
    cond_echo "Keeping at most 30 days of systemd journal entries"
    if ! cond_redirect journalctl --vacuum-time=30d; then echo "FAILED (journalctl)"; return 1; fi

    if ! running_in_docker; then
      cond_echo "Enabling I2C port"
      if ! grep -qs "^[[:space:]]*dtparam=i2c_arm=" "${CONFIGTXT}"; then echo "dtparam=i2c_arm=on" >> "${CONFIGTXT}"; fi
      if ! grep -qs "^[[:space:]]*dtparam=i2c1=" "${CONFIGTXT}"; then echo "dtparam=i2c1=on" >> "${CONFIGTXT}"; fi
      modprobe i2c_dev
      cond_redirect install -m 755 "${BASEDIR:-/opt/openhabian}"/includes/INA219.py /usr/local/bin/waveshare_ups
    fi
  fi
  # Energy Efficient Ethernet makes some links flap (e.g. RPi 5 with some switches), see #2172
  if ! running_in_docker && [[ -d /etc/NetworkManager/dispatcher.d ]]; then
    cond_echo "Disabling Energy Efficient Ethernet (EEE) on wired interfaces"
    if ! cond_redirect install -m 755 "${BASEDIR:-/opt/openhabian}"/includes/generic/50-disable-eee /etc/NetworkManager/dispatcher.d/; then echo "FAILED (install EEE dispatcher)"; return 1; fi
  fi
  # A distinguishable apt User-Agent
  cond_echo "Setting a distinguishable apt User-Agent"
  if echo "Acquire { http::User-Agent \"Debian APT-HTTP/1.3 openHABian\"; };" > /etc/apt/apt.conf.d/02useragent; then echo "OK"; else echo "FAILED (apt User-Agent)"; return 1; fi
}

## Change system swap size dependent on free space on '/swap' on SD
## ('/var/swap' per default) only used after zram swap is full if zram is enabled.
##
##    change_swapsize()
##
change_swapsize() {
  if ! is_pi; then return 0; fi
  if ! is_trixie; then return 0; fi

  echo -n "$(timestamp) [openHABian] Enabling rpi-swap... "
  if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" rpi-swap; then echo "OK"; else echo "FAILED"; return 1; fi
}

## Reduce the RPi GPU memory to the minimum to allow for the system to utilize
## the maximum amount of memory for Linux operations.
##
##    memory_split()
##
memory_split() {
  if ! is_pi; then return 0; fi
  echo -n "$(timestamp) [openHABian] Setting the GPU memory split down to 16MB for headless system... "
  if grep -qs "^[[:space:]]*gpu_mem" "${CONFIGTXT}"; then
    if cond_redirect sed -i 's|gpu_mem=.*$|gpu_mem=16|g' "${CONFIGTXT}"; then echo "OK"; else echo "FAILED"; return 1; fi
  else
    if echo "gpu_mem=16" >> "${CONFIGTXT}"; then echo "OK"; else echo "FAILED"; return 1; fi
  fi

  sed -i '/^dtoverlay=vc4-f\?kms-v3d/d' "${CONFIGTXT}"
}

## disable or enable framebuffer to provide the maximum amount of memory for Linux operations.
##
##    use_framebuffer()
##
use_framebuffer() {
  if ! is_pi; then
    if [[ -n $INTERACTIVE ]]; then
      whiptail --title "Change framebuffer" --msgbox "Frame buffer parameters can only be changed on Raspberry Pi systems." 7 80
    fi
    return 0;
  fi

  sed -i '/^[[:space:]]*max_framebuffers/d' "${CONFIGTXT}"
  if [[ ${1:-${framebuffer:-enable}} == "enable" ]]; then
    echo -n "$(timestamp) [openHABian] Turning the framebuffer on... "
    if cond_redirect /usr/bin/tvservice -p; then echo "OK"; else echo "FAILED"; fi   # switches HDMI back on
    echo "max_framebuffers=1" >> "${CONFIGTXT}"
  elif [[ ${1:-${framebuffer:-enable}} == "disable" ]]; then
    echo -n "$(timestamp) [openHABian] Turning the framebuffer off... "
    if cond_redirect /usr/bin/tvservice -o; then echo "OK"; else echo "FAILED"; fi   # switches HDMI off
    echo "max_framebuffers=0" >> "${CONFIGTXT}"
  fi
}

## Enable audio output on the RPi
##
##    enable_rpi_audio()
##
enable_rpi_audio() {
  if ! is_pi; then return 0; fi
  echo -n "$(timestamp) [openHABian] Enabling Audio output... "
  if grep -qs "^[[:space:]]*dtparam=audio" "${CONFIGTXT}"; then
    if ! cond_redirect sed -i 's|dtparam=audio.*$|dtparam=audio=on|g' "${CONFIGTXT}"; then echo "FAILED"; return 1; fi
  else
    if ! echo "dtparam=audio=on" >> "${CONFIGTXT}"; then echo "FAILED"; return 1; fi
  fi
  if cond_redirect adduser "${username:-openhabian}" audio; then echo "OK"; else echo "FAILED"; return 1; fi
}

## Configure serial port options on the RPi
##
##    prepare_serial_port()
##
prepare_serial_port() {
  if ! is_pi; then return 0; fi
  if [[ -z $INTERACTIVE ]]; then
    echo "$(timestamp) [openHABian] Serial port setup must be run in interactive mode! Canceling Serial port setup!"
    return 0
  fi

  local introText
  local successText
  local optionOne
  local optionTwo
  local selection

  introText="\\nProceeding with this routine, the serial console normally provided by a Raspberry Pi must be disabled to make serial port become useable by devices like RaZberry, UZB or Busware adapters.\\n\\nOn a Raspberry Pi 3 or 4 the Bluetooth module can be relocated to the mini UART port to allow for proper operation of a RaZberry or other HAT.\\n\\nPlease make your choice:"
  successText="The serial options have successfully been configured!\\n\\nPlease reboot for changes to take effect."
  # Find current settings
  if grep -qs "^[[:space:]]*enable_uart=1" "${CONFIGTXT}"; then optionOne="ON"; else optionOne="OFF"; fi
  if is_pithree || is_pithreeplus || is_pifour; then
    if grep -qsE "^[[:space:]]*dtoverlay=(pi3-)?miniuart-bt" "${CONFIGTXT}"; then
      optionTwo="ON"
    else
      optionTwo="OFF"
    fi
  else
    optionTwo="OFF"
  fi

  echo -n "$(timestamp) [openHABian] Configuring serial port for peripherals... "
  if selection=$(whiptail --title "Prepare serial port" --checklist --separate-output "$introText" 19 75 2 \
  "1"  "Disable serial console to give room for HATs"      $optionOne \
  "2"  "move Bluetooth to mini UART" $optionTwo \
  3>&1 1>&2 2>&3); then echo "OK"; else echo "CANCELED"; return 0; fi


  if [[ $selection == *"1"* ]]; then
    echo -n "$(timestamp) [openHABian] Enabling serial port and disabling serial console... "
    if grep -qs "^[[:space:]]*enable_uart" "${CONFIGTXT}"; then
      if ! cond_redirect sed -i -e 's|^#*.*enable_uart=.*$|enable_uart=1|g' "${CONFIGTXT}"; then echo "FAILED (uart)"; return 1; fi
    else
      if ! (echo "enable_uart=1" >> "${CONFIGTXT}"); then echo "FAILED (uart)"; return 1; fi
    fi
    if ! cond_redirect cp "${CMDLINETXT}" "${CMDLINETXT}.bak"; then echo "FAILED (backup cmdline.txt)"; return 1; fi
    if ! cond_redirect sed -i -e 's|console=tty.*console=tty1|console=tty1|g' "${CMDLINETXT}"; then echo "FAILED (console)"; return 1; fi
    if ! cond_redirect sed -i -e 's|console=serial.*console=tty1|console=tty1|g' "${CMDLINETXT}"; then echo "FAILED (serial)"; return 1; fi
    cond_echo "Disabling serial-getty service"
    if ! cond_redirect systemctl disable --now serial-getty@ttyAMA0.service; then echo "FAILED (disable serial-getty@ttyAMA0.service)"; return 1; fi
    if ! cond_redirect systemctl disable --now serial-getty@serial0.service; then echo "FAILED (disable serial-getty@serial0.service)"; return 1; fi
    if cond_redirect systemctl disable --now serial-getty@ttyS0.service; then echo "OK (reboot required)"; else echo "FAILED (disable serial-getty@ttyS0.service)"; return 1; fi
  else
    if [[ -f "${CMDLINETXT}.bak" ]]; then
      echo -n "$(timestamp) [openHABian] Disabling serial port and enabling serial console... "
      if ! cond_redirect sed -i -e '/^#*.*enable_uart=.*$/d' "${CONFIGTXT}"; then echo "FAILED (uart)"; return 1; fi
      if ! cond_redirect cp "${CMDLINETXT}.bak" "${CMDLINETXT}"; then echo "FAILED (restore cmdline.txt)"; return 1; fi
      if ! cond_redirect rm -f "${CMDLINETXT}.bak"; then echo "FAILED (remove backup)"; return 1; fi
      cond_echo "Enabling serial-getty service"
      if ! cond_redirect systemctl enable --now serial-getty@ttyAMA0.service; then echo "FAILED (enable serial-getty@ttyAMA0.service)"; return 1; fi
      if ! cond_redirect systemctl enable --now serial-getty@serial0.service; then echo "FAILED (enable serial-getty@serial0.service)"; return 1; fi
      if ! cond_redirect systemctl enable --now serial-getty@ttyS0.service; then echo "OK (reboot required)"; else echo "FAILED (enable serial-getty@ttyS0.service)"; return 1; fi
    fi
  fi

  if [[ $selection == *"2"* ]]; then
    if is_pithree || is_pithreeplus || is_pifour || is_pifive; then
      echo -n "$(timestamp) [openHABian] Making Bluetooth use mini-UART... "
      if ! grep -qsE "^[[:space:]]*dtoverlay=(pi3-)?miniuart-bt" "${CONFIGTXT}"; then
        if (echo "dtoverlay=miniuart-bt" >> "${CONFIGTXT}"); then echo "OK (reboot required)"; else echo "FAILED"; return 1; fi
      else
        echo "OK"
      fi
    else
      echo "$(timestamp) [openHABian] Making Bluetooth use mini-UART... SKIPPED"
      return 0
    fi
  else
    if is_pithree || is_pithreeplus || is_pifour || is_pifive && grep -qsE "^[[:space:]]*dtoverlay=(pi3-)?miniuart-bt" "${CONFIGTXT}"; then
      echo -n "$(timestamp) [openHABian] Making Bluetooth use UART... "
      if cond_redirect sed -i -E '/^[[:space:]]*dtoverlay=(pi3-)?miniuart-bt/d' "${CONFIGTXT}"; then echo "OK (reboot required)"; else echo "FAILED"; return 1; fi
    fi
  fi

  whiptail --title "Operation successful" --msgbox "$successText" 9 80
}


## Function for installing the ELElabs EZSP firmware update utility
## Useful to flash various ZigBee controllers that have an Ember chipset.
##
##    ezspUtility_setup
##
##
ezspUtility_setup() {
  local repo="https://github.com/Elelabs/elelabs-zigbee-ezsp-utility"
  # local emberfwrepo="https://github.com/xsp1989/zigbeeFirmware.git"     # for iTead (Sonoff) sticks
  local destdir="/usr/share/openhab"
  local target="Elelabs_EzspFwUtility.py"
  local successText="The ELElabs python tool to flash Ember chipset ZigBee controllers has been successfully installed as ${destdir}/${target}.\\n\\nSee https://github.com/Elelabs/elelabs-zigbee-ezsp-utility#how-to how to use it."
  local temp


  temp="$(mktemp -d "${TMPDIR:-/tmp}"/openhabian.XXXXX)"

  echo -n "$(timestamp) [openHABian] Installing ELElabs firmware flash tool ... "
  cond_redirect git clone "$repo" "$temp"
  if ! cond_redirect pip3 install -r "${temp}"/requirements.txt; then echo "FAILED (install python requirements)"; return 1; fi
  if cond_redirect install -o openhabian -g openhabian -m 755 "$target" "$destdir"; then echo "OK" else echo "FAILED (install .py)"; return 1; fi

  if [[ -n $INTERACTIVE ]]; then
    whiptail --title "Operation successful" --msgbox "$successText" 9 80
  fi
}
