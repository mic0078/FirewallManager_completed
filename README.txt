FIREWALL MANAGER
================

INSTALACJA:
1. Uninstall-FirewallMenu.bat jako Admin (jesli byla stara wersja)
2. Install-FirewallMenu.bat jako Admin

UZYCIE:
- PPM na .exe lub .lnk -> Zablokuj/Odblokuj w Firewall z menu kontekstowego z SHIIFT
- Lub uruchom FirewallBlocker.ps1 (GUI)

SPRAWDZENIE:
Get-NetFirewallRule -DisplayName "BLOCKED_*"

UWAGA: Wszystkie pliki musza byc w tym samym folderze!

Po pierwszym uruchomieniu program skanuje rejestr, menu start by sobie poukładać co potrzeba, chwile to może potrwać !!!

Dodatkowo jest dosępny z menu kontekstowego z użyciem klawfisze SHIFT. Czyli ekran pulpitu, prawy klik z SHIFT, powieninn być na górze bezpośredni dostęp do blokowania.