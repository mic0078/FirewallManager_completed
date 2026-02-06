# FIREWALL MANAGER GUI v4
# Z ukrytym oknem PowerShell i ikona w system tray
# Wymaga uprawnien Administratora

# UKRYJ OKNO POWERSHELL
Add-Type -Name Window -Namespace Console -MemberDefinition '
[DllImport("Kernel32.dll")]
public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")]
public static extern bool ShowWindow(IntPtr hWnd, Int32 nCmdShow);
'
$consolePtr = [Console.Window]::GetConsoleWindow()
[Console.Window]::ShowWindow($consolePtr, 0) | Out-Null

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Sprawdz uprawnienia
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    [System.Windows.Forms.MessageBox]::Show("Uruchom jako Administrator!", "Blad", 0, 16)
    exit
}

# Zmienne globalne
$script:allApps = @()
$script:blockedApps = @()
$script:cacheFile = "$env:APPDATA\FirewallManager_Cache.json"

# Funkcja zapisujaca cache
function Save-AppCache {
    param($Apps)
    
    try {
        $cacheData = @{
            Timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm:ss")
            Apps = $Apps
        }
        
        $cacheData | ConvertTo-Json -Depth 3 | Out-File -FilePath $script:cacheFile -Encoding UTF8
        return $true
    } catch {
        return $false
    }
}

# Funkcja wczytujaca cache
function Load-AppCache {
    try {
        if (Test-Path $script:cacheFile) {
            $cacheData = Get-Content $script:cacheFile -Raw | ConvertFrom-Json
            
            $cacheDate = [DateTime]::ParseExact($cacheData.Timestamp, "yyyy-MM-dd HH:mm:ss", $null)
            $daysDiff = ((Get-Date) - $cacheDate).Days
            
            if ($daysDiff -le 7) {
                return $cacheData.Apps
            }
        }
    } catch {
    }
    
    return $null
}

# Funkcja odswiezajaca statusy zablokowania
function Refresh-BlockStatus {
    param($Apps)
    
    foreach ($app in $Apps) {
        $ruleName = "BLOCKED_$($app.Name)_OUT"
        $app.IsBlocked = $null -ne (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue)
    }
    
    return $Apps
}

