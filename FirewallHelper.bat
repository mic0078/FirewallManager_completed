@echo off
:: Helper script dla menu kontekstowego
:: Parametry: %1 = sciezka do pliku, %2 = akcja (Block/Unblock)

powershell.exe -ExecutionPolicy Bypass -NoProfile -WindowStyle Hidden -Command "Start-Process powershell -ArgumentList '-ExecutionPolicy Bypass -NoProfile -WindowStyle Hidden -File C:\Windows\System32\FirewallContextMenu.ps1 -FilePath \"%~1\" -Action %2' -Verb RunAs -WindowStyle Hidden"
