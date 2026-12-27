# Cataclyst playtest launcher. Keeps the playtest build up to date and starts it.
#
#   Launcher.ps1                      check for an update (asks first), then play
#   Launcher.ps1 -Yes                 update without asking
#   Launcher.ps1 -Source DIR          take the manifest and zip from a local folder (testing)
#   Launcher.ps1 -NoLaunch            update only, do not start the game
#
# Installs to %LOCALAPPDATA%\Cataclyst\versions\<version>\. The saves are not in there: the game keeps
# them in the user profile, so updating or removing a version never touches them.
param(
	[string]$Source = "",
	[string]$Install = "$env:LOCALAPPDATA\Cataclyst",
	[switch]$Yes,
	[switch]$NoLaunch
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"  # its progress bar makes the download take many minutes
$config = Get-Content -Raw -Path (Join-Path $PSScriptRoot "config.json") | ConvertFrom-Json

function Get-Latest {
	# Returns the manifest plus a function-free way to fetch the zip: a local path or a download URL.
	if ($Source -ne "") {
		$manifest = Get-Content -Raw -Path (Join-Path $Source "manifest.json") | ConvertFrom-Json
		return @{ Manifest = $manifest; ZipFrom = (Join-Path $Source $manifest.zip) }
	}
	if ($config.builds_repo -eq "") { throw "No builds repo is set in config.json yet. Run with -Source DIR for now." }
	# the release published last, test builds (prereleases) included; GitHub's own order can put an older one first
	$release = (Invoke-RestMethod -Uri ("https://api.github.com/repos/{0}/releases?per_page=100" -f $config.builds_repo) -Headers @{ "User-Agent" = "Cataclyst-launcher" }) | Sort-Object published_at -Descending | Select-Object -First 1
	if (-not $release) { throw "The builds repo has no release yet." }
	$asset = $release.assets | Where-Object { $_.name -eq "manifest.json" }
	if (-not $asset) { throw "The latest release has no manifest.json." }
	$manifest = Invoke-RestMethod -Uri $asset.browser_download_url
	$zip = $release.assets | Where-Object { $_.name -eq $manifest.zip }
	if (-not $zip) { throw "The latest release has no " + $manifest.zip + "." }
	return @{ Manifest = $manifest; ZipFrom = $zip.browser_download_url }
}

function Get-Installed {
	$file = Join-Path $Install "current.txt"
	if (Test-Path $file) { return (Get-Content -Raw -Path $file).Trim() }
	return ""
}

New-Item -ItemType Directory -Force -Path $Install | Out-Null
$installed = Get-Installed
$offline = $false
try {
	$latest = Get-Latest
} catch {
	Write-Host "Could not check for an update: $($_.Exception.Message)"
	$offline = $true
}

if (-not $offline -and $latest.Manifest.version -ne $installed) {
	$ask = if ($installed -eq "") { "Install Cataclyst $($latest.Manifest.version)?" } else { "Update Cataclyst $installed to $($latest.Manifest.version)?" }
	if ($Yes -or (Read-Host "$ask [Y/n]") -in @("", "y", "Y", "yes")) {
		$work = Join-Path $env:TEMP ("cataclyst-" + [guid]::NewGuid())
		New-Item -ItemType Directory -Path $work | Out-Null
		$zipPath = Join-Path $work $latest.Manifest.zip
		if ($latest.ZipFrom -match "^https?://") { Invoke-WebRequest -Uri $latest.ZipFrom -OutFile $zipPath -UseBasicParsing }
		else { Copy-Item -Path $latest.ZipFrom -Destination $zipPath }
		$hash = (Get-FileHash -Algorithm SHA256 -Path $zipPath).Hash.ToLower()
		if ($hash -ne $latest.Manifest.sha256.ToLower()) {
			Remove-Item -Recurse -Force $work
			throw "Download did not match its checksum. Nothing was installed; try again later."
		}
		$version = $latest.Manifest.version
		$target = Join-Path $Install ("versions\" + $version)
		if (Test-Path $target) { Remove-Item -Recurse -Force $target }
		New-Item -ItemType Directory -Force -Path $target | Out-Null
		Expand-Archive -Path $zipPath -DestinationPath $target
		Set-Content -Path (Join-Path $Install "current.txt") -Value $version -Encoding ascii
		Remove-Item -Recurse -Force $work
		# keep the new version and the one before it, so a bad build can be undone by hand
		$kept = @(Get-ChildItem (Join-Path $Install "versions") -Directory | Sort-Object LastWriteTime -Descending | Select-Object -First 2 | ForEach-Object { $_.Name })
		Get-ChildItem (Join-Path $Install "versions") -Directory | Where-Object { $kept -notcontains $_.Name } | Remove-Item -Recurse -Force
		$installed = $version
		Write-Host "Installed Cataclyst $version."
	}
}

if ($installed -eq "") { throw "Cataclyst is not installed and could not be fetched." }
$exe = Join-Path $Install ("versions\" + $installed + "\Cataclyst.exe")
if (-not (Test-Path $exe)) { throw "Missing $exe. Delete $Install\current.txt and run the launcher again." }
if (-not $NoLaunch) { Start-Process -FilePath $exe }