# Funkcja pobierajaca zainstalowane aplikacje UŻYTKOWNIKA (nie system Windows!)
function Get-InstalledApplications {
    $apps = @()
    $processedPaths = @{}
    
    if ($script:labelProgress) {
        $script:labelProgress.Text = "Skanowanie rejestru..."
        [System.Windows.Forms.Application]::DoEvents()
    }
    
    # 1. REJESTR - zainstalowane programy użytkownika
    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )
    
    $installedApps = @()
    foreach ($regPath in $regPaths) {
        $installedApps += Get-ItemProperty $regPath -ErrorAction SilentlyContinue | 
            Where-Object { 
                $_.DisplayName -and 
                $_.DisplayName -notlike "Microsoft Visual C++*" -and
                $_.DisplayName -notlike "Microsoft .NET*" -and
                $_.DisplayName -notlike "Update for*" -and
                $_.DisplayName -notlike "Hotfix for*" -and
                $_.DisplayName -notlike "Security Update*"
            }
    }
    
    $total = $installedApps.Count
    $current = 0
    
    foreach ($app in $installedApps) {
        $current++
        
        if ($script:labelProgress -and ($current % 10 -eq 0)) {
            $script:labelProgress.Text = "Przetwarzanie: $($app.DisplayName) ($current/$total)"
            [System.Windows.Forms.Application]::DoEvents()
        }
        
        # Szukaj InstallLocation
        $installLocation = $app.InstallLocation
        
        # Jesli brak InstallLocation, sprobuj DisplayIcon
        if (-not $installLocation -or -not (Test-Path $installLocation)) {
            if ($app.DisplayIcon) {
                $iconPath = $app.DisplayIcon -replace '",.*$' -replace '"',''
                if (Test-Path $iconPath) {
                    $installLocation = Split-Path $iconPath -Parent
                }
            }
        }
        
        # Jesli nadal brak, sprobuj UninstallString
        if (-not $installLocation -or -not (Test-Path $installLocation)) {
            if ($app.UninstallString) {
                $uninstPath = $app.UninstallString -replace '",.*$' -replace '"',''
                if (Test-Path $uninstPath) {
                    $installLocation = Split-Path $uninstPath -Parent
                }
            }
        }
        
        if ($installLocation -and (Test-Path $installLocation)) {
            
            # Znajdz glowny exe
            $exeFiles = Get-ChildItem -Path $installLocation -Filter "*.exe" -Recurse -Depth 2 -File -ErrorAction SilentlyContinue | 
                Where-Object { 
                    $_.Name -notlike "*unins*" -and 
                    $_.Name -notlike "*setup*" -and 
                    $_.Name -notlike "*install*" -and
                    $_.Name -notlike "*update*" -and
                    $_.Name -notlike "*crash*" -and
                    $_.Name -notlike "*helper*"
                } | Select-Object -First 1
            
            if ($exeFiles) {
                $exePath = $exeFiles.FullName
                
                # Pomin duplikaty
                if ($processedPaths.ContainsKey($exePath)) {
                    continue
                }
                $processedPaths[$exePath] = $true
                
                $ruleName = "BLOCKED_$($exeFiles.Name)_OUT"
                $isBlocked = $null -ne (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue)
                
                $apps += [PSCustomObject]@{
                    Name = $exeFiles.Name
                    FolderName = $app.DisplayName
                    FullPath = $exePath
                    FolderPath = $installLocation
                    IsBlocked = $isBlocked
                    Size = [math]::Round($exeFiles.Length / 1MB, 2)
                }
            }
        }
    }
    
    # 2. START MENU - skroty uzytkownika
    if ($script:labelProgress) {
        $script:labelProgress.Text = "Skanowanie Start Menu..."
        [System.Windows.Forms.Application]::DoEvents()
    }
    
    $startMenuPaths = @(
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs",
        "$env:APPDATA\Microsoft\Windows\Start Menu\Programs"
    )
    
    foreach ($startPath in $startMenuPaths) {
        if (Test-Path $startPath) {
            $shortcuts = Get-ChildItem -Path $startPath -Filter "*.lnk" -Recurse -ErrorAction SilentlyContinue
            
            foreach ($shortcut in $shortcuts) {
                try {
                    $shell = New-Object -ComObject WScript.Shell
                    $link = $shell.CreateShortcut($shortcut.FullName)
                    $targetPath = $link.TargetPath
                    
                    if ($targetPath -and (Test-Path $targetPath) -and $targetPath -like "*.exe") {
                        
                        # Pomin system Windows
                        if ($targetPath -like "*Windows\System32*" -or $targetPath -like "*Windows\SysWOW64*") {
                            continue
                        }
                        
                        # Pomin duplikaty
                        if ($processedPaths.ContainsKey($targetPath)) {
                            continue
                        }
                        $processedPaths[$targetPath] = $true
                        
                        $exeFile = Get-Item $targetPath -ErrorAction SilentlyContinue
                        if ($exeFile) {
                            $ruleName = "BLOCKED_$($exeFile.Name)_OUT"
                            $isBlocked = $null -ne (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue)
                            
                            $folderName = $shortcut.Directory.Name
                            if ($folderName -eq "Programs") {
                                $folderName = $exeFile.Directory.Name
                            }
                            
                            $apps += [PSCustomObject]@{
                                Name = $exeFile.Name
                                FolderName = $folderName
                                FullPath = $targetPath
                                FolderPath = $exeFile.DirectoryName
                                IsBlocked = $isBlocked
                                Size = [math]::Round($exeFile.Length / 1MB, 2)
                            }
                        }
                    }
                } catch {
                    # Ignoruj zle skroty
                }
            }
        }
    }
    
    # 3. BACKUP: Skanuj glowne foldery Program Files (TYLKO 1 exe na folder - glowny exe aplikacji)
    if ($script:labelProgress) {
        $script:labelProgress.Text = "Skanowanie Program Files (backup)..."
        [System.Windows.Forms.Application]::DoEvents()
    }
    
    $programFilesPaths = @(
        "C:\Program Files",
        "C:\Program Files (x86)"
    )
    
    $exclusions = @(
        "Windows", "WindowsApps", "Windows Defender", "Windows NT", 
        "WindowsPowerShell", "Common Files", "Internet Explorer",
        "Microsoft", "MSBuild", "Reference Assemblies", "dotnet",
        "ModifiableWindowsApps", "Uninstall Information", "Microsoft.NET"
    )
    
    foreach ($basePath in $programFilesPaths) {
        if (-not (Test-Path $basePath)) { continue }
        
        $folders = Get-ChildItem -Path $basePath -Directory -ErrorAction SilentlyContinue
        
        foreach ($folder in $folders) {
            # Pomin foldery systemowe
            $skip = $false
            foreach ($exclusion in $exclusions) {
                if ($folder.Name -like "*$exclusion*") {
                    $skip = $true
                    break
                }
            }
            if ($skip) { continue }
            
            # Znajdz GLOWNY exe aplikacji (priorytet: nazwa = folder)
            $mainExe = $null
            
            # Priorytet 1: exe o nazwie folderu (Chrome\chrome.exe)
            $expectedExeName = "$($folder.Name).exe"
            $mainExePath = Join-Path $folder.FullName $expectedExeName
            if (Test-Path $mainExePath) {
                $mainExe = Get-Item $mainExePath -ErrorAction SilentlyContinue
            }
            
            # Priorytet 2: pierwszy exe w glownym folderze (pomijaj uninstall/setup)
            if (-not $mainExe) {
                $exeInRoot = Get-ChildItem -Path $folder.FullName -Filter "*.exe" -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -notlike "*unins*" -and $_.Name -notlike "*setup*" -and $_.Name -notlike "*install*" } |
                    Select-Object -First 1
                
                if ($exeInRoot) {
                    $mainExe = $exeInRoot
                }
            }
            
            # Priorytet 3: exe w typowych podfolderach
            if (-not $mainExe) {
                $commonSubfolders = @("bin", "x64", "x86")
                foreach ($subfolder in $commonSubfolders) {
                    $subPath = Join-Path $folder.FullName $subfolder
                    if (Test-Path $subPath) {
                        $exeInSub = Get-ChildItem -Path $subPath -Filter "*.exe" -File -ErrorAction SilentlyContinue |
                            Where-Object { $_.Name -notlike "*unins*" -and $_.Name -notlike "*setup*" } |
                            Select-Object -First 1
                        
                        if ($exeInSub) {
                            $mainExe = $exeInSub
                            break
                        }
                    }
                }
            }
            
            # Jesli znaleziono i nie jest duplikatem
            if ($mainExe) {
                if ($processedPaths.ContainsKey($mainExe.FullName)) {
                    continue
                }
                $processedPaths[$mainExe.FullName] = $true
                
                $ruleName = "BLOCKED_$($mainExe.Name)_OUT"
                $isBlocked = $null -ne (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue)
                
                $apps += [PSCustomObject]@{
                    Name = $mainExe.Name
                    FolderName = $folder.Name
                    FullPath = $mainExe.FullName
                    FolderPath = $folder.FullName
                    IsBlocked = $isBlocked
                    Size = [math]::Round($mainExe.Length / 1MB, 2)
                }
            }
        }
    }
    
    if ($script:labelProgress) {
        $script:labelProgress.Text = ""
    }
    
    return $apps | Sort-Object Name -Unique
}

