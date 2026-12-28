# Downloads a self-contained Godot editor and only the export templates needed
# for -Target ("all", "windows", "android", or "headless") into -Dest.
# Runs on both Windows and Linux (pwsh). The folder is cached between CI runs,
# so this only runs when the cache is cold.
param(
	[string]$Version = "4.3-stable",
	[Parameter(Mandatory = $true)][string]$Dest,
	[ValidateSet("all", "windows", "android", "headless")]
	[string]$Target = "all"
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
Add-Type -AssemblyName System.IO.Compression.FileSystem

$onLinux = ($PSVersionTable.PSVersion.Major -ge 6) -and $IsLinux
$curl = if ($onLinux) { "curl" } else { "curl.exe" }
$base = "https://github.com/godotengine/godot/releases/download/$Version"
New-Item -ItemType Directory -Force $Dest | Out-Null
$Dest = (Resolve-Path $Dest).Path.TrimEnd("\", "/")

function Get-File([string]$Url, [string]$Out) {
	Write-Host "Downloading $Url"
	& $curl --location --fail --silent --show-error --retry 5 --retry-delay 5 --output $Out $Url
	if ($LASTEXITCODE -ne 0) { throw "Download failed: $Url" }
}

# The editor binary for this runner's OS.
$zip = Join-Path $Dest "godot.zip"
if ($onLinux) {
	Get-File "$base/Godot_v${Version}_linux.x86_64.zip" $zip
} else {
	Get-File "$base/Godot_v${Version}_win64.exe.zip" $zip
}
[System.IO.Compression.ZipFile]::ExtractToDirectory($zip, $Dest)
Remove-Item $zip

if ($onLinux) {
	$bin = (Get-ChildItem $Dest -File -Filter "Godot_v*_linux.x86_64" | Select-Object -First 1).FullName
	if (-not $bin) { throw "Linux Godot binary missing after extraction in $Dest" }
	chmod +x $bin
	if ($LASTEXITCODE -ne 0) { throw "chmod +x failed for $bin" }
}

# Headless test-only runs need only the editor binary: no ._sc_, no export
# templates, and no rcedit. Keeping ._sc_ off also keeps user:// test saves out
# of the cached Godot folder.
if ($Target -ne "headless") {
	# A file named ._sc_ beside the editor makes Godot keep its settings and
	# templates in ./editor_data instead of the user profile.
	New-Item -ItemType File -Force (Join-Path $Dest "._sc_") | Out-Null

	$want = @("version.txt")
	if ($Target -eq "all" -or $Target -eq "windows") {
		$want += "windows_release_x86_64.exe"
	}
	if ($Target -eq "all" -or $Target -eq "android") {
		$want += "android_release.apk", "android_debug.apk"
	}

	# The template archive is about 1 GB; extract only the files this target needs.
	$templateDir = Join-Path (Join-Path $Dest "editor_data") (Join-Path "export_templates" $Version.Replace("-", "."))
	New-Item -ItemType Directory -Force $templateDir | Out-Null
	$tpz = Join-Path $Dest "templates.tpz"
	Get-File "$base/Godot_v${Version}_export_templates.tpz" $tpz
	$archive = [System.IO.Compression.ZipFile]::OpenRead($tpz)
	try {
		foreach ($name in $want) {
			$entry = $archive.GetEntry("templates/$name")
			if ($null -eq $entry) { throw "templates/$name is missing from the template archive" }
			[System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $templateDir $name), $true)
		}
	} finally {
		$archive.Dispose()
	}
	Remove-Item $tpz

	if (-not $onLinux -and ($Target -eq "all" -or $Target -eq "windows")) {
		Get-File "https://github.com/electron/rcedit/releases/download/v2.0.0/rcedit-x64.exe" (Join-Path $Dest "rcedit-x64.exe")
	}
}

Get-ChildItem $Dest -Recurse -File | ForEach-Object { "{0,8:N1} MB  {1}" -f ($_.Length / 1MB), $_.FullName.Substring($Dest.Length + 1) }
