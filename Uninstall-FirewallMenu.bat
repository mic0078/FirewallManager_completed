@echo off
chcp 65001 >nul
title Deinstalator Firewall Manager
color 0C

echo ========================================
echo  DEINSTALATOR FIREWALL MANAGER
echo ========================================
echo.

net session >nul 2>&1
if %errorLevel% neq 0 (
    echo [BLAD] Uruchom jako Administrator!
    pause
    exit /b 1
)

echo [OK] Administrator
echo.

echo [1/5] Zamykanie aplikacji...
:: Zamknij aplikacje jesli dziala
taskkill /F /IM powershell.exe /FI "WINDOWTITLE eq Firewall Manager*" >nul 2>&1
:: Zamknij wszystkie instancje FirewallBlocker
powershell.exe -NoProfile -Command "Get-Process powershell | Where-Object {$_.MainWindowTitle -like '*Firewall*'} | Stop-Process -Force -ErrorAction SilentlyContinue" >nul 2>&1
timeout /t 1 >nul

echo [OK] Aplikacja zamknieta
echo.

echo [2/5] Usuwanie rejestru...
reg delete "HKCR\exefile\shell\FirewallBlock" /f >nul 2>&1
reg delete "HKCR\exefile\shell\FirewallUnblock" /f >nul 2>&1
reg delete "HKCR\lnkfile\shell\FirewallBlock" /f >nul 2>&1
reg delete "HKCR\lnkfile\shell\FirewallUnblock" /f >nul 2>&1

echo [OK] Rejestr wyczyszczony
echo.

echo [3/5] Usuwanie skryptow z System32...
del /f /q "C:\Windows\System32\FirewallContextMenu.ps1" >nul 2>&1
del /f /q "C:\Windows\System32\FirewallHelper.bat" >nul 2>&1

echo [OK] Skrypty System32 usuniete
echo.

echo [4/5] Usuwanie glownej aplikacji...
:: Usun folder FirewallManager z ProgramData
rd /s /q "C:\ProgramData\FirewallManager" >nul 2>&1

echo [OK] Folder aplikacji usuniety
echo.

echo [5/5] Usuwanie autostartu...
:: Usun skrot z autostartu
del /f /q "%ProgramData%\Microsoft\Windows\Start Menu\Programs\Startup\FirewallManager.lnk" >nul 2>&1

echo [OK] Autostart usuniety
echo.

echo ========================================
echo  DEINSTALACJA ZAKONCZONA!
echo ========================================
echo.
echo [i] Menu kontekstowe usuniete
echo [i] Aplikacja usunieta
echo [i] Autostart usuniety
echo.
echo [!] Cache uzytkownika pozostal w:
echo     %%APPDATA%%\FirewallManager_Cache.json
echo     (mozesz usunac recznie)
echo.
pause