# Funkcja pobierajaca zablokowane aplikacje
function Get-BlockedApplications {
    $blocked = @()
    $rules = Get-NetFirewallRule -DisplayName "BLOCKED_*_OUT" -ErrorAction SilentlyContinue
    
    foreach ($rule in $rules) {
        if ($rule.DisplayName -match "BLOCKED_(.+)_OUT") {
            $appName = $matches[1]
            
            $appFilter = Get-NetFirewallApplicationFilter -AssociatedNetFirewallRule $rule -ErrorAction SilentlyContinue
            if ($appFilter) {
                $blocked += [PSCustomObject]@{
                    Name = $appName
                    FullPath = $appFilter.Program
                    RuleName = "BLOCKED_$appName"
                }
            }
        }
    }
    
    return $blocked | Sort-Object Name
}

# Funkcja blokujaca aplikacje
function Block-Application {
    param([string]$AppPath, [string]$AppName)
    
    try {
        $ruleName = "BLOCKED_$AppName"
        Get-NetFirewallRule -DisplayName "$ruleName*" -ErrorAction SilentlyContinue | Remove-NetFirewallRule
        New-NetFirewallRule -DisplayName "${ruleName}_OUT" -Direction Outbound -Action Block -Program $AppPath -Enabled True -Profile Any -ErrorAction Stop | Out-Null
        New-NetFirewallRule -DisplayName "${ruleName}_IN" -Direction Inbound -Action Block -Program $AppPath -Enabled True -Profile Any -ErrorAction Stop | Out-Null
        return $true
    } catch {
        return $false
    }
}

# Funkcja odblokowujaca aplikacje
function Unblock-Application {
    param([string]$AppName)
    
    try {
        $ruleName = "BLOCKED_$AppName"
        $rules = Get-NetFirewallRule -DisplayName "$ruleName*" -ErrorAction SilentlyContinue
        
        if ($rules) {
            $rules | Remove-NetFirewallRule
            return $true
        }
        return $false
    } catch {
        return $false
    }
}

# Funkcja blokujaca caly folder
function Block-Folder {
    param([string]$FolderPath)
    
    $exeFiles = Get-ChildItem -Path $FolderPath -Filter "*.exe" -Recurse -ErrorAction SilentlyContinue
    $blocked = 0
    $failed = 0
    $total = $exeFiles.Count
    $current = 0
    
    foreach ($exe in $exeFiles) {
        $current++
        if ($script:labelProgress) {
            $script:labelProgress.Text = "Blokowanie: $($exe.Name) ($current/$total)"
            [System.Windows.Forms.Application]::DoEvents()
        }
        
        if (Block-Application -AppPath $exe.FullName -AppName $exe.Name) {
            $blocked++
        } else {
            $failed++
        }
    }
    
    if ($script:labelProgress) {
        $script:labelProgress.Text = ""
    }
    
    return @{Blocked=$blocked; Failed=$failed}
}

# Funkcja odswiezajaca widok
function Refresh-DisplayOnly {
    $dgvApps.Rows.Clear()
    $filter = $txtSearchApp.Text.Trim()
    $apps = $script:allApps
    
    if ($filter) {
        $apps = $apps | Where-Object { 
            $_.Name -like "*$filter*" -or 
            $_.FolderName -like "*$filter*" -or
            $_.FullPath -like "*$filter*"
        }
    }
    
    if ($chkShowBlocked.Checked) {
        $apps = $apps | Where-Object { $_.IsBlocked -eq $true }
    }
    
    foreach ($app in $apps) {
        $status = if ($app.IsBlocked) { "ZABLOKOWANE" } else { "Odblokowane" }
        $statusColor = if ($app.IsBlocked) { [System.Drawing.Color]::Red } else { [System.Drawing.Color]::Green }
        
        $rowIndex = $dgvApps.Rows.Add($app.Name, $app.FolderName, $status, $app.Size, $app.FullPath)
        $dgvApps.Rows[$rowIndex].Cells[2].Style.ForeColor = $statusColor
        $dgvApps.Rows[$rowIndex].Cells[2].Style.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
        $dgvApps.Rows[$rowIndex].Tag = $app
    }
}

# GUI
$form = New-Object System.Windows.Forms.Form
$script:form = $form
$script:mainForm = $form  # Dodatkowa referencja
$form.Text = "Firewall Manager"
$form.Size = New-Object System.Drawing.Size(1100, 800)
$form.StartPosition = "CenterScreen"
$form.BackColor = [System.Drawing.Color]::White
$form.ShowInTaskbar = $true

# TRAY ICON - Stworz ikone (czerwona tarcza z X) - WIĘKSZA 32x32
$iconBitmap = New-Object System.Drawing.Bitmap(32, 32)
$graphics = [System.Drawing.Graphics]::FromImage($iconBitmap)
$graphics.Clear([System.Drawing.Color]::Transparent)
$graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias

# Rysuj czerwona tarcze (większa)
$pen = New-Object System.Drawing.Pen([System.Drawing.Color]::Red, 3)
$graphics.DrawEllipse($pen, 4, 4, 24, 24)
$brush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::Red)
$graphics.FillEllipse($brush, 5, 5, 22, 22)

# Rysuj biale X (grubsze)
$penWhite = New-Object System.Drawing.Pen([System.Drawing.Color]::White, 3)
$graphics.DrawLine($penWhite, 10, 10, 22, 22)
$graphics.DrawLine($penWhite, 22, 10, 10, 22)

