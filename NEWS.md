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

## Fehleranalyse mit Claude Code ## November 2026
Neue Installationen enthalten Claude Code (Anthropic) für den Standardbenutzer. Melden Sie einen
Fehler, kann der storm.house-Support ihn damit direkt auf Ihrer Instanz analysieren (Zugang über
VPN/SSH wie bisher). Es werden keine Zugangsdaten gespeichert; die Anmeldung erfolgt erst in der
jeweiligen Sitzung. Abschalten vor der Installation mit `claudecode=disable` in openhabian.conf,
nachträglich installieren oder entfernen in openhabian-config unter 20 | Optional Components → 2G.

## Börsenpreise ## 15. Oktober 2025
Zum Oktober wurden die Börsenpreise auf 15-minütige Abrechnung umgestellt.

Basis-System aktualisiert auf openHAB 5.0.3, evcc 0.206.1 Neuer VPN key.

## zeitvariable Netztarife ## Juni 2025
Sie können jetzt auch von zeitvariablen Netztarifen nach §14a Modul 3 (EnWG neu)
profitieren, wenn Sie ein Smart Meter (iMSys) besitzen und eine CLS-Steuerbox
von Ihrem Netzbetreiber ergattern.

## Update ## 1. März 2025
Basis-System aktualisiert auf openHAB 4.3.6, evcc 0.204.5. Neuer VPN key.

