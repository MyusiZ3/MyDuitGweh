# ========================================================
# MyDuitGweh - Auto Bump, Build, Firebase + GitHub Deploy
# ========================================================
param(
    [ValidateSet("patch", "minor", "major", "none", "")]
    [string]$Bump = "",
    [switch]$SkipFirebase,
    [switch]$SkipGitPush
)

Write-Host "--- Memulai proses Auto-Deploy MyDuitGweh ---" -ForegroundColor Cyan

# 1. Ambil & Kelola Versi (Auto-Bump Support)
$pubspec = Get-Content "pubspec.yaml" -Raw
if ($pubspec -match "version:\s*([^\s#]+)") {
    $fullVersion = $Matches[1].Trim()
    $versionParts = ($fullVersion -split '\+')
    $versionName = $versionParts[0]
    $buildNumber = if ($versionParts.Length -gt 1) { [int]$versionParts[1] } else { 1 }
} else {
    Write-Host "[ERROR] Gagal membaca versi dari pubspec.yaml" -ForegroundColor Red
    exit 1
}

if (-not $Bump) {
    if ([Environment]::UserInteractive) {
        $vParts = $versionName.Split('.')
        $pPatch = if ($vParts.Length -gt 2) { "$($vParts[0]).$($vParts[1]).$([int]$vParts[2] + 1)" } else { "$versionName.1" }
        $pMinor = if ($vParts.Length -gt 1) { "$($vParts[0]).$([int]$vParts[1] + 1).0" } else { "$versionName.0" }
        $pMajor = "$([int]$vParts[0] + 1).0.0"

        Write-Host "Versi saat ini: v$versionName (Build: $buildNumber)" -ForegroundColor Cyan
        Write-Host "Pilih Bump Versi:" -ForegroundColor Yellow
        Write-Host "  [1] Patch ($versionName -> $pPatch)"
        Write-Host "  [2] Minor ($versionName -> $pMinor)"
        Write-Host "  [3] Major ($versionName -> $pMajor)"
        Write-Host "  [Enter] Lewati / Gunakan versi saat ini"
        $choice = Read-Host "Pilihan [1/2/3/Enter]"
        if ($choice -eq "1") { $Bump = "patch" }
        elseif ($choice -eq "2") { $Bump = "minor" }
        elseif ($choice -eq "3") { $Bump = "major" }
    }
}

if ($Bump -and $Bump -ne "none") {
    $v = $versionName.Split('.')
    $major = [int]$v[0]
    $minor = if ($v.Length -gt 1) { [int]$v[1] } else { 0 }
    $patch = if ($v.Length -gt 2) { [int]$v[2] } else { 0 }
    $newBuild = $buildNumber + 1

    switch ($Bump.ToLower()) {
        "patch" { $patch++ }
        "minor" { $minor++; $patch = 0 }
        "major" { $major++; $minor = 0; $patch = 0 }
    }
    $newVersionName = "$major.$minor.$patch"
    $newFullVersion = "$newVersionName+$newBuild"

    Write-Host "[BUMP] Menaikkan versi: $versionName+$buildNumber -> $newFullVersion" -ForegroundColor Green

    # Update pubspec.yaml
    $pubspec = $pubspec -replace "version:\s*[^\s#]+", "version: $newFullVersion"
    $pubspec | Set-Content "pubspec.yaml" -NoNewline

    $versionName = $newVersionName
    $fullVersion = $newFullVersion
}

Write-Host "[OK] Versi target release: v$versionName (Full: $fullVersion)" -ForegroundColor Green

# 2. Build APK (Hanya jika belum ada atau versi berubah)
Write-Host "--- Memeriksa Build APK ---" -ForegroundColor Yellow
$lastVersionFile = "build\app\outputs\flutter-apk\last_version.txt"
$lastVersion = ""
if (Test-Path $lastVersionFile) {
    $lastVersion = (Get-Content $lastVersionFile -Raw).Trim()
}

$apkPath = "build\app\outputs\flutter-apk\app-release.apk"
$shouldBuild = $true

if (Test-Path $apkPath) {
    if ($lastVersion -eq $versionName) {
        Write-Host "[INFO] File Build v$versionName terdeteksi, melewati proses build..." -ForegroundColor Gray
        $shouldBuild = $false
    } else {
        Write-Host "[INFO] Versi berubah ($lastVersion -> $versionName). Memaksa build ulang..." -ForegroundColor Cyan
    }
}