$hIcon = $iconBitmap.GetHicon()
$icon = [System.Drawing.Icon]::FromHandle($hIcon)
$script:hIcon = $hIcon  # Zapisz do cleanup

$notifyIcon = New-Object System.Windows.Forms.NotifyIcon
$script:notifyIcon = $notifyIcon  # WAŻNE: Zapisz do script scope!
$notifyIcon.Icon = $icon
$notifyIcon.Text = "Firewall Manager - Kliknij aby otworzyc"
$notifyIcon.Visible = $true

# WAŻNE: Upewnij się że ikona jest widoczna w tray
$notifyIcon.BalloonTipTitle = "Firewall Manager"
$notifyIcon.BalloonTipText = "Aplikacja uruchomiona w tle"

# Context menu dla tray
$contextMenu = New-Object System.Windows.Forms.ContextMenuStrip

$menuItemShow = New-Object System.Windows.Forms.ToolStripMenuItem
$menuItemShow.Text = "Pokaz okno"
$menuItemShow.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$menuItemShow.Add_Click({
    $script:mainForm.Show()
    $script:mainForm.WindowState = "Normal"
    $script:mainForm.ShowInTaskbar = $true
    $script:mainForm.Activate()
    $script:mainForm.BringToFront()
})
$contextMenu.Items.Add($menuItemShow) | Out-Null

$menuSeparator = New-Object System.Windows.Forms.ToolStripSeparator
$contextMenu.Items.Add($menuSeparator) | Out-Null

$menuItemExit = New-Object System.Windows.Forms.ToolStripMenuItem
$menuItemExit.Text = "Zamknij aplikacje"
$menuItemExit.Add_Click({
    $script:notifyIcon.Visible = $false
    $script:notifyIcon.Dispose()
    $script:mainForm.Close()
    [System.Windows.Forms.Application]::Exit()
})
$contextMenu.Items.Add($menuItemExit) | Out-Null

$notifyIcon.ContextMenuStrip = $contextMenu

# Klikniecie na ikone w tray - pokaz okno
$notifyIcon.Add_MouseClick({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $script:mainForm.Show()
        $script:mainForm.WindowState = "Normal"
        $script:mainForm.ShowInTaskbar = $true
        $script:mainForm.Activate()
        $script:mainForm.BringToFront()
    }
})

# Minimalizacja do tray zamiast paska zadan
$form.Add_Resize({
    if ($form.WindowState -eq "Minimized") {
        $form.Hide()
        $form.ShowInTaskbar = $false
        # Ikona jest widoczna w tray (czerwona tarcza z X)
    }
})

# Zamkniecie okna - minimalizuj do tray
$form.Add_FormClosing({
    param($sender, $e)
    if ($e.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) {
        $e.Cancel = $true
        $sender.Hide()
        $sender.ShowInTaskbar = $false
        # Ikona jest widoczna w tray - kliknij aby otworzyc
    }
})

# Naglowek
$labelTitle = New-Object System.Windows.Forms.Label
$labelTitle.Location = New-Object System.Drawing.Point(20, 20)
$labelTitle.Size = New-Object System.Drawing.Size(850, 35)
$labelTitle.Text = "FIREWALL MANAGER - Zarzadzaj dostepem aplikacji do internetu"
$labelTitle.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$labelTitle.ForeColor = [System.Drawing.Color]::DarkBlue
$form.Controls.Add($labelTitle)

# Label cache info
$labelCache = New-Object System.Windows.Forms.Label
$labelCache.Location = New-Object System.Drawing.Point(875, 25)
$labelCache.Size = New-Object System.Drawing.Size(200, 25)
$labelCache.Text = ""
$labelCache.ForeColor = [System.Drawing.Color]::Gray
$labelCache.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$labelCache.TextAlign = "TopRight"
$form.Controls.Add($labelCache)
$script:labelCache = $labelCache

# Label progress
$labelProgress = New-Object System.Windows.Forms.Label
$labelProgress.Location = New-Object System.Drawing.Point(875, 45)
$labelProgress.Size = New-Object System.Drawing.Size(200, 25)
$labelProgress.Text = ""
$labelProgress.ForeColor = [System.Drawing.Color]::Blue
$labelProgress.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$labelProgress.TextAlign = "TopRight"
$form.Controls.Add($labelProgress)
$script:labelProgress = $labelProgress

# TabControl
$tabControl = New-Object System.Windows.Forms.TabControl
$tabControl.Location = New-Object System.Drawing.Point(20, 70)
$tabControl.Size = New-Object System.Drawing.Size(1050, 650)
$form.Controls.Add($tabControl)

# ========== TAB 1: APLIKACJE ==========
$tabApps = New-Object System.Windows.Forms.TabPage
$tabApps.Text = "Aplikacje"
$tabApps.BackColor = [System.Drawing.Color]::White
$tabControl.TabPages.Add($tabApps)

# Info label
$labelInfo = New-Object System.Windows.Forms.Label
$labelInfo.Location = New-Object System.Drawing.Point(20, 20)
$labelInfo.Size = New-Object System.Drawing.Size(1000, 40)
$labelInfo.Text = "Aplikacja dziala w tle - minimalizacja do zasobnika systemowego (tray)`nSkanowane: Rejestr (zainstalowane programy) + Start Menu | Portable: 'Dodaj recznie' | Cache: $script:cacheFile"
$labelInfo.ForeColor = [System.Drawing.Color]::Gray
$labelInfo.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$tabApps.Controls.Add($labelInfo)

# Wyszukiwanie
$labelSearchApp = New-Object System.Windows.Forms.Label
$labelSearchApp.Location = New-Object System.Drawing.Point(20, 70)
$labelSearchApp.Size = New-Object System.Drawing.Size(60, 20)
$labelSearchApp.Text = "Szukaj:"
$tabApps.Controls.Add($labelSearchApp)

