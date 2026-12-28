# Checks Lanternfall and builds build/Lanternfall.exe, build/Lanternfall.apk,
# and their 3D twins build/Lanternfall-3D.exe and build/Lanternfall-3D.apk with
# the self-contained Godot that ci/fetch-godot.ps1 prepared in -GodotDir. Runs
# on both Windows (PS 5.1 / pwsh 7) and Linux (pwsh 7).
#
# Use -Target to select what to export ("all", "windows", "android", or "none"
# for tests only) and -SkipTests to skip the autotest matrix when a separate
# job or local `gh signoff` already verified the commit.
#
# The APK is signed with the key in ANDROID_KEYSTORE_BASE64 (plus
# ANDROID_KEYSTORE_USER and ANDROID_KEYSTORE_PASSWORD) when those are set.
# Without them it is signed with a key made on the spot: it installs and runs,
# but cannot update a copy signed with a different key.
param(
	[Parameter(Mandatory = $true)][string]$GodotDir,
	[ValidateSet("all", "windows", "android", "none")]
	[string]$Target = "all",
	[switch]$SkipTests,
	[string]$AndroidSdk = $env:ANDROID_HOME,
	[string]$JavaHome = $env:JAVA_HOME,
	# Stamped into exports when given, e.g. -VersionName 1.0.7 -VersionCode 7.
	# Android only accepts an update whose version code is higher than the installed one.
	[string]$VersionName = "",
	[int]$VersionCode = 0
)
$ErrorActionPreference = "Stop"

$onLinux = ($PSVersionTable.PSVersion.Major -ge 6) -and $IsLinux
$wantWindows = ($Target -eq "all" -or $Target -eq "windows")
$wantAndroid = ($Target -eq "all" -or $Target -eq "android")
if ($wantWindows -and $onLinux) {
	throw "Windows exports (with rcedit icon/version stamping) must run on Windows."
}

$repo = Split-Path -Parent $PSScriptRoot
$GodotDir = (Resolve-Path $GodotDir).Path
$godotFilter = if ($onLinux) { "Godot_v*_linux.x86_64" } else { "Godot_v*_console.exe" }
$godot = (Get-ChildItem $GodotDir -File -Filter $godotFilter | Select-Object -First 1).FullName
if (-not $godot) { throw "No Godot executable matching '$godotFilter' in $GodotDir" }

