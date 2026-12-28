# Runs Lanternfall's headless autotest suites in parallel and optionally stamps
# the current commit green on GitHub with `gh signoff` (basecamp/gh-signoff).
# Compatible with Windows PowerShell 5.1 and PowerShell 7+.
param(
	[string]$Godot = "",
	[switch]$Signoff,
	[switch]$ForceSignoff,
	[switch]$Fast
)

$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot

function Resolve-Godot([string]$Explicit) {
	if ($Explicit) {
		if (Test-Path $Explicit) { return (Resolve-Path $Explicit).Path }
		$cmd = Get-Command $Explicit -ErrorAction SilentlyContinue
		if ($cmd) { return $cmd.Source }
		throw "Godot executable not found: '$Explicit'"
	}
	$candidates = @(
		$env:GODOT,
		"D:\Ayan\Setup\Godot_v4.3-stable_win64.exe\Godot_v4.3-stable_win64_console.exe",
		"D:\Ayan\Setup\Godot_v4.3-stable_win64.exe\Godot_v4.3-stable_win64.exe"
	)
	foreach ($c in $candidates) {
		if ($c -and (Test-Path $c)) { return (Resolve-Path $c).Path }
	}
	foreach ($name in @("godot-console", "godot4", "godot")) {
		$cmd = Get-Command $name -ErrorAction SilentlyContinue
		if ($cmd) { return $cmd.Source }
	}
	throw "Could not find Godot 4.3. Pass -Godot <path> or add godot to PATH."
}

$godotPath = Resolve-Godot $Godot

# Every suite except --audio passes cleanly under --fixed-fps 60.
# --audio waits on game-time `await w(1.5)` while Sfx._build_sfx synthesises
# cues on a real-time thread, so it runs at normal fps once the initial CPU
# spike eases (Deferred=$true), adding ~0s to total wall time.
$fullSuites = @(
	@{ Name = "feel";         Args = @("--feel");              FixedFps = $true;  Deferred = $false; Pass = "(?m)^FEEL PASS\r?$" }
	@{ Name = "touch";        Args = @("--touch");             FixedFps = $true;  Deferred = $false; Pass = "(?m)^TOUCH ok\b" }
	@{ Name = "mechanics-2d"; Args = @("--mechanics", "--2d"); FixedFps = $true;  Deferred = $false; Pass = "(?m)^MECH PASS\r?$" }
	@{ Name = "mechanics-3d"; Args = @("--mechanics", "--3d"); FixedFps = $true;  Deferred = $false; Pass = "(?m)^MECH PASS\r?$" }
	@{ Name = "progress-2d";  Args = @("--progress", "--2d");  FixedFps = $true;  Deferred = $false; Pass = "(?m)^PROG PASS\r?$" }
	@{ Name = "progress-3d";  Args = @("--progress", "--3d");  FixedFps = $true;  Deferred = $false; Pass = "(?m)^PROG PASS\r?$" }
	@{ Name = "wild-2d";      Args = @("--wild", "--2d");      FixedFps = $true;  Deferred = $false; Pass = "(?m)^WILD PASS\r?$" }
	@{ Name = "wild-3d";      Args = @("--wild", "--3d");      FixedFps = $true;  Deferred = $false; Pass = "(?m)^WILD PASS\r?$" }
	@{ Name = "audio";        Args = @("--audio");             FixedFps = $false; Deferred = $true;  Pass = "(?m)^AUDIO PASS\r?$" }
)

if ($Fast) {
	$suites = @($fullSuites | Where-Object { $_.Name -notlike "*-3d" })
	$modeLabel = "fast"
} else {
	$suites = $fullSuites
	$modeLabel = "full"
}

$runId = [Guid]::NewGuid().ToString("N").Substring(0, 8)
$tmpDir = Join-Path ([IO.Path]::GetTempPath()) "lanternfall-local-ci-$runId"
New-Item -ItemType Directory -Force $tmpDir | Out-Null