$txtSearchApp = New-Object System.Windows.Forms.TextBox
$txtSearchApp.Location = New-Object System.Drawing.Point(80, 68)
$txtSearchApp.Size = New-Object System.Drawing.Size(350, 25)
$txtSearchApp.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$tabApps.Controls.Add($txtSearchApp)

$btnSearchApp = New-Object System.Windows.Forms.Button
$btnSearchApp.Location = New-Object System.Drawing.Point(450, 66)
$btnSearchApp.Size = New-Object System.Drawing.Size(100, 30)
$btnSearchApp.Text = "Szukaj"
$btnSearchApp.BackColor = [System.Drawing.Color]::LightBlue
$tabApps.Controls.Add($btnSearchApp)

$btnRefreshApps = New-Object System.Windows.Forms.Button
$btnRefreshApps.Location = New-Object System.Drawing.Point(570, 66)
$btnRefreshApps.Size = New-Object System.Drawing.Size(120, 30)
$btnRefreshApps.Text = "Przeskanuj"
$btnRefreshApps.BackColor = [System.Drawing.Color]::LightGreen
$btnRefreshApps.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$tabApps.Controls.Add($btnRefreshApps)

$btnClearCache = New-Object System.Windows.Forms.Button
$btnClearCache.Location = New-Object System.Drawing.Point(710, 66)
$btnClearCache.Size = New-Object System.Drawing.Size(120, 30)
$btnClearCache.Text = "Wyczysc cache"
$btnClearCache.BackColor = [System.Drawing.Color]::LightCoral
$btnClearCache.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$tabApps.Controls.Add($btnClearCache)

# CheckBox
$chkShowBlocked = New-Object System.Windows.Forms.CheckBox
$chkShowBlocked.Location = New-Object System.Drawing.Point(850, 70)
$chkShowBlocked.Size = New-Object System.Drawing.Size(170, 25)
$chkShowBlocked.Text = "Tylko zablokowane"
$chkShowBlocked.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$tabApps.Controls.Add($chkShowBlocked)

# DataGridView
$dgvApps = New-Object System.Windows.Forms.DataGridView
$dgvApps.Location = New-Object System.Drawing.Point(20, 110)
$dgvApps.Size = New-Object System.Drawing.Size(1000, 400)
$dgvApps.AllowUserToAddRows = $false
$dgvApps.AllowUserToDeleteRows = $false
$dgvApps.ReadOnly = $true
$dgvApps.SelectionMode = "FullRowSelect"
$dgvApps.MultiSelect = $true
$dgvApps.AutoSizeColumnsMode = "Fill"
$dgvApps.BackgroundColor = [System.Drawing.Color]::White

$dgvApps.ColumnCount = 5
$dgvApps.Columns[0].Name = "Aplikacja"
$dgvApps.Columns[0].Width = 250
$dgvApps.Columns[1].Name = "Folder"
$dgvApps.Columns[1].Width = 200
$dgvApps.Columns[2].Name = "Status"
$dgvApps.Columns[2].Width = 120
$dgvApps.Columns[3].Name = "MB"
$dgvApps.Columns[3].Width = 60
$dgvApps.Columns[4].Name = "Sciezka"
$dgvApps.Columns[4].Width = 370

$tabApps.Controls.Add($dgvApps)

# Status label
$labelStatusApps = New-Object System.Windows.Forms.Label
$labelStatusApps.Location = New-Object System.Drawing.Point(20, 520)
$labelStatusApps.Size = New-Object System.Drawing.Size(1000, 20)
$labelStatusApps.Text = "Lista zaladowana z cache. Kliknij 'Przeskanuj' aby odswiezyc."
$labelStatusApps.ForeColor = [System.Drawing.Color]::Green
$labelStatusApps.Font = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$tabApps.Controls.Add($labelStatusApps)

# Przyciski akcji
$btnBlockApp = New-Object System.Windows.Forms.Button
$btnBlockApp.Location = New-Object System.Drawing.Point(20, 550)
$btnBlockApp.Size = New-Object System.Drawing.Size(180, 40)
$btnBlockApp.Text = "Zablokuj zaznaczone"
$btnBlockApp.BackColor = [System.Drawing.Color]::IndianRed
$btnBlockApp.ForeColor = [System.Drawing.Color]::White
$btnBlockApp.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabApps.Controls.Add($btnBlockApp)

$btnUnblockApp = New-Object System.Windows.Forms.Button
$btnUnblockApp.Location = New-Object System.Drawing.Point(220, 550)
$btnUnblockApp.Size = New-Object System.Drawing.Size(180, 40)
$btnUnblockApp.Text = "Odblokuj zaznaczone"
$btnUnblockApp.BackColor = [System.Drawing.Color]::MediumSeaGreen
$btnUnblockApp.ForeColor = [System.Drawing.Color]::White
$btnUnblockApp.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabApps.Controls.Add($btnUnblockApp)

$btnBlockFolder = New-Object System.Windows.Forms.Button
$btnBlockFolder.Location = New-Object System.Drawing.Point(420, 550)
$btnBlockFolder.Size = New-Object System.Drawing.Size(180, 40)
$btnBlockFolder.Text = "Zablokuj folder..."
$btnBlockFolder.BackColor = [System.Drawing.Color]::DarkOrange
$btnBlockFolder.ForeColor = [System.Drawing.Color]::White
$btnBlockFolder.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabApps.Controls.Add($btnBlockFolder)

