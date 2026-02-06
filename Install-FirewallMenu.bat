@echo off
chcp 65001 >nul
title Instalator Firewall Menu
color 0A

echo ========================================
echo   INSTALATOR MENU KONTEKSTOWEGO FIREWALL
echo ========================================
echo.

net session >nul 2>&1
if %errorLevel% neq 0 (
    color 0C
    echo [BLAD] Uruchom jako Administrator!
    pause
    exit /b 1
)

echo [OK] Administrator
echo.

:: Sprawdz czy wszystkie pliki istnieja
if not exist "%~dp0FirewallContextMenu.ps1" (
    color 0C
    echo [BLAD] Brak FirewallContextMenu.ps1
    pause
    exit /b 1
)

if not exist "%~dp0FirewallHelper.bat" (
    color 0C
    echo [BLAD] Brak FirewallHelper.bat
    pause
    exit /b 1
)

if not exist "%~dp0FirewallBlocker.ps1" (
    color 0C
    echo [BLAD] Brak FirewallBlocker.ps1 ^(glowna aplikacja GUI^)
    pause
    exit /b 1
)

echo [1/6] Kopiowanie skryptow...

:: Kopiuj do System32 (dla menu kontekstowego)
copy /Y "%~dp0FirewallContextMenu.ps1" "C:\Windows\System32\FirewallContextMenu.ps1" >nul
copy /Y "%~dp0FirewallHelper.bat" "C:\Windows\System32\FirewallHelper.bat" >nul

:: Kopiuj FirewallBlocker.ps1 do ProgramData (glowna aplikacja)
if not exist "C:\ProgramData\FirewallManager" mkdir "C:\ProgramData\FirewallManager"
copy /Y "%~dp0FirewallBlocker.ps1" "C:\ProgramData\FirewallManager\FirewallBlocker.ps1" >nul

if not exist "C:\Windows\System32\FirewallContextMenu.ps1" (
    color 0C
    echo [BLAD] Nie udalo sie skopiowac do System32!
    pause
    exit /b 1
)

if not exist "C:\ProgramData\FirewallManager\FirewallBlocker.ps1" (
    color 0C
    echo [BLAD] Nie udalo sie skopiowac FirewallBlocker.ps1!
    pause
    exit /b 1
)

echo [OK] Skrypty skopiowane
echo.
echo [2/6] Dodawanie do rejestru...

:: .exe - Block
reg add "HKCR\exefile\shell\FirewallBlock" /ve /d "Zablokuj w Firewall" /f >nul 2>&1
reg add "HKCR\exefile\shell\FirewallBlock" /v Icon /d "imageres.dll,-1" /f >nul 2>&1
reg add "HKCR\exefile\shell\FirewallBlock\command" /ve /d "\"C:\Windows\System32\FirewallHelper.bat\" \"%%1\" Block" /f >nul 2>&1

:: .exe - Unblock
reg add "HKCR\exefile\shell\FirewallUnblock" /ve /d "Odblokuj w Firewall" /f >nul 2>&1
reg add "HKCR\exefile\shell\FirewallUnblock" /v Icon /d "imageres.dll,-1" /f >nul 2>&1
reg add "HKCR\exefile\shell\FirewallUnblock\command" /ve /d "\"C:\Windows\System32\FirewallHelper.bat\" \"%%1\" Unblock" /f >nul 2>&1

:: .lnk - Block
reg add "HKCR\lnkfile\shell\FirewallBlock" /ve /d "Zablokuj w Firewall" /f >nul 2>&1
reg add "HKCR\lnkfile\shell\FirewallBlock" /v Icon /d "imageres.dll,-1" /f >nul 2>&1
reg add "HKCR\lnkfile\shell\FirewallBlock\command" /ve /d "\"C:\Windows\System32\FirewallHelper.bat\" \"%%1\" Block" /f >nul 2>&1