function Start-Suite($Suite) {
	$outLog = Join-Path $tmpDir "$($Suite.Name).out.log"
	$errLog = Join-Path $tmpDir "$($Suite.Name).err.log"
	$tag = "lci_${runId}_$($Suite.Name -replace '[^a-zA-Z0-9]', '')"
	$argList = @("--headless")
	if ($Suite.FixedFps) { $argList += @("--fixed-fps", "60") }
	$argList += @("--path", $repo, "--", "--autotest") + $Suite.Args + @("--savetag=$tag")
	$sw = [Diagnostics.Stopwatch]::StartNew()
	$proc = Start-Process -FilePath $godotPath -ArgumentList $argList -WorkingDirectory $repo `
		-NoNewWindow -PassThru -RedirectStandardOutput $outLog -RedirectStandardError $errLog
	# Touch Handle immediately so Windows PowerShell 5.1 populates ExitCode after exit.
	$null = $proc.Handle
	return [PSCustomObject]@{
		Name     = $Suite.Name
		FixedFps = $Suite.FixedFps
		Pass     = $Suite.Pass
		Proc     = $proc
		Sw       = $sw
		OutLog   = $outLog
		ErrLog   = $errLog
		Done     = $false
		Secs     = 0.0
	}
}

Write-Host ("Lanternfall local CI ({0}: {1} suites)" -f $modeLabel, $suites.Count) -ForegroundColor Cyan
Write-Host ("Godot: {0}" -f $godotPath) -ForegroundColor DarkGray
Write-Host ""

$jobs = New-Object System.Collections.ArrayList
$deferred = @($suites | Where-Object { $_.Deferred })
$deferredIdx = 0
$swAll = [Diagnostics.Stopwatch]::StartNew()
$results = @()

try {
	foreach ($s in ($suites | Where-Object { -not $_.Deferred })) {
		[void]$jobs.Add((Start-Suite $s))
	}

	while ($true) {
		$running = 0
		foreach ($j in $jobs) {
			if (-not $j.Done) {
				if ($j.Proc.HasExited) {
					$j.Sw.Stop()
					$j.Done = $true
					$j.Secs = $j.Sw.Elapsed.TotalSeconds
				} else {
					$running++
				}
			}
		}

		# Launch deferred real-time suites (such as --audio) once <= 2 processes remain
		# so the background synthesis thread is not starved by startup contention.
		while ($deferredIdx -lt $deferred.Count -and $running -le 2) {
			[void]$jobs.Add((Start-Suite $deferred[$deferredIdx]))
			$deferredIdx++
			$running++
		}

		if ($running -eq 0 -and $deferredIdx -ge $deferred.Count) { break }
		Start-Sleep -Milliseconds 50
	}

	$swAll.Stop()

	foreach ($j in $jobs) {
		$j.Proc.WaitForExit()
		$code = $j.Proc.ExitCode
		$outText = if (Test-Path $j.OutLog) { Get-Content $j.OutLog -Raw } else { "" }
		$errText = if (Test-Path $j.ErrLog) { Get-Content $j.ErrLog -Raw } else { "" }
		$both = "$outText`n$errText"

		$hasScriptErr = $both -match "SCRIPT ERROR|Parse Error|Failed to load script"
		$hasFailLine = $both -match "(?m)^(TOUCH|AUDIO|FEEL|MECH|PROG|WILD|ROOMS|VIEW3D)\b.*\bFAIL\b"
		$hasPassMark = $both -match $j.Pass

		$reason = ""
		if ($code -ne 0) { $reason = "exit=$code" }
		elseif ($hasScriptErr) { $reason = "script error" }
		elseif ($hasFailLine) { $reason = "assertion failed" }
		elseif (-not $hasPassMark) { $reason = "missing pass marker" }

		$ok = ($reason -eq "")
		$detail = @()
		if (-not $ok) {
			$detail = @(($both -split "`r?`n") |
				Where-Object { $_ -match "FAIL|SCRIPT ERROR|Parse Error|Failed to load script" } |
				Select-Object -First 20)
			if ($detail.Count -eq 0) {
				$detail = @(($both -split "`r?`n") | Where-Object { $_.Trim() -ne "" } | Select-Object -Last 12)
			}
		}

		$results += [PSCustomObject]@{
			Name   = $j.Name
			Mode   = if ($j.FixedFps) { "fixed60" } else { "real" }
			Ok     = $ok
			Reason = $reason
			Secs   = $j.Secs
			Detail = $detail
		}
	}
} finally {
	foreach ($j in $jobs) {
		try {
			if (-not $j.Proc.HasExited) { $j.Proc.Kill() }
		} catch { }
	}
	Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
}

