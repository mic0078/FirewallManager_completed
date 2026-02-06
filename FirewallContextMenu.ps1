param([string]$FilePath, [string]$Action)

Add-Type -AssemblyName PresentationFramework

# Jezeli to .lnk, pobierz target
if ($FilePath -like "*.lnk") {
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($FilePath)
    $FilePath = $shortcut.TargetPath
    if ($shortcut.Arguments) {
        $FilePath = $FilePath.Trim('"')
    }
}

# Sprawdz czy to folder czy plik
if (Test-Path $FilePath -PathType Container) {
    $exeFiles = Get-ChildItem -Path $FilePath -Filter "*.exe" -File -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($exeFiles) {
        $FilePath = $exeFiles.FullName
    } else {
        [System.Windows.MessageBox]::Show("Nie znaleziono pliku EXE w folderze", "Blad", 0, 16)
        exit
    }
}

# Sprawdz czy plik istnieje
if (-not (Test-Path $FilePath)) {
    [System.Windows.MessageBox]::Show("Plik nie istnieje:`n$FilePath", "Blad", 0, 16)
    exit
}

# Sprawdz czy to plik EXE
if (-not ($FilePath -like "*.exe")) {
    [System.Windows.MessageBox]::Show("To nie jest plik EXE", "Blad", 0, 16)
    exit
}

$fileName = Split-Path $FilePath -Leaf
$ruleName = "BLOCKED_$fileName"

try {
    if ($Action -eq "Block") {
        # Usun stare reguly jesli istnieja
        Get-NetFirewallRule -DisplayName "$ruleName*" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        
        # Dodaj nowe reguly
        New-NetFirewallRule -DisplayName "${ruleName}_OUT" -Direction Outbound -Action Block -Program $FilePath -Enabled True -Profile Any | Out-Null
        New-NetFirewallRule -DisplayName "${ruleName}_IN" -Direction Inbound -Action Block -Program $FilePath -Enabled True -Profile Any | Out-Null
        
        # Pobierz liste zablokowanych
        $blockedApps = Get-NetFirewallRule -DisplayName "BLOCKED_*" -ErrorAction SilentlyContinue | 
                       Where-Object { $_.Direction -eq "Outbound" } |
                       Select-Object -ExpandProperty DisplayName |
                       ForEach-Object { $_ -replace "BLOCKED_", "" -replace "_OUT", "" } |
                       Sort-Object -Unique
        
        $blockedList = ($blockedApps | ForEach-Object { "   > $_" }) -join "`n"
        $message = "ZABLOKOWANO w Firewall:`n$fileName`n`n" +
                   "Sciezka:`n$FilePath`n`n" +
                   "============================================`n" +
                   "LISTA ZABLOKOWANYCH APLIKACJI ($($blockedApps.Count)):`n`n" +
                   "$blockedList"
        
        [System.Windows.MessageBox]::Show($message, "Firewall Manager - Sukces", 0, 64)
        
    } 
    elseif ($Action -eq "Unblock") {
        $rules = Get-NetFirewallRule -DisplayName "$ruleName*" -ErrorAction SilentlyContinue
        
        if ($rules) {
            $rules | Remove-NetFirewallRule
            
            # Pobierz liste zablokowanych
            $blockedApps = Get-NetFirewallRule -DisplayName "BLOCKED_*" -ErrorAction SilentlyContinue | 
                           Where-Object { $_.Direction -eq "Outbound" } |
                           Select-Object -ExpandProperty DisplayName |
                           ForEach-Object { $_ -replace "BLOCKED_", "" -replace "_OUT", "" } |
                           Sort-Object -Unique
            
            if ($blockedApps.Count -gt 0) {
                $blockedList = ($blockedApps | ForEach-Object { "   > $_" }) -join "`n"
                $message = "ODBLOKOWANO w Firewall:`n$fileName`n`n" +
                           "============================================`n" +
                           "LISTA ZABLOKOWANYCH APLIKACJI ($($blockedApps.Count)):`n`n" +
                           "$blockedList"
            } else {
                $message = "ODBLOKOWANO w Firewall:`n$fileName`n`n" +
                           "============================================`n" +
                           "LISTA ZABLOKOWANYCH APLIKACJI (0):`n`n" +
                           "   (brak zablokowanych aplikacji)"
            }
            
            [System.Windows.MessageBox]::Show($message, "Firewall Manager - Sukces", 0, 64)
        } else {
            [System.Windows.MessageBox]::Show("Brak regul blokujacych dla:`n$fileName", "Info", 0, 64)
        }
    }
} catch {
    [System.Windows.MessageBox]::Show("BLAD:`n$_", "Blad", 0, 16)
}