$btnAddManual = New-Object System.Windows.Forms.Button
$btnAddManual.Location = New-Object System.Drawing.Point(620, 550)
$btnAddManual.Size = New-Object System.Drawing.Size(180, 40)
$btnAddManual.Text = "Dodaj recznie..."
$btnAddManual.BackColor = [System.Drawing.Color]::MediumPurple
$btnAddManual.ForeColor = [System.Drawing.Color]::White
$btnAddManual.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabApps.Controls.Add($btnAddManual)

# ========== TAB 2: ZABLOKOWANE ==========
$tabBlocked = New-Object System.Windows.Forms.TabPage
$tabBlocked.Text = "Zablokowane"
$tabBlocked.BackColor = [System.Drawing.Color]::White
$tabControl.TabPages.Add($tabBlocked)

$labelBlockedTitle = New-Object System.Windows.Forms.Label
$labelBlockedTitle.Location = New-Object System.Drawing.Point(20, 20)
$labelBlockedTitle.Size = New-Object System.Drawing.Size(1000, 25)
$labelBlockedTitle.Text = "Lista zablokowanych aplikacji w Windows Firewall"
$labelBlockedTitle.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$tabBlocked.Controls.Add($labelBlockedTitle)

$dgvBlocked = New-Object System.Windows.Forms.DataGridView
$dgvBlocked.Location = New-Object System.Drawing.Point(20, 60)
$dgvBlocked.Size = New-Object System.Drawing.Size(1000, 480)
$dgvBlocked.AllowUserToAddRows = $false
$dgvBlocked.AllowUserToDeleteRows = $false
$dgvBlocked.ReadOnly = $true
$dgvBlocked.SelectionMode = "FullRowSelect"
$dgvBlocked.MultiSelect = $true
$dgvBlocked.AutoSizeColumnsMode = "Fill"
$dgvBlocked.BackgroundColor = [System.Drawing.Color]::WhiteSmoke

$dgvBlocked.ColumnCount = 2
$dgvBlocked.Columns[0].Name = "Aplikacja"
$dgvBlocked.Columns[0].Width = 300
$dgvBlocked.Columns[1].Name = "Sciezka"
$dgvBlocked.Columns[1].Width = 700

$tabBlocked.Controls.Add($dgvBlocked)

$labelStatusBlocked = New-Object System.Windows.Forms.Label
$labelStatusBlocked.Location = New-Object System.Drawing.Point(20, 550)
$labelStatusBlocked.Size = New-Object System.Drawing.Size(1000, 20)
$labelStatusBlocked.Text = "Ladowanie..."
$labelStatusBlocked.ForeColor = [System.Drawing.Color]::Gray
$tabBlocked.Controls.Add($labelStatusBlocked)

$btnRefreshBlocked = New-Object System.Windows.Forms.Button
$btnRefreshBlocked.Location = New-Object System.Drawing.Point(20, 575)
$btnRefreshBlocked.Size = New-Object System.Drawing.Size(180, 40)
$btnRefreshBlocked.Text = "Odswiez liste"
$btnRefreshBlocked.BackColor = [System.Drawing.Color]::LightBlue
$btnRefreshBlocked.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabBlocked.Controls.Add($btnRefreshBlocked)

$btnUnblockSelected = New-Object System.Windows.Forms.Button
$btnUnblockSelected.Location = New-Object System.Drawing.Point(220, 575)
$btnUnblockSelected.Size = New-Object System.Drawing.Size(180, 40)
$btnUnblockSelected.Text = "Odblokuj zaznaczone"
$btnUnblockSelected.BackColor = [System.Drawing.Color]::MediumSeaGreen
$btnUnblockSelected.ForeColor = [System.Drawing.Color]::White
$btnUnblockSelected.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabBlocked.Controls.Add($btnUnblockSelected)

$btnUnblockAll = New-Object System.Windows.Forms.Button
$btnUnblockAll.Location = New-Object System.Drawing.Point(420, 575)
$btnUnblockAll.Size = New-Object System.Drawing.Size(180, 40)
$btnUnblockAll.Text = "Odblokuj WSZYSTKIE"
$btnUnblockAll.BackColor = [System.Drawing.Color]::Orange
$btnUnblockAll.ForeColor = [System.Drawing.Color]::White
$btnUnblockAll.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabBlocked.Controls.Add($btnUnblockAll)

# Przycisk zamknij - teraz minimalizuje do tray
$btnMinimize = New-Object System.Windows.Forms.Button
$btnMinimize.Location = New-Object System.Drawing.Point(920, 730)
$btnMinimize.Size = New-Object System.Drawing.Size(150, 40)
$btnMinimize.Text = "Minimalizuj"
$btnMinimize.BackColor = [System.Drawing.Color]::Gray
$btnMinimize.ForeColor = [System.Drawing.Color]::White
$btnMinimize.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$btnMinimize.Add_Click({
    $script:mainForm.Hide()
    $script:mainForm.ShowInTaskbar = $false
})
$form.Controls.Add($btnMinimize)

# ========== FUNKCJE LADOWANIA ==========

function Load-Applications {
    param([bool]$ForceRescan = $false)
    
    $dgvApps.Rows.Clear()
    
    if ($script:allApps.Count -eq 0 -or $ForceRescan) {
        if (-not $ForceRescan) {
            $cachedApps = Load-AppCache
            if ($cachedApps) {
                $labelStatusApps.Text = "Wczytywanie z cache..."
                [System.Windows.Forms.Application]::DoEvents()
                
                $script:allApps = $cachedApps
                $script:allApps = Refresh-BlockStatus -Apps $script:allApps
                
                $script:labelCache.Text = "Cache: wczytano"
                $script:labelCache.ForeColor = [System.Drawing.Color]::Green
            }
        }
        
        if ($script:allApps.Count -eq 0) {
            $labelStatusApps.Text = "Skanowanie... 10-30 sekund..."
            [System.Windows.Forms.Application]::DoEvents()
            
            $script:allApps = Get-InstalledApplications
            
            if (Save-AppCache -Apps $script:allApps) {
                $script:labelCache.Text = "Cache: zapisano"
                $script:labelCache.ForeColor = [System.Drawing.Color]::Green
            }
        }
    }
    
    Refresh-DisplayOnly
    $labelStatusApps.Text = "Zaladowano $($script:allApps.Count) aplikacji"
    $labelStatusApps.ForeColor = [System.Drawing.Color]::Green
}