Write-Host ("{0,-14} {1,-7} {2,-6} {3,8}" -f "Suite", "Mode", "Status", "Duration")
Write-Host ("{0,-14} {1,-7} {2,-6} {3,8}" -f "-------------", "-------", "------", "--------")
foreach ($r in $results) {
	$statusText = if ($r.Ok) { "PASS" } else { "FAIL" }
	$color = if ($r.Ok) { "Green" } else { "Red" }
	$line = "{0,-14} {1,-7} {2,-6} {3,7:N2}s" -f $r.Name, $r.Mode, $statusText, $r.Secs
	if (-not $r.Ok -and $r.Reason) { $line += "  ($($r.Reason))" }
	Write-Host $line -ForegroundColor $color
}
Write-Host ("{0,-14} {1,-7} {2,-6} {3,8}" -f "-------------", "-------", "------", "--------")

$passed = @($results | Where-Object { $_.Ok }).Count
$failed = $results.Count - $passed
$summaryColor = if ($failed -eq 0) { "Green" } else { "Red" }
Write-Host ("Result: {0}/{1} passed in {2:N2}s" -f $passed, $results.Count, $swAll.Elapsed.TotalSeconds) -ForegroundColor $summaryColor

if ($failed -gt 0) {
	foreach ($r in ($results | Where-Object { -not $_.Ok })) {
		Write-Host ""
		Write-Host ("--- {0} failure details ---" -f $r.Name) -ForegroundColor Red
		foreach ($d in $r.Detail) { Write-Host ("  " + $d) }
	}
	exit 1
}

if ($Signoff -or $ForceSignoff) {
	Write-Host ""
	if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
		Write-Host "gh CLI not found on PATH; cannot sign off." -ForegroundColor Red
		exit 1
	}

	if (-not $ForceSignoff) {
		$dirty = & git -C $repo status --porcelain 2>&1
		if ($LASTEXITCODE -ne 0) {
			Write-Host "git status failed; cannot sign off." -ForegroundColor Red
			exit 1
		}
		if ($dirty) {
			Write-Host "Working tree has uncommitted changes; commit and push first, or pass -ForceSignoff." -ForegroundColor Yellow
			exit 1
		}
		$null = & git -C $repo rev-parse --abbrev-ref "@{push}" 2>&1
		if ($LASTEXITCODE -ne 0) {
			Write-Host "Current branch is not tracking a remote branch; push first, or pass -ForceSignoff." -ForegroundColor Yellow
			exit 1
		}
		$unpushed = & git -C $repo log "@{push}.." --oneline 2>&1
		if ($unpushed) {
			Write-Host "Branch has unpushed commits; push first, or pass -ForceSignoff." -ForegroundColor Yellow
			exit 1
		}
	}

	$swSign = [Diagnostics.Stopwatch]::StartNew()
	Push-Location $repo
	try {
		if ($ForceSignoff) {
			& gh signoff -f
		} else {
			& gh signoff
		}
		$signCode = $LASTEXITCODE
	} finally {
		Pop-Location
	}
	$swSign.Stop()
	if ($signCode -ne 0) {
		Write-Host ("gh signoff failed (exit code {0})." -f $signCode) -ForegroundColor Red
		exit $signCode
	}
	Write-Host ("Signed off in {0:N2}s." -f $swSign.Elapsed.TotalSeconds) -ForegroundColor Green
}

exit 0
