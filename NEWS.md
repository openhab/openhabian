Hit tab to unselect buttons and scroll through the text using UP/DOWN or
PGUP/PGDN. All announcements are stored in `/opt/openhabian/docs/CHANGELOG.md`
for you to lookup.

## Repair for unreadable files on ZRAM ## December 27, 2026
On systems where ZRAM was installed or updated since the end of November,
files in /var/log and the openHAB persistence directory could become
inaccessible ("Input/output error", "Operation not permitted").
openHABian now offers to update ZRAM once when started. This fixes the cause
and makes the affected files accessible again. openHAB is stopped during the
update. In rare cases the contents of a file are lost, see
/usr/local/share/zram-config/log/zram-config.log for such files.

## One timezone for system and openHAB ## December 26, 2026
openHAB now always uses the timezone of the operating system. openHABian
no longer sets -Duser.timezone in /etc/default/openhab and removes such a
setting when started, restarting openHAB if needed. The timezone in
/etc/openhabian.conf is only applied at installation and is kept in sync
with the system timezone. Use menu option 33 to change the timezone.
If openHAB's regional settings use a different timezone, openHABian warns
you: set it to the system timezone there or leave it empty.

## Old package sources get repaired ## December 20, 2026
When started, openHABian now removes the Debian unstable package source that
older versions added to install Java on bookworm, and renews the signing key
of the Homegear repository if it is missing or outdated. Both could make
`apt-get update` fail with a NO_PUBKEY error.
Java installed from unstable keeps working but no longer gets updates. Select
Java 21 in menu 45 to change to Eclipse Temurin.

## Java on bookworm now from Adoptium ## December 13, 2026
On Debian/Raspberry Pi OS bookworm, openHABian installed OpenJDK 21 from
Debian unstable (sid). Current unstable packages need a newer libc6, so
that installation could hang or pull system packages from unstable.
openHABian now installs Eclipse Temurin 21 or 25 from the Adoptium
repository on bookworm instead, and removes the unstable package source
when you install Java again from menu 45.
Packages already installed from unstable stay installed. If that applies
to you, we recommend reinstalling with the current openHABian image and
restoring your configuration.

## Java 25 available ## December 11, 2026
openHAB 5.3 still recommends Java 21 but can also run on Java 25.
You can now install OpenJDK 25 from menu option 45 or by setting
java_opt=25 in /etc/openhabian.conf. This is optional and not needed
for openHAB itself, but it helps if you also run other Java based tools
that require Java 25 such as signal-cli.
Java 21 remains the default.

Java 11 can no longer be installed. Debian bookworm and trixie do not
provide OpenJDK 11 any more, so the option was removed from menu 45 and
java_opt=11 is no longer accepted. Your Java installation is not
changed by this. If you still run Java 11, switch to Java 21 in menu 45.

## 64 bit OS support only ## Aug 1, 2025

With openHAB 5, we are sorry but we have to drop support for 32 bit systems.
There is no officially supported and stable version of Java 21 available that
runs on ARM hardware with a 32 bit Linux.
Check your OS for 32/64 bit using getconf LONG_BIT and read the release notes
https://github.com/openhab/openhab-distro/releases/tag/5.0.0#openhabian
to find out how to proceed with your openHAB upgrade to version 5.
Starting with openHABian v1.11, the upgrade menu function (03) will no longer
work if you are still on an 32 bit system.
You can still manually select to install Temurin 21 Java and openHAB 
but be aware that you will be running an unsupported version of openHAB so
if you run into any trouble, please do not ask for help but upgrade to 64.


## openHAB 5 released ## July 21, 2025
openHAB 5 was released!

Note that unless you explicitly changed it, openHABian by default will be
installing or upgrading to latest openHAB release so you will be getting
openHAB 5 now. Note that that requires to upgrade your JVM to Java 21.


## Frontail removed ## December 18, 2024
We suggest removal of the frontail log-viewer package on all systems with
openHAB 4.3+. There is still an option to keep it or install it however it
is no longer supported and is provided as is. The reasoning for removal is
that frontail has serious security vulnerabilities present and is no longer
maintained.

openHAB 4.3 adds a new builtin logviewer. You can look forward to it
becoming even more capable over the coming months as it is refined as well.
