# NOWY SKRYPT - Zapisz jako FirewallBlocker.ps1 i uruchom jako Admin
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName PresentationFramework

function Block-AppInFirewall {
    param([string]$AppPath)
    
    $fileName = Split-Path $AppPath -Leaf
    $ruleName = "BLOCKED_$fileName"
    
    try {
        Get-NetFirewallRule -DisplayName "$ruleName*" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        
        New-NetFirewallRule -DisplayName "${ruleName}_OUT" -Direction Outbound -Action Block -Program $AppPath -Enabled True -Profile Any | Out-Null
        New-NetFirewallRule -DisplayName "${ruleName}_IN" -Direction Inbound -Action Block -Program $AppPath -Enabled True -Profile Any | Out-Null
        
        [System.Windows.MessageBox]::Show("ZABLOKOWANO w Firewall:`n$fileName`n`nDodano 2 reguły", "Sukces", 0, 64)
        
        $check = Get-NetFirewallRule -DisplayName "${ruleName}_OUT" -ErrorAction SilentlyContinue
        if ($check) {
            Write-Host "✓ Reguły utworzone poprawnie" -ForegroundColor Green
            return $true
        }
    } catch {
        [System.Windows.MessageBox]::Show("BŁĄD:`n$_", "Błąd", 0, 16)
        Write-Host "✗ Błąd: $_" -ForegroundColor Red
        return $false
    }
}

function Unblock-AppInFirewall {
    param([string]$AppPath)
    
    $fileName = Split-Path $AppPath -Leaf
    $ruleName = "BLOCKED_$fileName"
    
    try {
        $rules = Get-NetFirewallRule -DisplayName "$ruleName*" -ErrorAction SilentlyContinue
        
        if ($rules) {
            $rules | Remove-NetFirewallRule
            [System.Windows.MessageBox]::Show("ODBLOKOWANO w Firewall:`n$fileName", "Sukces", 0, 64)
            Write-Host "✓ Reguły usunięte" -ForegroundColor Green
        } else {
            [System.Windows.MessageBox]::Show("Brak reguł blokujących dla:`n$fileName", "Info", 0, 64)
            Write-Host "✓ Nie znaleziono reguł" -ForegroundColor Yellow
        }
    } catch {
        [System.Windows.MessageBox]::Show("BŁĄD:`n$_", "Błąd", 0, 16)
        Write-Host "✗ Błąd: $_" -ForegroundColor Red
    }
}

# Wybór pliku
$OpenFileDialog = New-Object System.Windows.Forms.OpenFileDialog
$OpenFileDialog.Filter = "Pliki wykonywalne (*.exe)|*.exe|Skróty (*.lnk)|*.lnk|Wszystkie (*.*)|*.*"
$OpenFileDialog.Title = "Wybierz aplikację do zablokowania/odblokowania"

if ($OpenFileDialog.ShowDialog() -eq 'OK') {
    $filePath = $OpenFileDialog.FileName
    
    # Jeśli to .lnk, pobierz target
    if ($filePath -like "*.lnk") {
        $shell = New-Object -ComObject WScript.Shell
        $shortcut = $shell.CreateShortcut($filePath)
        $filePath = $shortcut.TargetPath
    }
    
    Write-Host "`nWybrano: $filePath" -ForegroundColor Cyan
    
    # Okno wyboru akcji z jasnymi przyciskami
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "Wybierz akcję"
    $form.Size = New-Object System.Drawing.Size(400,200)
    $form.StartPosition = "CenterScreen"
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    
    $label = New-Object System.Windows.Forms.Label
    $label.Location = New-Object System.Drawing.Point(10,10)
    $label.Size = New-Object System.Drawing.Size(370,60)
    $label.Text = "Co chcesz zrobić z aplikacją:`n`n" + (Split-Path $filePath -Leaf)
    $label.Font = New-Object System.Drawing.Font("Segoe UI",10)
    $form.Controls.Add($label)
    
    $btnBlock = New-Object System.Windows.Forms.Button
    $btnBlock.Location = New-Object System.Drawing.Point(30,90)
    $btnBlock.Size = New-Object System.Drawing.Size(150,40)
    $btnBlock.Text = "🚫 ZABLOKUJ"
    $btnBlock.Font = New-Object System.Drawing.Font("Segoe UI",11,[System.Drawing.FontStyle]::Bold)
    $btnBlock.BackColor = [System.Drawing.Color]::IndianRed
    $btnBlock.ForeColor = [System.Drawing.Color]::White
    $btnBlock.DialogResult = [System.Windows.Forms.DialogResult]::Yes
    $form.Controls.Add($btnBlock)
    
    $btnUnblock = New-Object System.Windows.Forms.Button
    $btnUnblock.Location = New-Object System.Drawing.Point(200,90)
    $btnUnblock.Size = New-Object System.Drawing.Size(150,40)
    $btnUnblock.Text = "✅ ODBLOKUJ"
    $btnUnblock.Font = New-Object System.Drawing.Font("Segoe UI",11,[System.Drawing.FontStyle]::Bold)
    $btnUnblock.BackColor = [System.Drawing.Color]::MediumSeaGreen
    $btnUnblock.ForeColor = [System.Drawing.Color]::White
    $btnUnblock.DialogResult = [System.Windows.Forms.DialogResult]::No
    $form.Controls.Add($btnUnblock)
    
    $result = $form.ShowDialog()
    
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        Write-Host "Akcja: ZABLOKUJ" -ForegroundColor Red
        Block-AppInFirewall -AppPath $filePath
    } 
    elseif ($result -eq [System.Windows.Forms.DialogResult]::No) {
        Write-Host "Akcja: ODBLOKUJ" -ForegroundColor Green
        Unblock-AppInFirewall -AppPath $filePath
    }
    
    # Pokaż wszystkie zablokowane aplikacje
    Write-Host "`n=== ZABLOKOWANE APLIKACJE ===" -ForegroundColor Yellow
    Get-NetFirewallRule -DisplayName "BLOCKED_*" | Select-Object DisplayName, Enabled, Direction | Format-Table
}