function Load-BlockedApplications {
    $dgvBlocked.Rows.Clear()
    $labelStatusBlocked.Text = "Ladowanie..."
    [System.Windows.Forms.Application]::DoEvents()
    
    $script:blockedApps = Get-BlockedApplications
    
    foreach ($app in $script:blockedApps) {
        $dgvBlocked.Rows.Add($app.Name, $app.FullPath) | Out-Null
    }
    
    $labelStatusBlocked.Text = "Zablokowanych: $($script:blockedApps.Count)"
}

# ========== EVENT HANDLERS ==========

$btnRefreshApps.Add_Click({
    Load-Applications -ForceRescan $true
})

$btnClearCache.Add_Click({
    if (Test-Path $script:cacheFile) {
        Remove-Item $script:cacheFile -Force
        $script:labelCache.Text = "Cache: wyczyszczono"
        $script:labelCache.ForeColor = [System.Drawing.Color]::Red
        $script:allApps = @()
        $dgvApps.Rows.Clear()
        $labelStatusApps.Text = "Cache wyczyszczony. Kliknij 'Przeskanuj'."
    }
})

$btnSearchApp.Add_Click({
    Refresh-DisplayOnly
})

$chkShowBlocked.Add_CheckedChanged({
    if ($script:allApps.Count -gt 0) {
        Refresh-DisplayOnly
    }
})

$txtSearchApp.Add_KeyDown({
    param($sender, $e)
    if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) {
        Refresh-DisplayOnly
        $e.SuppressKeyPress = $true
    }
})

$btnBlockApp.Add_Click({
    $selected = $dgvApps.SelectedRows
    
    if ($selected.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Zaznacz aplikacje", "Info", 0, 64)
        return
    }
    
    $result = [System.Windows.Forms.MessageBox]::Show(
        "Zablokowac $($selected.Count) aplikacji?",
        "Potwierdzenie", 4, 32
    )
    
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        $blocked = 0
        
        foreach ($row in $selected) {
            $app = $row.Tag
            if (Block-Application -AppPath $app.FullPath -AppName $app.Name) {
                $app.IsBlocked = $true
                $blocked++
            }
        }
        
        [System.Windows.Forms.MessageBox]::Show("Zablokowano: $blocked", "Sukces", 0, 64)
        
        Save-AppCache -Apps $script:allApps
        Refresh-DisplayOnly
        $labelStatusApps.Text = "Zaktualizowano - zablokowano $blocked"
        $labelStatusApps.ForeColor = [System.Drawing.Color]::Green
    }
})

$btnUnblockApp.Add_Click({
    $selected = $dgvApps.SelectedRows
    
    if ($selected.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Zaznacz aplikacje", "Info", 0, 64)
        return
    }
    
    $result = [System.Windows.Forms.MessageBox]::Show(
        "Odblokowac $($selected.Count) aplikacji?",
        "Potwierdzenie", 4, 32
    )
    
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        $unblocked = 0
        
        foreach ($row in $selected) {
            $app = $row.Tag
            if (Unblock-Application -AppName $app.Name) {
                $app.IsBlocked = $false
                $unblocked++
            }
        }
        
        [System.Windows.Forms.MessageBox]::Show("Odblokowano: $unblocked", "Sukces", 0, 64)
        
        Save-AppCache -Apps $script:allApps
        Refresh-DisplayOnly
        $labelStatusApps.Text = "Zaktualizowano - odblokowano $unblocked"
        $labelStatusApps.ForeColor = [System.Drawing.Color]::Green
    }
})

$btnBlockFolder.Add_Click({
    $folderBrowser = New-Object System.Windows.Forms.FolderBrowserDialog
    $folderBrowser.Description = "Wybierz folder"
    $folderBrowser.SelectedPath = "C:\Program Files"
    
    if ($folderBrowser.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $result = [System.Windows.Forms.MessageBox]::Show(
            "Zablokowac WSZYSTKIE .exe w:`n$($folderBrowser.SelectedPath)?",
            "Potwierdzenie", 4, 48
        )
        
        if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
            $stats = Block-Folder -FolderPath $folderBrowser.SelectedPath
            
            [System.Windows.Forms.MessageBox]::Show(
                "Zablokowano: $($stats.Blocked)`nBledow: $($stats.Failed)",
                "Wynik", 0, 64
            )
            
            $script:allApps = Refresh-BlockStatus -Apps $script:allApps
            Save-AppCache -Apps $script:allApps
            Refresh-DisplayOnly
        }
    }
})