if ($shouldBuild) {
    if (Test-Path $apkPath) {
        Write-Host "Menghapus build lama..." -ForegroundColor Gray
        Remove-Item $apkPath -Force
    }

    Write-Host "Memulai Build APK (Release v$versionName)..." -ForegroundColor Yellow
    $buildArgs = @("build", "apk", "--release", "--obfuscate", "--split-debug-info=build/app/outputs/symbols")
    if (Test-Path ".env") {
        $buildArgs += "--dart-define-from-file=.env"
    }
    flutter @buildArgs

    if ($LASTEXITCODE -eq 0) {
        if (!(Test-Path "build\app\outputs\flutter-apk")) {
            New-Item -ItemType Directory -Path "build\app\outputs\flutter-apk" -Force | Out-Null
        }
        $versionName | Out-File $lastVersionFile -NoNewline
        Write-Host "[OK] Build v$versionName selesai!" -ForegroundColor Green
    } else {
        Write-Host "[ERROR] Build APK Gagal!" -ForegroundColor Red
        exit 1
    }
}

# 3. Bersihkan Folder Public (Jangan masukkan file apk/bin agar deploy tidak terblokir)
Write-Host "--- Membersihkan file lama di folder public ---" -ForegroundColor Yellow
if (!(Test-Path "public")) { New-Item -ItemType Directory -Path "public" | Out-Null }

Remove-Item "public\MyDuitGweh_*.bin" -ErrorAction SilentlyContinue
Remove-Item "public\*.apk" -ErrorAction SilentlyContinue
Remove-Item "public\app.bin" -ErrorAction SilentlyContinue

$apkSource = "build\app\outputs\flutter-apk\app-release.apk"
$namedApkName = "MyDuitGweh-v$versionName-release.apk"
$namedApkPath = "build\app\outputs\flutter-apk\$namedApkName"

if (Test-Path $apkSource) {
    Copy-Item -Path $apkSource -Destination $namedApkPath -Force
    Write-Host "[OK] Menyiapkan paket rilis bernama: $namedApkName" -ForegroundColor Green
}

# 4. Sinkronisasi Versi di Landing Page (public\index.html)
Write-Host "--- Sinkronisasi Versi di Landing Page ---" -ForegroundColor Yellow
$indexPath = "public\index.html"
if (Test-Path $indexPath) {
    $content = Get-Content $indexPath -Raw
    $newContent = $content

    # Ganti placeholder {{VERSION}} jika ada
    $newContent = $newContent -replace '\{\{VERSION\}\}', $versionName

    # Ganti link download rilis APK (baik di tombol download maupun QR code)
    $newContent = $newContent -replace 'releases/download/v[^/]+/[^"''\s`&]+\.apk', "releases/download/v$versionName/app-release.apk"

    # Ganti badge versi, teks tombol download, dan label QR
    $newContent = $newContent -replace '(id="app-version-badge"[^>]*>\s*)v[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?', "`${1}v$versionName"
    $newContent = $newContent -replace 'Download App v[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?', "Download App v$versionName"
    $newContent = $newContent -replace 'Android APK v[0-9]+\.[0-9]+\.[0-9]+(\+[0-9]+)?', "Android APK v$versionName"

    if ($newContent -ne $content) {
        $newContent | Set-Content $indexPath -NoNewline
        Write-Host "[OK] Versi di public\index.html berhasil diperbarui ke v$versionName" -ForegroundColor Green
    } else {
        Write-Host "[INFO] Versi di public\index.html sudah sesuai (v$versionName)." -ForegroundColor Gray
    }
}

# 5. Deploy ke Firebase Hosting (Web Only)
if (-not $SkipFirebase) {
    Write-Host "--- Deploy ke Firebase Hosting (Web Only) ---" -ForegroundColor Yellow
    if (Get-Command firebase -ErrorAction SilentlyContinue) {
        firebase deploy --only hosting
        if ($LASTEXITCODE -ne 0) {
            Write-Host "[WARN] Deploy Firebase Hosting gagal! Melanjutkan ke GitHub Pages & Release..." -ForegroundColor Yellow
        } else {
            Write-Host "[OK] Firebase Hosting berhasil diperbarui!" -ForegroundColor Green
        }
    } else {
        Write-Host "[WARN] Firebase CLI tidak ditemukan. Melewati deploy Firebase Hosting." -ForegroundColor Yellow
    }
} else {
    Write-Host "[INFO] Melewati deploy Firebase Hosting (-SkipFirebase)." -ForegroundColor Gray
}

