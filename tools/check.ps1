# check.ps1: local and CI static checks. Never talks to Studio or DataStores.
# Usage: tools/check.ps1 [tools,sourcemap,build,blockout,analyze,lint,format]   Exit: 0 pass, 1 findings, 2 setup error.
# Any finding fails. There is no baseline or allowance.
param(
	[string[]]$Check = @('tools', 'sourcemap', 'build', 'blockout', 'analyze', 'lint', 'format'),
	[int]$Show = 10
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-Location (Split-Path $PSScriptRoot -Parent)
$out = 'tools/build/check'
New-Item -ItemType Directory -Force $out | Out-Null
$sources = 'src', 'tests', 'tools/blockout'
$known = 'tools', 'sourcemap', 'build', 'blockout', 'analyze', 'lint', 'format'
$Check = @($Check -split ',')
$unknown = @($Check | Where-Object { $known -notcontains $_ })
if ($unknown.Count) {
	Write-Host "Unknown check: $($unknown -join ', '). Choose from: $($known -join ', ')"
	exit 2
}
# A tool given nothing to read reports success.
foreach ($source in $sources) {
	if (-not (Get-ChildItem $source -Recurse -Filter *.luau -ErrorAction SilentlyContinue)) {
		Write-Host "No Luau files under $source"
		exit 2
	}
}

# Roblox API definitions, pinned to the luau-lsp release in rokit.toml. Update tag and hashes together.
$defsTag = '1.71.0'
$defsHashes = @{
	None           = 'CBC2C2694857635F518D4E187E4345D5832C65A9A4BFC9E91C8D67B28E556984'
	PluginSecurity = '84BBAF1220752DD5EBC0C2E2141BABC4BE5913080F518F4D65D601419EEFED72'
}

# Runs a native tool with stderr merged, without PowerShell 5.1 turning stderr into errors.
function Invoke-Tool([string]$Exe, [string[]]$Arguments, [string]$Log) {
	$previous = $ErrorActionPreference
	$ErrorActionPreference = 'Continue'
	$global:LASTEXITCODE = $null
	try {
		$lines = @(& $Exe @Arguments 2>&1 | ForEach-Object { "$_" })
		$code = $LASTEXITCODE
	} finally {
		$ErrorActionPreference = $previous
	}
	if ($null -eq $code) { throw "$Exe did not run" }
	$lines | Set-Content -Encoding utf8 "$out/$Log.log"
	return [pscustomobject]@{ Code = $code; Lines = $lines }
}

function New-Result([int]$Code, [string]$Summary, [string[]]$Detail = @()) {
	return [pscustomobject]@{ Code = $Code; Summary = $Summary; Detail = $Detail }
}

function Get-Definitions([string]$Level) {
	$dir = "tools/.cache/luau-lsp-$defsTag"
	$file = "$dir/globalTypes.$Level.d.luau"
	if (-not (Test-Path $file) -or (Get-FileHash $file).Hash -ne $defsHashes[$Level]) {
		New-Item -ItemType Directory -Force $dir | Out-Null
		[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
		$url = "https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/$defsTag/scripts/globalTypes.$Level.d.luau"
		Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $file
		if ((Get-FileHash $file).Hash -ne $defsHashes[$Level]) {
			throw "Hash mismatch for $file"
		}
	}
	return $file
}

function Write-Sourcemaps {
	$runtime = Invoke-Tool rojo @('sourcemap', 'default.project.json', '--include-non-scripts', '-o', 'sourcemap.json') 'sourcemap'
	$builder = Invoke-Tool rojo @('sourcemap', 'tools/blockout.serve.project.json', '--include-non-scripts', '--absolute', '-o', "$out/blockout.sourcemap.json") 'sourcemap-blockout'
	if ($runtime.Code -ne 0 -or $builder.Code -ne 0) {
		throw "rojo sourcemap failed: $(($runtime.Lines + $builder.Lines) -join ' ')"
	}
}

function Test-Tools {
	$problems = @()
	$pins = Select-String -Path rokit.toml -Pattern '^\s*([\w-]+)\s*=\s*"[^@"]+@([^"]+)"'
	if (-not $pins) { return New-Result 2 'no tool pins found in rokit.toml' }
	foreach ($pin in $pins) {
		$name, $version = $pin.Matches[0].Groups[1].Value, $pin.Matches[0].Groups[2].Value
		if (-not (Get-Command $name -ErrorAction SilentlyContinue)) {
			$problems += "$name is not installed (run: rokit install)"
			continue
		}
		$actual = (Invoke-Tool $name @('--version') "version-$name").Lines -join ' '
		if ($actual -notmatch "(^|[\s v])$([regex]::Escape($version))(\s|$)") {
			$problems += "$name is '$actual', rokit.toml pins $version"
		}
	}
	if ($problems) { return New-Result 2 "$($problems.Count) problem(s)" $problems }
	return New-Result 0 "$($pins.Count) pinned tools present"
}

function Test-Sourcemap {
	Write-Sourcemaps
	return New-Result 0 'runtime and blockout sourcemaps generated'
}

function Test-Build([string]$Name, [hashtable]$Targets) {
	foreach ($project in $Targets.Keys) {
		$run = Invoke-Tool rojo @('build', $project, '-o', "$out/$($Targets[$project])") $Name
		if ($run.Code -ne 0) { return New-Result 1 "rojo build $project failed" $run.Lines }
	}
	return New-Result 0 "$($Targets.Count) project(s) built"
}

# The lobby and resort projects may only hold the same source as the default one: no copies, tests or map objects.
function Test-PlaceProjects {
	function Get-Mappings($Node, [string]$At) {
		foreach ($property in $Node.PSObject.Properties) {
			if ($property.Name -eq '$path') { "$At = $($property.Value)" }
			elseif ($property.Name -eq '$className') { if ($At -ne '') { "$At is a $($property.Value)" } }
			elseif ($property.Name.StartsWith('$')) { "$At sets $($property.Name)" }
			else { Get-Mappings $property.Value "$At/$($property.Name)" }
		}
	}
	$shared = @(Get-Mappings (Get-Content default.project.json -Raw | ConvertFrom-Json).tree '' | Where-Object { $_ -notmatch '= tests$' })
	foreach ($project in 'lobby.project.json', 'resort.project.json') {
		$content = Get-Content $project -Raw | ConvertFrom-Json
		$found = @(Get-Mappings $content.tree '')
		foreach ($difference in Compare-Object $shared $found) { "${project}: $($difference.SideIndicator) $($difference.InputObject)" }
		if ($null -eq $content.servePlaceIds) { "${project}: servePlaceIds is missing, so it could be served into any place" }
		elseif ($content.servePlaceIds -contains 89320956149269) { "${project}: must not be served into the Combined place" }
	}
}

function Test-Analyze {
	Write-Sourcemaps
	$passes = @(
		@{ Name = 'runtime'; Map = 'sourcemap.json'; Level = 'None'; Paths = @('src', 'tests') }
		@{ Name = 'blockout'; Map = "$out/blockout.sourcemap.json"; Level = 'PluginSecurity'; Paths = @('tools/blockout') }
	)
	$counts = @(); $detail = @(); $code = 0
	foreach ($pass in $passes) {
		$arguments = @('analyze', '--platform', 'roblox', '--sourcemap', $pass.Map,
			'--definitions', "@roblox=$(Get-Definitions $pass.Level)", '--base-luaurc', '.luaurc') + $pass.Paths
		$run = Invoke-Tool luau-lsp $arguments "analyze-$($pass.Name)"
		$found = @($run.Lines | Where-Object { $_ -match '\(\d+,\d+\): \w+:' })
		$counts += "$($pass.Name) $($found.Count)"
		$detail += $found | ForEach-Object { $_ -replace '^.*?((src|tests|tools)[\\/][^\[(]+?)\s*(\[[^\]]*\])?\(', '$1(' }
		if ($found.Count -gt 0) { $code = [Math]::Max($code, 1) }
		elseif ($run.Code -ne 0) { $code = 2; $detail += $run.Lines }
	}
	return New-Result $code "diagnostics: $($counts -join ', ')" $detail
}

function Test-Lint {
	$run = Invoke-Tool selene (@('--display-style', 'quiet') + $sources) 'lint'
	$found = @($run.Lines | Where-Object { $_ -match ':\d+:\d+: (error|warning)\[' })
	$errors = @($found | Where-Object { $_ -match ': error\[' }).Count
	if ($run.Code -ne 0 -and $found.Count -eq 0) { return New-Result 2 'selene failed' $run.Lines }
	$code = [int]($found.Count -gt 0)
	return New-Result $code "$errors error(s), $($found.Count - $errors) warning(s)" $found
}

function Test-Format {
	# Not Json: StyLua 2.7.0 exits 0 on a parse error in that format.
	$run = Invoke-Tool stylua (@('--check', '--output-format', 'Summary') + $sources) 'format'
	$files = @($run.Lines | Where-Object { $_ -match '^[^ ].*\.luau$' -and $_ -notmatch '^error:' })
	if ($run.Code -eq 0) { return New-Result 0 'all files formatted' }
	if ($run.Code -ne 1 -or $files.Count -eq 0) { return New-Result 2 'stylua failed' $run.Lines }
	return New-Result 1 "$($files.Count) file(s) need formatting" $files
}

$steps = [ordered]@{
	tools     = { Test-Tools }
	sourcemap = { Test-Sourcemap }
	build     = {
		$problems = @(Test-PlaceProjects)
		if ($problems) { New-Result 1 "$($problems.Count) problem(s) in the place projects" $problems }
		else { Test-Build 'build' @{ 'default.project.json' = 'runtime.rbxlx'; 'lobby.project.json' = 'lobby.rbxlx'; 'resort.project.json' = 'resort.rbxlx' } }
	}
	blockout  = { Test-Build 'blockout' @{ 'tools/blockout.project.json' = 'ResortBlockout.rbxm'; 'tools/blockout.serve.project.json' = 'blockout-serve.rbxlx' } }
	analyze   = { Test-Analyze }
	lint      = { Test-Lint }
	format    = { Test-Format }
}

$results = [ordered]@{}
foreach ($name in $steps.Keys) {
	if ($Check -notcontains $name) { continue }
	try { $result = & $steps[$name] }
	catch { $result = New-Result 2 "$_" }
	$results[$name] = $result
	Write-Host "== $name : $($result.Summary)"
	$result.Detail | Select-Object -First $Show | ForEach-Object { Write-Host "   $_" }
	if ($result.Detail.Count -gt $Show) { Write-Host "   ... $($result.Detail.Count - $Show) more in $out" }
}

Write-Host ''
$results.GetEnumerator() | ForEach-Object {
	$status = @('PASS', 'FAIL', 'ERROR')[$_.Value.Code]
	Write-Host ('{0,-6}{1,-10}{2}' -f $status, $_.Key, $_.Value.Summary)
}
Write-Host 'Static checks only. The Studio runtime tests are not run (see DEVELOPMENT.md).'
if (-not $results.Count) {
	Write-Host 'No check ran.'
	exit 2
}
exit [int]($results.Values | Measure-Object -Property Code -Maximum).Maximum