$btnAddManual.Add_Click({
    $openFile = New-Object System.Windows.Forms.OpenFileDialog
    $openFile.Filter = "Pliki wykonywalne i skroty (*.exe;*.lnk)|*.exe;*.lnk|Wszystkie pliki (*.*)|*.*"
    $openFile.Title = "Wybierz plik do zablokowania"
    $openFile.Multiselect = $true
    
    if ($openFile.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $blocked = 0
        $failed = 0
        
        foreach ($filePath in $openFile.FileNames) {
            $targetPath = $filePath
            $fileName = [System.IO.Path]::GetFileName($filePath)
            
            # Jesli to skrot .lnk - wyciagnij cel
            if ($filePath -like "*.lnk") {
                try {
                    $shell = New-Object -ComObject WScript.Shell
                    $shortcut = $shell.CreateShortcut($filePath)
                    $targetPath = $shortcut.TargetPath
                    
                    if ([string]::IsNullOrWhiteSpace($targetPath) -or -not (Test-Path $targetPath)) {
                        [System.Windows.Forms.MessageBox]::Show("Nie mozna odczytac celu skrotu:`n$filePath", "Blad", 0, 16)
                        $failed++
                        continue
                    }
                    
                    $fileName = [System.IO.Path]::GetFileName($targetPath)
                } catch {
                    [System.Windows.Forms.MessageBox]::Show("Blad przetwarzania skrotu:`n$_", "Blad", 0, 16)
                    $failed++
                    continue
                }
            }
            
            # Zablokuj
            if (Block-Application -AppPath $targetPath -AppName $fileName) {
                $blocked++
                
                # Dodaj do listy jesli nie istnieje
                $exists = $script:allApps | Where-Object { $_.FullPath -eq $targetPath }
                if (-not $exists) {
                    $fileInfo = Get-Item $targetPath -ErrorAction SilentlyContinue
                    if ($fileInfo) {
                        $newApp = [PSCustomObject]@{
                            Name = $fileName
                            FolderName = "Portable/Recznie"
                            FullPath = $targetPath
                            FolderPath = [System.IO.Path]::GetDirectoryName($targetPath)
                            IsBlocked = $true
                            Size = [math]::Round($fileInfo.Length / 1MB, 2)
                        }
                        $script:allApps += $newApp
                    }
                }
            } else {
                $failed++
            }
        }
        
        if ($blocked -gt 0) {
            [System.Windows.Forms.MessageBox]::Show(
                "Zablokowano: $blocked aplikacji`nBledow: $failed",
                "Wynik", 0, 64
            )
            
            Save-AppCache -Apps $script:allApps
            Refresh-DisplayOnly
            $labelStatusApps.Text = "Dodano recznie $blocked aplikacji"
            $labelStatusApps.ForeColor = [System.Drawing.Color]::Green
        } else {
            [System.Windows.Forms.MessageBox]::Show("Nie udalo sie zablokowac zadnych plikow", "Blad", 0, 16)
        }
    }
})

$btnRefreshBlocked.Add_Click({
    Load-BlockedApplications
})

$btnUnblockSelected.Add_Click({
    $selected = $dgvBlocked.SelectedRows
    
    if ($selected.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Zaznacz aplikacje", "Info", 0, 64)
        return
    }
    
    $result = [System.Windows.Forms.MessageBox]::Show(
        "Odblokowac $($selected.Count)?",
        "Potwierdzenie", 4, 32
    )
    
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        $unblocked = 0
        foreach ($row in $selected) {
            $appName = $row.Cells[0].Value
            if (Unblock-Application -AppName $appName) {
                $unblocked++
            }
        }
        
        [System.Windows.Forms.MessageBox]::Show("Odblokowano: $unblocked", "Sukces", 0, 64)
        Load-BlockedApplications
        
        if ($script:allApps.Count -gt 0) {
            $script:allApps = Refresh-BlockStatus -Apps $script:allApps
            Save-AppCache -Apps $script:allApps
        }
    }
})

$btnUnblockAll.Add_Click({
    if ($script:blockedApps.Count -eq 0) {
        [System.Windows.Forms.MessageBox]::Show("Brak zablokowanych", "Info", 0, 64)
        return
    }
    
    $result = [System.Windows.Forms.MessageBox]::Show(
        "Odblokowac WSZYSTKIE $($script:blockedApps.Count)?",
        "Potwierdzenie", 4, 48
    )
    
    if ($result -eq [System.Windows.Forms.DialogResult]::Yes) {
        $unblocked = 0
        foreach ($app in $script:blockedApps) {
            if (Unblock-Application -AppName $app.Name) {
                $unblocked++
            }
        }
        
        [System.Windows.Forms.MessageBox]::Show("Odblokowano: $unblocked", "Sukces", 0, 64)
        Load-BlockedApplications
        
        if ($script:allApps.Count -gt 0) {
            $script:allApps = Refresh-BlockStatus -Apps $script:allApps
            Save-AppCache -Apps $script:allApps
        }
    }
})

# AUTO-START
Load-BlockedApplications

$cachedApps = Load-AppCache
if ($cachedApps) {
    $script:allApps = $cachedApps
    # ŁADUJ TYLKO Z CACHE - bez refresh! (użytkownik sam kliknie "Przeskanuj" jeśli chce)
    Refresh-DisplayOnly
    $script:labelCache.Text = "Cache: auto-wczytano"
    $script:labelCache.ForeColor = [System.Drawing.Color]::Green
    $labelStatusApps.Text = "Zaladowano $($script:allApps.Count) aplikacji z cache (kliknij Przeskanuj aby odswiezyc statusy)"
    $labelStatusApps.ForeColor = [System.Drawing.Color]::DarkOrange
}

# Pokaz okno przy starcie
$form.Add_Shown({
    $form.Activate()
})

# ApplicationContext - pozwala działać w tle bez blokowania
# WAŻNE: Przekaż $form do Application.Run!
[System.Windows.Forms.Application]::Run($script:mainForm)

# Cleanup przy wyjsciu
if ($script:notifyIcon) {
    $script:notifyIcon.Visible = $false
    $script:notifyIcon.Dispose()
}

# Cleanup GDI resources
if ($script:hIcon) {
    try {
        [System.Runtime.InteropServices.Marshal]::FreeHGlobal($script:hIcon)
    } catch {
        # Ignore errors
    }
}