function Slash([string]$p) { $p.Replace("\", "/") }

# --- Export tool setup (only what -Target needs) ---------------------------------
$work = Join-Path ([IO.Path]::GetTempPath()) "lanternfall-ci"
$apksigner = $null
$releaseKey = $null

if ($wantAndroid) {
	if (-not $AndroidSdk) { $AndroidSdk = $env:ANDROID_SDK_ROOT }
	if (-not $AndroidSdk -or -not (Test-Path (Join-Path $AndroidSdk "platform-tools"))) {
		throw "Android SDK not found: '$AndroidSdk'"
	}
	$keytoolRel = if ($onLinux) { "bin/keytool" } else { "bin\keytool.exe" }
	$keytool = if ($JavaHome) { Join-Path $JavaHome $keytoolRel } else { "" }
	if (-not $JavaHome -or -not (Test-Path $keytool)) { throw "JDK not found: '$JavaHome'" }
	$signerName = if ($onLinux) { "apksigner" } else { "apksigner.bat" }
	$apksigner = (Get-ChildItem (Join-Path $AndroidSdk "build-tools") -Recurse -File -Filter $signerName |
		Sort-Object FullName | Select-Object -Last 1).FullName
	if (-not $apksigner) { throw "apksigner not found under '$AndroidSdk/build-tools'" }

	function New-Keystore([string]$Path, [string]$Alias, [string]$Pass) {
		$prevPref = $ErrorActionPreference
		$ErrorActionPreference = "Continue"
		try {
			& $keytool -genkeypair -keyalg RSA -keysize 2048 -validity 10000 -storetype pkcs12 `
				-alias $Alias -keypass $Pass -storepass $Pass -keystore $Path -dname "CN=Lanternfall CI" 2>&1 | Out-Null
			$code = $LASTEXITCODE
		} finally {
			$ErrorActionPreference = $prevPref
		}
		if ($code -ne 0) { throw "keytool could not create $Path" }
	}
}

if ($wantWindows -or $wantAndroid) {
	# Keys live in a temporary folder, never in -GodotDir: that folder is cached.
	# Safe save (write a .tmp, then rename it over the file) is off: on the CI
	# runner a scanner can hold the fresh .tmp open, the rename fails and the
	# export with it ("Safe save failed ... packtmp").
	$editorData = Join-Path $GodotDir "editor_data"
	New-Item -ItemType Directory -Force $work, $editorData | Out-Null

	$settings = [Collections.Generic.List[string]]::new()
	$settings.Add('[gd_resource type="EditorSettings" format=3]')
	$settings.Add('')
	$settings.Add('[resource]')
	if ($wantAndroid) {
		$debugKey = Join-Path $work "debug.keystore"
		if (-not (Test-Path $debugKey)) { New-Keystore $debugKey "androiddebugkey" "android" }
		$settings.Add("export/android/java_sdk_path = `"$(Slash $JavaHome)`"")
		$settings.Add("export/android/android_sdk_path = `"$(Slash $AndroidSdk)`"")
		$settings.Add("export/android/debug_keystore = `"$(Slash $debugKey)`"")
		$settings.Add('export/android/debug_keystore_user = "androiddebugkey"')
		$settings.Add('export/android/debug_keystore_pass = "android"')
	}
	if ($wantWindows) {
		$settings.Add("export/windows/rcedit = `"$(Slash (Join-Path $GodotDir "rcedit-x64.exe"))`"")
	}
	$settings.Add('filesystem/on_save/safe_save_on_backup_then_rename = false')
	$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
	[IO.File]::WriteAllText((Join-Path $editorData "editor_settings-4.3.tres"), ($settings -join "`n") + "`n", $utf8NoBom)
}

if ($wantAndroid) {
	# --- The key the APK is signed with ------------------------------------------
	$releaseKey = Join-Path $work "release.keystore"
	if ($env:ANDROID_KEYSTORE_BASE64) {
		[IO.File]::WriteAllBytes($releaseKey, [Convert]::FromBase64String($env:ANDROID_KEYSTORE_BASE64))
		$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = $env:ANDROID_KEYSTORE_USER
		$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $env:ANDROID_KEYSTORE_PASSWORD
		Write-Host "Signing the APK with the key from ANDROID_KEYSTORE_BASE64."
	} else {
		Remove-Item $releaseKey -ErrorAction SilentlyContinue
		$pass = [Guid]::NewGuid().ToString("N")
		New-Keystore $releaseKey "lanternfall" $pass
		$env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = "lanternfall"
		$env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = $pass
		Write-Host "::warning::No signing key configured: this APK is signed with a throwaway key and cannot update an installed copy."
	}
	$env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = Slash $releaseKey
}

# --- Version numbers -------------------------------------------------------------
if ($VersionName -and ($wantWindows -or $wantAndroid)) {
	$presets = Join-Path $repo "export_presets.cfg"
	$text = Get-Content $presets -Raw
	$text = $text -replace '(?m)^version/name=".*"\r?$', "version/name=`"$VersionName`""
	if ($VersionCode -gt 0) { $text = $text -replace '(?m)^version/code=\d+\r?$', "version/code=$VersionCode" }
	if ($VersionName -match '^\d+(\.\d+){0,3}$') {
		# Windows wants exactly four numbers.
		$four = (($VersionName.Split(".") + "0", "0", "0") | Select-Object -First 4) -join "."
		$text = $text -replace '(?m)^application/(file|product)_version=".*"\r?$', "application/`$1_version=`"$four`""
	}
	$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
	[IO.File]::WriteAllText($presets, $text, $utf8NoBom)
	Write-Host "Version $VersionName (code $VersionCode)"
}

# --- Helpers ---------------------------------------------------------------------
function Invoke-Godot([string[]]$GodotArgs, [string]$What) {
	Write-Host "::group::$What"
	$prevPref = $ErrorActionPreference
	$ErrorActionPreference = "Continue"
	try {
		$out = & $godot --headless --path $repo @GodotArgs 2>&1 | ForEach-Object { "$_" }
		$code = $LASTEXITCODE
	} finally {
		$ErrorActionPreference = $prevPref
	}
	$out | Where-Object { $_ -notmatch "^\s*(ADDING:|savepack: step|$)" } | ForEach-Object { Write-Host $_ }
	Write-Host "::endgroup::"
	if ($code -ne 0) { throw "$What failed (exit code $code)" }
	if ($out -match "SCRIPT ERROR|Parse Error|Failed to load script") { throw "$What reported script errors" }
}

function Invoke-GodotTestsParallel {
	# Run every --fixed-fps 60 verification suite concurrently with isolated
	# --savetag slots (~10x faster than wall-clock runs). --audio runs solo right
	# afterward at normal pace (~2-3s) so heavy parallel CPU load cannot starve
	# Sfx._build_sfx during audio_test()'s 1.5s wait.
	$parallelSuites = @(
		@{ Name = "smoke";        Args = @("--fixed-fps", "60", "--quit-after", "120") },
		@{ Name = "feel";         Args = @("--fixed-fps", "60", "--", "--autotest", "--feel", "--savetag=ci_feel") },
		@{ Name = "touch";        Args = @("--fixed-fps", "60", "--", "--autotest", "--touch", "--savetag=ci_touch") },
		@{ Name = "mechanics-2d"; Args = @("--fixed-fps", "60", "--", "--autotest", "--mechanics", "--2d", "--savetag=ci_mech2d") },
		@{ Name = "mechanics-3d"; Args = @("--fixed-fps", "60", "--", "--autotest", "--mechanics", "--3d", "--savetag=ci_mech3d") },
		@{ Name = "progress-2d";  Args = @("--fixed-fps", "60", "--", "--autotest", "--progress", "--2d", "--savetag=ci_prog2d") },
		@{ Name = "progress-3d";  Args = @("--fixed-fps", "60", "--", "--autotest", "--progress", "--3d", "--savetag=ci_prog3d") },
		@{ Name = "wild-2d";      Args = @("--fixed-fps", "60", "--", "--autotest", "--wild", "--2d", "--savetag=ci_wild2d") },
		@{ Name = "wild-3d";      Args = @("--fixed-fps", "60", "--", "--autotest", "--wild", "--3d", "--savetag=ci_wild3d") }
	)
	$soloSuites = @(
		@{ Name = "audio";        Args = @("--", "--autotest", "--audio", "--savetag=ci_audio") }
	)

	$logDir = Join-Path ([IO.Path]::GetTempPath()) ("lanternfall-tests-" + [Guid]::NewGuid().ToString("N"))
	New-Item -ItemType Directory -Force $logDir | Out-Null
	$totalSw = [Diagnostics.Stopwatch]::StartNew()
	$allJobs = @()
	$timeoutSec = 180.0

	function Wait-Batch([object[]]$Batch) {
		while ($Batch | Where-Object { -not $_.Done }) {
			foreach ($j in $Batch) {
				if ($j.Done) { continue }
				if ($j.Proc.HasExited) {
					$j.Proc.WaitForExit()
					$j.Sw.Stop()
					$j.Sec = $j.Sw.Elapsed.TotalSeconds
					$j.ExitCode = $j.Proc.ExitCode
					$j.Done = $true
				} elseif ($j.Sw.Elapsed.TotalSeconds -gt $timeoutSec) {
					try { $j.Proc.Kill() } catch {}
					$j.Sw.Stop()
					$j.Sec = $j.Sw.Elapsed.TotalSeconds
					$j.TimedOut = $true
					$j.Done = $true
				}
			}
			Start-Sleep -Milliseconds 50
		}
	}

	function Start-Suite([hashtable]$Suite) {
		$outPath = Join-Path $logDir ($Suite.Name + ".out.log")
		$errPath = Join-Path $logDir ($Suite.Name + ".err.log")
		$fullArgs = @("--headless", "--path", ".") + $Suite.Args
		$sw = [Diagnostics.Stopwatch]::StartNew()
		$p = Start-Process -FilePath $godot -ArgumentList $fullArgs -WorkingDirectory $repo `
			-NoNewWindow -PassThru -RedirectStandardOutput $outPath -RedirectStandardError $errPath
		# Reading Handle before exit keeps ExitCode readable on Windows PS 5.1.
		try { $null = $p.Handle } catch {}
		[pscustomobject]@{
			Name     = $Suite.Name
			Proc     = $p
			OutPath  = $outPath
			ErrPath  = $errPath
			Sw       = $sw
			Done     = $false
			TimedOut = $false
			ExitCode = -1
			Sec      = 0.0
		}
	}

	try {
		# Run solo wall-clock suites (--audio) first on an idle CPU so the
		# background SFX synthesis thread finishes well inside its 1.5s wait.
		foreach ($s in $soloSuites) {
			$solo = @(Start-Suite $s)
			Wait-Batch $solo
			$allJobs += $solo
		}

		$batch = @()
		foreach ($s in $parallelSuites) {
			$batch += Start-Suite $s
		}
		Wait-Batch $batch
		$allJobs += $batch
		$totalSw.Stop()

		$results = @()
		$failed = @()
		$sumSec = 0.0
		Write-Host ("Autotests ({0} suites: {1} parallel + {2} solo):" -f $allJobs.Count, $parallelSuites.Count, $soloSuites.Count)
		foreach ($j in $allJobs) {
			$sumSec += $j.Sec
			$stdout = if (Test-Path $j.OutPath) { Get-Content $j.OutPath -Raw -ErrorAction SilentlyContinue } else { "" }
			$stderr = if (Test-Path $j.ErrPath) { Get-Content $j.ErrPath -Raw -ErrorAction SilentlyContinue } else { "" }
			$combined = ($stdout + "`n" + $stderr)
			$hasFail = ($combined -cmatch '\bFAIL\b')
			$hasScriptErr = ($combined -match 'SCRIPT ERROR|Parse Error|Failed to load script')
			$ok = (-not $j.TimedOut) -and ($j.ExitCode -eq 0) -and (-not $hasFail) -and (-not $hasScriptErr)
			$status = if ($ok) { "PASS" } elseif ($j.TimedOut) { "TIME" } else { "FAIL" }
			Write-Host ("  {0,-14} {1,-4}  exit={2,-3}  {3,6:N2}s" -f $j.Name, $status, $j.ExitCode, $j.Sec)
			$results += [pscustomobject]@{ Name = $j.Name; Status = $status; Ok = $ok; Out = $stdout; Err = $stderr }
			if (-not $ok) {
				$failed += $j.Name
			}
		}
		Write-Host ("Total wall time: {0:N2}s (sum of suites: {1:N2}s)" -f $totalSw.Elapsed.TotalSeconds, $sumSec)

		foreach ($r in $results) {
			Write-Host "::group::Test log: $($r.Name) ($($r.Status))"
			if ($r.Out) { Write-Host $r.Out.TrimEnd() }
			if (-not $r.Ok -and $r.Err) { Write-Host $r.Err.TrimEnd() }
			Write-Host "::endgroup::"
		}

		if ($failed.Count -gt 0) {
			throw ("Autotests failed: " + ($failed -join ", "))
		}
	} finally {
		Remove-Item -Recurse -Force $logDir -ErrorAction SilentlyContinue
	}
}

# --- Import, check, then export --------------------------------------------------
# Import once before fanning out so every parallel process reads a settled .godot/.
Invoke-Godot @("--import") "Import the project"

if (-not $SkipTests) {
	Invoke-GodotTestsParallel
}

if (-not $wantWindows -and -not $wantAndroid) {
	return
}

$build = Join-Path $repo "build"
New-Item -ItemType Directory -Force $build | Out-Null
$exes = if ($wantWindows) { @("Lanternfall.exe", "Lanternfall-3D.exe" | ForEach-Object { Join-Path $build $_ }) } else { @() }
$apks = if ($wantAndroid) { @("Lanternfall.apk", "Lanternfall-3D.apk" | ForEach-Object { Join-Path $build $_ }) } else { @() }
Remove-Item ($exes + $apks) -ErrorAction SilentlyContinue

if ($wantWindows) {
	Invoke-Godot @("--export-release", "Windows Desktop", "build/Lanternfall.exe") "Export the Windows build"
	Invoke-Godot @("--export-release", "Windows Desktop 3D", "build/Lanternfall-3D.exe") "Export the Windows 3D build"
}
if ($wantAndroid) {
	Invoke-Godot @("--export-release", "Android", "build/Lanternfall.apk") "Export the Android build"
	Invoke-Godot @("--export-release", "Android 3D", "build/Lanternfall-3D.apk") "Export the Android 3D build"
}

# Godot can report success without writing a usable file, so look at the results.
foreach ($f in ($exes + $apks)) {
	if (-not (Test-Path $f) -or (Get-Item $f).Length -lt 20MB) { throw "$f is missing or too small" }
}

if ($wantAndroid) {
	foreach ($apk in $apks) {
		& $apksigner verify $apk
		if ($LASTEXITCODE -ne 0) { throw "The signature of $apk does not verify" }
	}
	Remove-Item (Join-Path $build "*.idsig"), $releaseKey -ErrorAction SilentlyContinue
}

Get-Item ($exes + $apks) | ForEach-Object { "{0,8:N1} MB  {1}" -f ($_.Length / 1MB), $_.Name }

# What the finished files say about themselves.
if ($wantAndroid) {
	$aaptName = if ($onLinux) { "aapt2" } else { "aapt2.exe" }
	$aapt = Join-Path (Split-Path $apksigner) $aaptName
	foreach ($apk in $apks) {
		(& $aapt dump badging $apk | Select-String "^package:").Line -replace " platformBuild.*", ""
	}
	# The fingerprint of the key the APKs were signed with (public, safe to show).
	(& $apksigner verify --print-certs $apks[0] | Select-String "SHA-256 digest").Line
}
if ($wantWindows) {
	foreach ($exe in $exes) {
		"{0}: version {1}" -f (Split-Path $exe -Leaf), (Get-Item $exe).VersionInfo.FileVersion
	}
}