:: .lnk - Unblock
reg add "HKCR\lnkfile\shell\FirewallUnblock" /ve /d "Odblokuj w Firewall" /f >nul 2>&1
reg add "HKCR\lnkfile\shell\FirewallUnblock" /v Icon /d "imageres.dll,-1" /f >nul 2>&1
reg add "HKCR\lnkfile\shell\FirewallUnblock\command" /ve /d "\"C:\Windows\System32\FirewallHelper.bat\" \"%%1\" Unblock" /f >nul 2>&1

echo [OK] Rejestr zaktualizowany
echo.
echo [3/6] Tworzenie skrotu w ProgramData...

:: Tworz skrot do glownej aplikacji w ProgramData (Jedna linia dla bezpieczenstwa)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ws = New-Object -ComObject WScript.Shell; $s = $ws.CreateShortcut('C:\ProgramData\FirewallManager\FirewallManager.lnk'); $s.TargetPath = 'powershell.exe'; $s.Arguments = '-ExecutionPolicy Bypass -NoProfile -WindowStyle Hidden -File \"C:\ProgramData\FirewallManager\FirewallBlocker.ps1\"'; $s.WorkingDirectory = 'C:\ProgramData\FirewallManager'; $s.Description = 'Firewall Manager'; $s.Save()"

echo [OK] Skrot utworzony
echo.
echo [4/6] Dodawanie do autostartu...

:: Dodaj do autostartu (Jedna linia dla bezpieczenstwa)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ws = New-Object -ComObject WScript.Shell; $startup = [Environment]::GetFolderPath('CommonStartup'); $s = $ws.CreateShortcut(\"$startup\FirewallManager.lnk\"); $s.TargetPath = 'powershell.exe'; $s.Arguments = '-ExecutionPolicy Bypass -NoProfile -WindowStyle Hidden -File \"C:\ProgramData\FirewallManager\FirewallBlocker.ps1\"'; $s.WorkingDirectory = 'C:\ProgramData\FirewallManager'; $s.Description = 'Firewall Manager - Autostart'; $s.Save()"

echo [OK] Autostart skonfigurowany
echo.
echo [5/6] Tworzenie ikony na pulpicie...

:: Tworz skrot na pulpicie (Jedna linia dla bezpieczenstwa)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ws = New-Object -ComObject WScript.Shell; $desktop = [Environment]::GetFolderPath('CommonDesktopDirectory'); $s = $ws.CreateShortcut(\"$desktop\Firewall Manager.lnk\"); $s.TargetPath = 'powershell.exe'; $s.Arguments = '-ExecutionPolicy Bypass -NoProfile -WindowStyle Hidden -File \"C:\ProgramData\FirewallManager\FirewallBlocker.ps1\"'; $s.WorkingDirectory = 'C:\ProgramData\FirewallManager'; $s.Description = 'Firewall Manager'; $s.IconLocation = 'imageres.dll,-102'; $s.Save()"

echo [OK] Ikona na pulpicie utworzona
echo.
echo [6/6] Uruchamianie aplikacji...

:: Uruchom aplikacje (jako administrator w tle)
start "" powershell.exe -ExecutionPolicy Bypass -NoProfile -WindowStyle Hidden -File "C:\ProgramData\FirewallManager\FirewallBlocker.ps1"

:: Odczekaj chwile zeby aplikacja sie uruchomila
timeout /t 2 >nul

color 0A
echo.
echo ========================================
echo   INSTALACJA ZAKONCZONA!
echo ========================================
echo.
echo [i] Menu kontekstowe: PPM na .exe lub .lnk
echo [i] Glowna aplikacja: ikona w zasobniku systemowym
echo [i] Ikona na pulpicie: Utworzona (Firewall Manager)
echo [i] Autostart: aplikacja uruchomi sie z systemem
echo.
echo Lokalizacje plikow:
echo   - C:\ProgramData\FirewallManager\FirewallBlocker.ps1
echo   - C:\Windows\System32\FirewallContextMenu.ps1
echo   - C:\Windows\System32\FirewallHelper.bat
echo.
pause