#!/usr/bin/env bash

## Install code needed to compile zram tools at installation time this
## can be called standalone from build.bash or during install from init_zram_mounts().
## The argument is the destination directory.
##
##    install_zram_code(String dir)
##
install_zram_code() {
  local zramGit="https://github.com/ecdye/zram-config"

  echo -n "$(timestamp) [openHABian] Installing zram code... "
  if ! cond_redirect mkdir -p "$1"; then echo "FAILED (create directory)"; return 1; fi

  if [[ -d "${1}/zram-config" ]]; then
    if cond_redirect update_git_repo "${1}/zram-config" "openHAB"; then echo "OK"; else echo "FAILED (update zram)"; return 1; fi
  else
    if cond_redirect git clone --recurse-submodules --branch "openHAB" "$zramGit" "$1"/zram-config; then echo "OK"; else echo "FAILED (clone zram)"; return 1; fi
  fi
}

## Setup zram for openHAB specific usage
## Valid arguments: "install" or "uninstall"
##
##    init_zram_mounts(String option)
##
init_zram_mounts() {
  if ! is_arm; then return 0; fi

  local introText="You are about to activate the zram feature.\\nBe aware you do this at your own risk of data loss.\\nPlease check out the \"zram status\" thread at https://community.openhab.org/t/zram-status/80996 before proceeding."
  local lowMemText="Your system has less than 1 GB of RAM. It is definitely NOT recommended to run zram (AND openHAB) on your box. If you proceed now you will do so at your own risk!"
  local zramInstallLocation="/opt/zram"

  if ! dpkg -s 'meson' &> /dev/null; then
    echo -n "$(timestamp) [openHABian] Installing zram required package (meson)... "
    if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" meson; then echo "OK"; else echo "FAILED"; return 1; fi
  fi

  # zram-config needs getfattr and setfattr to repair files damaged by overlayfs metacopy, without them it skips the repair
  if [[ $1 != "uninstall" ]] && ! dpkg -s 'attr' &> /dev/null; then
    echo -n "$(timestamp) [openHABian] Installing zram required package (attr)... "
    if cond_redirect apt-get install --yes -o DPkg::Lock::Timeout="$APTTIMEOUT" attr; then echo "OK"; else echo "FAILED"; return 1; fi
  fi

  if [[ $1 == "install" ]] && ! zram_is_installed; then
    if [[ -n $INTERACTIVE ]]; then
      # display warn disclaimer and point to zram status thread on forum
      if ! (whiptail --title "Install zram" --yes-button "Continue" --no-button "Cancel" --yesno "$introText" 10 80); then echo "CANCELED"; return 0; fi
      # double check if there's enough RAM to run zram
      if has_lowmem; then
        if ! (whiptail --title "WARNING, continue?" --yes-button "REALLY Continue" --no-button "Cancel" --yesno --defaultno "$lowMemText" 10 80); then echo "CANCELED"; return 0; fi
      fi
    fi

    install_zram_code "$zramInstallLocation"

    echo -n "$(timestamp) [openHABian] Setting up OverlayFS... "
    rm -rf "$zramInstallLocation"/zram-config/overlayfs-tools/builddir
    if ! cond_redirect meson setup "$zramInstallLocation"/zram-config/overlayfs-tools/builddir "$zramInstallLocation"/zram-config/overlayfs-tools; then echo "FAILED (meson setup)"; return 1; fi
    if ! cond_redirect meson compile -C "$zramInstallLocation"/zram-config/overlayfs-tools/builddir; then echo "FAILED (meson compile)"; return 1; fi
    if cond_redirect meson install -C "$zramInstallLocation"/zram-config/overlayfs-tools/builddir; then echo "OK"; else echo "FAILED (meson install)"; return 1; fi

    echo -n "$(timestamp) [openHABian] Setting up zram... "
    if ! cond_redirect mkdir -p /usr/local/lib/zram-config/; then echo "FAILED (create directory)"; return 1; fi
    if ! cond_redirect install -m 755 "$zramInstallLocation"/zram-config/zram-config /usr/local/sbin; then echo "FAILED (zram-config)"; return 1; fi
    if has_highmem; then
      if ! cond_redirect install -m 644 "${BASEDIR:-/opt/openhabian}"/includes/ztab-lm /etc/ztab; then echo "FAILED (ztab)"; return 1; fi
    else
      if ! cond_redirect install -m 644 "${BASEDIR:-/opt/openhabian}"/includes/ztab /etc/ztab; then echo "FAILED (ztab)"; return 1; fi
    fi

    if ! cond_redirect install -m 644 "$zramInstallLocation"/zram-config/service/SystemD/zram-config.service /etc/systemd/system/zram-config.service; then echo "FAILED (install zram-config.service)"; return 1; fi
    if ! cond_redirect install -m 755 "${BASEDIR:-/opt/openhabian}"/includes/zram-sync /usr/local/sbin; then echo "FAILED (install ZRAM sync script)"; return 1; fi
    if ! cond_redirect install -m 644 "${BASEDIR:-/opt/openhabian}/includes/SD"/zsync.* /etc/systemd/system/; then echo "FAILED (install ZRAM sync service)"; return 1; fi
    # issue with openhab log stopping due to log4j2
    #if ! cond_redirect systemctl enable --now zsync.timer &> /dev/null; then echo "FAILED (enable zram sync timer)"; return 1; fi

    if ! cond_redirect mkdir -p /usr/local/share/zram-config/log; then echo "FAILED (create directory)"; return 1; fi
    if ! cond_redirect ln -s /usr/local/share/zram-config/log /var/log/zram-config; then echo "FAILED (link directory)"; return 1; fi
    if cond_redirect install -m 644 "$zramInstallLocation"/zram-config/service/zram-config.logrotate /etc/logrotate.d/zram-config; then echo "OK"; else echo "FAILED (logrotate)"; return 1; fi
    echo "ReadWritePaths=/usr/local/share/zram-config/log" >> /lib/systemd/system/logrotate.service

    if [[ -f /etc/systemd/system/find3server.service ]]; then
      echo -n "$(timestamp) [openHABian] Adding FIND3 to zram... "
      if cond_redirect sed -i '/^.*persistence.*$/a dir	zstd		150M		350M		/opt/find3/server/main		/find3.bind' /etc/ztab; then echo "OK"; else echo "FAILED (sed)"; return 1; fi
    fi
    if [[ -f /lib/systemd/system/influxdb.service ]]; then
      echo -n "$(timestamp) [openHABian] Adding InfluxDB to zram... "
      if cond_redirect sed -i '/^.*persistence.*$/a dir	zstd		150M		350M		/var/lib/influxdb		/influxdb.bind' /etc/ztab; then echo "OK"; else echo "FAILED (sed)"; return 1; fi
    fi

    nginx_is_installed && mkdir -p /var/log/nginx   # ensure it exists on lowerfs else nginx may fail to start if zram is not synced after nginx install

    if ! openhab_is_installed; then
      echo -n "$(timestamp) [openHABian] Removing openHAB persistence from zram... "
      if cond_redirect sed -i '/^.*persistence.*$/d' /etc/ztab; then echo "OK"; else echo "FAILED (sed)"; return 1; fi
    fi

    echo -n "$(timestamp) [openHABian] Setting up zram service... "
    if ! cond_redirect systemctl -q daemon-reload; then echo "FAILED (daemon-reload)"; return 1; fi

    if ! running_in_docker && ! running_on_github; then
      if ! cond_redirect systemctl mask unattended-upgrades.service; then echo "FAILED (mask unattended upgrades service)"; return 1; fi
    fi
    if cond_redirect systemctl enable --now zram-config.service; then echo "OK"; else echo "FAILED (enable service)"; return 1; fi
    zram_reset_store "/etc/openhabian.conf"
  elif [[ $1 == "uninstall" ]]; then
    echo -n "$(timestamp) [openHABian] Removing zram service... "
    if ! cond_redirect systemctl stop zram-config.service zsync.service; then echo "FAILED (stop zram)"; return 1; fi
    if ! cond_redirect systemctl disable zram-config.service zsync.service; then echo "FAILED (disable service)"; return 1; fi
    if ! cond_redirect rm -f "/etc/systemd/system/{zram-config,zsync}.service"; then echo "FAILED (remove service)"; return 1; fi
    if ! cond_redirect sed -i '\|^ReadWritePaths=/usr/local/share/zram-config/log$|d' /lib/systemd/system/logrotate.service; then echo "FAILED (sed)"; return 1; fi
    if ! running_in_docker && ! running_on_github; then
      if ! cond_redirect systemctl unmask unattended-upgrades.service; then echo "FAILED (unmask unattended upgrades service)"; return 1; fi
    fi
    if cond_redirect systemctl -q daemon-reload; then echo "OK"; else echo "FAILED (daemon-reload)"; return 1; fi

    echo -n "$(timestamp) [openHABian] Removing zram... "
    if ! cond_redirect rm -f /usr/local/sbin/zram-config; then echo "FAILED (zram-config)"; return 1; fi
    if ! cond_redirect rm -f /etc/ztab; then echo "FAILED (ztab)"; return 1; fi
    if ! cond_redirect rm -rf /usr/local/share/zram-config; then echo "FAILED (zram-config share)"; return 1; fi
    if ! cond_redirect rm -rf /usr/local/lib/zram-config; then echo "FAILED (zram-config lib)"; return 1; fi
    if ! cond_redirect rm -f /var/log/zram-config; then echo "FAILED (zram-config link)"; return 1; fi
    if cond_redirect rm -f /etc/logrotate.d/zram-config; then echo "OK"; else echo "FAILED (logrotate)"; return 1; fi
  elif zram_is_installed; then
    echo -n "$(timestamp) [openHABian] Updating zram service... "
    if ! cond_redirect systemctl stop zram-config.service; then echo "FAILED (stop zram)"; return 1; fi
    if ! cond_redirect mkdir -p /usr/local/lib/zram-config/; then echo "FAILED (create directory)"; return 1; fi
    if ! [[ -d "$zramInstallLocation/zram-config/overlayfs-tools/.git" ]]; then
      rm -rf "$zramInstallLocation/zram-config/overlayfs-tools"
    fi
    if ! cond_redirect install_zram_code "$zramInstallLocation"; then echo "FAILED (update)"; return 1; fi
    if ! cond_redirect install -m 755 "$zramInstallLocation"/zram-config/zram-config /usr/local/sbin; then echo "FAILED (zram-config)"; return 1; fi
    if ! cond_redirect install -m 644 "$zramInstallLocation"/zram-config/service/SystemD/zram-config.service /etc/systemd/system/zram-config.service; then echo "FAILED (install zram-config.service)"; return 1; fi
    if ! cond_redirect install -m 755 "${BASEDIR:-/opt/openhabian}"/includes/zram-sync /usr/local/sbin; then echo "FAILED (install ZRAM sync script)"; return 1; fi
    if cond_redirect install -m 644 "${BASEDIR:-/opt/openhabian}/includes/SD"/zsync.* /etc/systemd/system/; then echo "OK"; else echo "FAILED (install ZRAM sync service)"; return 1; fi

    echo -n "$(timestamp) [openHABian] Updating OverlayFS... "
    if ! cond_redirect rm -f /usr/local/lib/zram-config/overlay; then echo "FAILED (remove old overlay)"; return 1; fi    # remove old location of overlay binary this can probably be removed in the future
    rm -rf "$zramInstallLocation"/zram-config/overlayfs-tools/builddir
    if ! cond_redirect meson setup "$zramInstallLocation"/zram-config/overlayfs-tools/builddir "$zramInstallLocation"/zram-config/overlayfs-tools; then echo "FAILED (meson setup)"; return 1; fi
    if ! cond_redirect meson compile -C "$zramInstallLocation"/zram-config/overlayfs-tools/builddir; then echo "FAILED (meson compile)"; return 1; fi
    if cond_redirect meson install -C "$zramInstallLocation"/zram-config/overlayfs-tools/builddir; then echo "OK"; else echo "FAILED (meson install)"; return 1; fi

    echo -n "$(timestamp) [openHABian] Updating zram logging files... "
    if ! cond_redirect mkdir -p /usr/local/share/zram-config/log; then echo "FAILED (create directory)"; return 1; fi
    if ! [[ -h /var/log/zram-config ]]; then
      if ! cond_redirect ln -s /usr/local/share/zram-config/log /var/log/zram-config; then echo "FAILED (link directory)"; return 1; fi
    fi
    if ! cond_redirect install -m 644 "$zramInstallLocation"/zram-config/service/zram-config.logrotate /etc/logrotate.d/zram-config; then echo "FAILED (logrotate)"; return 1; fi
    if ! grep -qs "ReadWritePaths=/usr/local/share/zram-config/log" /lib/systemd/system/logrotate.service; then
      echo "ReadWritePaths=/usr/local/share/zram-config/log" >> /lib/systemd/system/logrotate.service
    fi
    if ! cond_redirect systemctl -q daemon-reload; then echo "FAILED (daemon-reload)"; return 1; fi
    if cond_redirect systemctl restart zram-config.service; then echo "OK"; else echo "FAILED (start service)"; return 1; fi
    zram_reset_store "/etc/openhabian.conf"
  else
    echo "$(timestamp) [openHABian] Refusing to update zram as it is not installed, please install and then try again... EXITING"
    return 1
  fi
}

