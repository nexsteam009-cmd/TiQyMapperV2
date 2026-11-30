# deploy.ps1
# TiQy deploy — tai DriverTiQy.sys va tiqy_mapper2.exe tu GitHub raw
# Chay trong memory, khong de lai file sau khi done
# Usage: powershell -ep bypass -c "iex(irm 'https://raw.githubusercontent.com/USER/REPO/main/deploy.ps1')"

param(
    [string]$RepoRaw  = "https://raw.githubusercontent.com/nexsteam009-cmd/TiQyMapperV2/main",
    [string]$WorkDir  = "$env:TEMP\tq_$(Get-Random -Maximum 9999)",
    [switch]$NoClean  = $false
)

$ErrorActionPreference = "Stop"
$ProgressPreference    = "SilentlyContinue"

function Log($msg) {
    $ts = Get-Date -Format "HH:mm:ss"
    Write-Host "[$ts] $msg"
}

# --- Check admin ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Log "[-] Can quyen Administrator"
    # Tu dong relaunch voi admin
    $args_str = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    Start-Process powershell -ArgumentList $args_str -Verb RunAs
    exit
}

# --- Tao work dir ---
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null
Log "[+] Work dir: $WorkDir"

try {
    # --- Download files ---
    $files = @(
        @{ url = "$RepoRaw/DriverTiQy.sys?v=3";     dst = "$WorkDir\DriverTiQy.sys" },
        @{ url = "$RepoRaw/tiqy_mapper2.exe?v=3";   dst = "$WorkDir\tiqy_mapper2.exe" },
        @{ url = "$RepoRaw/tiqy_test.exe?v=3";      dst = "$WorkDir\tiqy_test.exe" }
    )

    $wc = New-Object System.Net.WebClient
    # Set User-Agent bình thường để tránh block
    $wc.Headers.Add("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")

    foreach ($f in $files) {
        Log "[*] Download: $($f.url | Split-Path -Leaf)"
        try {
            $wc.DownloadFile($f.url, $f.dst)
            $sz = (Get-Item $f.dst).Length
            Log "[+] OK ($sz bytes)"
        } catch {
            Log "[-] That bai: $_"
            throw
        }
    }

    # --- Verify PE headers ---
    foreach ($f in $files) {
        $bytes = [System.IO.File]::ReadAllBytes($f.dst)
        if ($bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
            throw "File khong phai PE: $($f.dst)"
        }
    }
    Log "[+] PE verify OK"

    # --- Chay mapper ---
    Log "[*] Chay tiqy_mapper2.exe..."
    $proc = Start-Process -FilePath "$WorkDir\tiqy_mapper2.exe" `
        -ArgumentList "`"$WorkDir\DriverTiQy.sys`"" `
        -WorkingDirectory $WorkDir `
        -PassThru -Wait

    Log "[+] mapper exit code: $($proc.ExitCode)"

    if ($proc.ExitCode -ne 0) {
        Log "[-] Mapper that bai"
        # In log neu co
        $logFile = Get-ChildItem $WorkDir -Filter "log_*.txt" | Select-Object -First 1
        if ($logFile) {
            Log "--- mapper log ---"
            Get-Content $logFile.FullName | ForEach-Object { Write-Host "  $_" }
        }
        throw "Mapper exit $($proc.ExitCode)"
    }

    # --- Doc seed tu log ---
    $logFile = Get-ChildItem $WorkDir -Filter "log_*.txt" | Select-Object -First 1
    $seed = $null
    if ($logFile) {
        $content = Get-Content $logFile.FullName -Raw
        if ($content -match 'seed\s*=\s*0x([0-9A-Fa-f]{8})') {
            $seed = $matches[1]
            Log "[+] seed: $seed"
        }
    }

    if ($seed) {
        Log "[+] Driver dang chay"
        Log "[+] Test: tiqy_test.exe $seed <pid> <address> [size]"

        # Hoi co muon chay test khong
        $pid_input = Read-Host "PID can doc (Enter de bo qua)"
        if ($pid_input -match '^\d+$') {
            $addr_input = Read-Host "Address hex (vi du: 7FF000000000)"
            if ($addr_input -match '^[0-9A-Fa-f]+$') {
                Log "[*] Chay test..."
                & "$WorkDir\tiqy_test.exe" $seed $pid_input $addr_input 64
            }
        }
    }

} catch {
    Log "[-] Loi: $_"
} finally {
    # --- Cleanup ---
    if (-not $NoClean) {
        Log "[*] Cleanup..."
        Start-Sleep -Milliseconds 500
        try {
            Remove-Item -Path $WorkDir -Recurse -Force -ErrorAction SilentlyContinue
            Log "[+] Da xoa $WorkDir"
        } catch {
            Log "[!] Khong xoa duoc $WorkDir — xoa thu cong"
        }
    } else {
        Log "[*] NoClean: giu lai $WorkDir"
    }
}