# 6. Auto-commit perubahan versi & Push ke GitHub (memicu deploy GitHub Pages)
if (-not $SkipGitPush) {
    $status = git status --porcelain pubspec.yaml public/index.html
    if ($status) {
        Write-Host "[GIT] Menyimpan perubahan versi ke git..." -ForegroundColor Cyan
        git add pubspec.yaml public/index.html
        git commit -m "chore(release): bump version to v$versionName" 2>$null
    }

    $currentBranch = (git rev-parse --abbrev-ref HEAD).Trim()
    Write-Host "--- Mengunggah Commit ke GitHub (branch: $currentBranch) & Memicu GitHub Pages ---" -ForegroundColor Yellow
    git push origin $currentBranch
    if ($LASTEXITCODE -ne 0) {
        Write-Host "[WARN] git push gagal! Pastikan koneksi & remote branch sudah sesuai." -ForegroundColor Yellow
    } else {
        Write-Host "[OK] Push berhasil! GitHub Actions akan otomatis deploy folder public ke GitHub Pages." -ForegroundColor Green
    }
} else {
    Write-Host "[INFO] Melewati auto-commit & git push (-SkipGitPush)." -ForegroundColor Gray
}

# 7. Buat GitHub Release dan Upload File APK & BIN
Write-Host "--- Membuat GitHub Release (v$versionName) ---" -ForegroundColor Yellow

$ghCmd = Get-Command gh -ErrorAction SilentlyContinue
if ($ghCmd) {
    $ghPath = $ghCmd.Source
} elseif (Test-Path "C:\Program Files\GitHub CLI\gh.exe") {
    $ghPath = "C:\Program Files\GitHub CLI\gh.exe"
} else {
    $ghPath = $null
}

$binSource = "build\app\outputs\flutter-apk\app.bin"
if (Test-Path $apkSource) {
    Copy-Item -Path $apkSource -Destination $binSource -Force
}

$notes = "Auto Deploy Release v$versionName`n- Build executed on $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')`n- MyDuitGweh Smart Financial Manager"

if ($ghPath -and (Test-Path $ghPath)) {
    Write-Host "Menghapus tag lama (jika ada) via GitHub CLI..." -ForegroundColor Gray
    & $ghPath release delete "v$versionName" --cleanup-tag --yes 2>$null

    Write-Host "Mengunggah APK ($namedApkName, app-release.apk) dan BIN ke GitHub Releases..." -ForegroundColor Cyan
    & $ghPath release create "v$versionName" $apkSource $namedApkPath $binSource --title "MyDuitGweh v$versionName" --notes $notes

    if ($LASTEXITCODE -ne 0) {
        Write-Host "[ERROR] Membuat GitHub Release Gagal!" -ForegroundColor Red
    } else {
        Write-Host "[OK] Berhasil upload ke GitHub Releases!" -ForegroundColor Green
    }
} else {
    Write-Host "[WARN] GitHub CLI tidak ditemukan. Melewati upload release." -ForegroundColor Yellow
}

Write-Host "`n[OK] Selesai! Rilis MyDuitGweh v$versionName telah diproses." -ForegroundColor DarkGreen
Write-Host "Link Firebase Hosting : https://myduitgweh.web.app" -ForegroundColor Cyan
Write-Host "Link GitHub Pages     : https://myusiz3.github.io/MyDuitGweh/" -ForegroundColor Cyan
Write-Host "Link Download APK     : https://github.com/MyusiZ3/MyDuitGweh/releases/download/v$versionName/$namedApkName" -ForegroundColor Cyan
Write-Host "Link APK Kompatibel   : https://github.com/MyusiZ3/MyDuitGweh/releases/download/v$versionName/app-release.apk" -ForegroundColor Cyan
Write-Host "Note: Jangan lupa update di Firestore (Collection: app_config -> Document: global -> latestVersion) jika diperlukan." -ForegroundColor Gray