## Remember in openhabian.conf that the installed zram-config has the latest
## one time fix, see zram_autoupdate().
##
##    zram_reset_store(String file)
##
zram_reset_store() {
  local file="$1"

  zram_reset="metacopy"
  if ! [[ -f $file ]]; then return 0; fi
  # older versions appended the parameter repeatedly, keep a single line
  # shellcheck disable=SC1003
  sed -i -e '/^#\?zram_reset=/d' -e '$a\' "$file"
  echo "zram_reset=${zram_reset}" >> "$file"
}

## Update zram once if it was installed or last updated before the fix for files
## that became inaccessible on overlays mounted with metacopy=on (#2192).
## openHAB is stopped meanwhile as it writes to directories on zram.
##
##    zram_autoupdate()
##
zram_autoupdate() {
  local introText="Your zram installation needs an update. It fixes files in /var/log and the openHAB persistence directory that became inaccessible (\"Input/output error\").\n\nopenHAB will be stopped during the update. This can take a few minutes.\n\nUpdate now?"
  local openhabActive="false"
  local retVal=0

  if ! is_arm || ! zram_is_installed || [[ $zram_reset == "metacopy" ]]; then return 0; fi

  if [[ -n $INTERACTIVE ]]; then
    if ! (whiptail --title "zram update" --yes-button "Update" --no-button "Later" --yesno "$introText" 15 80); then
      echo "$(timestamp) [openHABian] zram update postponed by user."
      return 0
    fi
  fi

  if systemctl is-active --quiet openhab.service 2> /dev/null; then
    openhabActive="true"
    echo -n "$(timestamp) [openHABian] Stopping openHAB to update zram... "
    if cond_redirect systemctl stop openhab.service; then echo "OK"; else echo "FAILED"; return 1; fi
  fi
  if ! init_zram_mounts "update"; then
    retVal=1
    cond_redirect systemctl start zram-config.service
  fi
  if [[ $openhabActive == "true" ]]; then
    echo -n "$(timestamp) [openHABian] Starting openHAB again... "
    if cond_redirect systemctl start openhab.service; then echo "OK"; else echo "FAILED"; retVal=1; fi
  fi
  return $retVal
}

zram_setup() {
  if [[ -n "$UNATTENDED" ]] && [[ "${zraminstall:-enable}" == "disable" ]]; then
    echo -n "$(timestamp) [openHABian] Skipping zram install as requested."
    return 1
  fi
  if is_arm; then
    if ! has_lowmem && ! is_pione && ! is_cmone && ! is_pizero && ! is_pizerow && ! is_pizerow2; then
      echo -n "$(timestamp) [openHABian] Installing zram... "
      if cond_redirect init_zram_mounts "install"; then echo "OK"; else echo "FAILED"; return 1; fi
    else
      echo "$(timestamp) [openHABian] Skipping zram install on ARM hardware without enough memory."
    fi
  else
    echo "$(timestamp) [openHABian] Skipping zram install on non-ARM hardware."
  fi
}
